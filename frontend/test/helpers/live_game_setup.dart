import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:midnight_village/core/api/authenticated_client.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/core/websocket/open_socket.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';
import 'package:midnight_village/core/websocket/reopen_on_network_return.dart';
import 'package:midnight_village/core/websocket/websocket_channel.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/domain/user.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/game/data/game_service.dart';
import 'package:midnight_village/features/game/presentation/game_socket.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';
import 'package:midnight_village/features/game/presentation/table_screen.dart';
import 'package:midnight_village/features/lobby/data/lobby_service.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';
import 'package:mocktail/mocktail.dart';

import 'contract/contract_samples.dart';
import 'contract/server_json.dart';
import 'mock_http_client.dart';
import 'mock_websocket.dart';

export 'sheet/sheet_data.dart' show recordedMe;

/// Before every recorded deadline (the samples' games ran on 7 March 2024
/// from 21:13): no deadline fetch fires during a test unless it says so.
final sampleClockStart = DateTime.utc(2024, 3, 7, 21, 13);

/// A stopwatch that counts as [clock] does: a test's phone clock that never
/// steps.
Duration Function() stopwatchOf(DateTime Function() clock) {
  DateTime? start;
  return () {
    final now = clock();
    return now.difference(start ??= now);
  };
}

/// Healing as fast as a test can wait for it.
const testHealTiming = HealTiming(
  afterDeadline: Duration(milliseconds: 10),
  poll: Duration(milliseconds: 30),
  firstRetry: Duration(milliseconds: 10),
  maxRetry: Duration(milliseconds: 40),
  tablePoll: Duration(milliseconds: 50),
);

/// `/me/table/` while [me]'s game runs (finished once it is over).
Map<String, dynamic> tableOf(Map<String, dynamic> me) => serverMyTable(
  code: me['lobby_code'] as String,
  status: me['phase'] == 'results' ? 'finished' : 'in_game',
  isHost: me['is_host'] as bool,
  gameId: me['game_id'] as String,
  phase: me['phase'] as String,
);

/// An HTTP `Date` for [time].
String httpDate(DateTime time) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final t = time.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${days[t.weekday - 1]}, ${two(t.day)} ${months[t.month - 1]} '
      '${t.year} ${two(t.hour)}:${two(t.minute)}:${two(t.second)} GMT';
}

/// A `Server-Now` for [time]: unix seconds, one decimal, rounded down.
String serverNow(DateTime time) {
  final tenths = time.millisecondsSinceEpoch ~/ 100;
  return '${tenths ~/ 10}.${tenths % 10}';
}

/// The server's time on an answer, as its headers: [date] its `Date` (which
/// the live host may hold), [now] its `Server-Now` as sent ([serverNow], or
/// a broken one). An older server sends no `Server-Now`.
Headers stampedWith({DateTime? date, String? now}) => Headers.fromMap({
  if (date != null) 'date': [httpDate(date)],
  if (now != null) 'server-now': [now],
});

class _NoTokens extends Mock implements TokenStorage {
  @override
  Future<String?> get accessToken async => null;
}

class _SignedIn extends AuthNotifier {
  _SignedIn(this.userId);

  final int userId;

  @override
  AuthState build() => _as(userId);

  static AuthState _as(int? userId) => userId == null
      ? const AuthState.loading()
      : AuthState.authenticated(User(id: userId, displayName: 'P$userId'));

  void change(int? userId) => state = _as(userId);
}

/// A [LiveGameNotifier] (and the table screen) wired to the strict
/// HTTP mock and a fake game socket, every answer a recorded server payload.
class LiveGameSetup {
  LiveGameSetup._(this.container, this.http, this.ws, this.gameId);

  /// The phone of `/me/` [me] (a recorded `/me/`: its
  /// `player_id` is the signed-in player), whose `/me/table/` answers that
  /// game's table.
  ///
  /// [socket]: a real [ReconnectingWebSocket] (over mock channels) as the
  /// game's socket, for a test of what the notifier does with it (a resume
  /// verifying it); otherwise [ws] is the socket's stream and the connection
  /// is driven by hand ([drop], [back], ...).
  ///
  /// [channels]: the app opens its own socket over these connections (its
  /// address and all).
  ///
  /// [browserAsksFirst]: a browser on another host than the server's, whose
  /// asking ahead is answered.
  factory LiveGameSetup.create(
    Map<String, dynamic> me, {
    DateTime Function()? clock,
    Duration Function()? stopwatch,
    HealTiming timing = testHealTiming,
    ReconnectingWebSocket? socket,
    WebSocketChannelFactory? channels,
    bool browserAsksFirst = false,
  }) {
    final userId = me['player_id'] as int;
    final http = MockHttpClient();
    final ws = MockWebSocketChannel();
    final client = AuthenticatedClient.forTesting(
      dio: http.dio,
      browserAsksFirst: browserAsksFirst,
    );
    final gameId = me['game_id'] as String;
    if (browserAsksFirst) {
      for (final endpoint in ['action', 'ready', 'vote']) {
        http.answer(
          'OPTIONS',
          '/onuw/games/$gameId/$endpoint/',
          null,
          offContract: true,
        );
      }
    }
    final resumes = StreamController<int>.broadcast();
    final connection = StreamController<WebSocketConnectionState>.broadcast();
    final network = StreamController<void>.broadcast();
    final setup = LiveGameSetup._(
      ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _SignedIn(userId)),
          authenticatedClientProvider.overrideWithValue(client),
          gameServiceProvider.overrideWithValue(GameService(client: client)),
          lobbyServiceProvider.overrideWithValue(LobbyService(client: client)),
          if (channels != null) ...[
            tokenStorageProvider.overrideWithValue(_NoTokens()),
            webSocketChannelsProvider.overrideWithValue(channels),
          ] else ...[
            gameWebSocketProvider.overrideWith((ref, id) => socket),
            gameWebSocketStreamProvider.overrideWith(
              (ref, id) => socket?.stream ?? ws.stream,
            ),
            gameConnectionStateProvider.overrideWith(
              (ref, id) => socket?.connectionState ?? connection.stream,
            ),
          ],
          appResumesProvider.overrideWith((ref) => resumes.stream),
          networkReturnsProvider.overrideWithValue(network.stream),
          healTimingProvider.overrideWithValue(timing),
          clockProvider.overrideWithValue(clock ?? () => sampleClockStart),
          phoneStopwatchProvider.overrideWithValue(
            stopwatch ?? stopwatchOf(clock ?? () => sampleClockStart),
          ),
        ],
      ),
      http,
      ws,
      gameId,
    );
    setup
      .._resumes = resumes
      .._connection = connection
      .._network = network
      ..answerMe(me);
    // A game at the results fetches them at once.
    if (me['phase'] == 'results') setup.answerResults();
    return setup;
  }

  final ProviderContainer container;
  final MockHttpClient http;
  final MockWebSocketChannel ws;
  final String gameId;
  late final StreamController<int> _resumes;
  late final StreamController<WebSocketConnectionState> _connection;
  late final StreamController<void> _network;
  var _resumeCount = 0;

  String get _base => '/onuw/games/$gameId';

  /// What the next `GET /me/` (and `/me/table/`) answer: the server is now
  /// at [me]. [serverDate] and [now] are the answer's stamps ([stampedWith]).
  void answerMe(
    Map<String, dynamic> me, {
    DateTime? serverDate,
    String? now,
    bool table = true,
  }) {
    http
        .when(method: 'GET', path: '$_base/me/')
        .thenReturn(
          Response<dynamic>(
            requestOptions: RequestOptions(path: '$_base/me/'),
            statusCode: 200,
            data: me,
            headers: stampedWith(date: serverDate, now: now),
          ),
        );
    if (table) answerTable(tableOf(me));
  }

  /// What `GET /me/table/` answers.
  void answerTable(Map<String, dynamic> body) =>
      http.answer('GET', '/me/table/', body);

  /// `POST <base><endpoint>` answers the recorded sample [sample].
  void answerPost(String endpoint, String sample, {int status = 200}) =>
      http.answer(
        'POST',
        '$_base$endpoint',
        ContractSamples.load('http/$sample'),
        status: status,
      );

  /// `GET .../results/` answers the recorded results [sample].
  void answerResults([String sample = 'results']) => http.answer(
    'GET',
    '$_base/results/',
    ContractSamples.load('http/game/$sample'),
  );

  /// `GET [path]` gives no readable answer (a 5xx: the network is down).
  void failGet(String path) =>
      http.answer('GET', path, 'Server Error', status: 503);

  /// `POST <base><endpoint>` gives no readable answer (a 5xx).
  void failPost(String endpoint) =>
      http.answer('POST', '$_base$endpoint', 'Server Error', status: 503);

  /// The app comes back to the foreground.
  void resume() => _resumes.add(++_resumeCount);

  /// The socket drops and is about to be tried again: the two states the real
  /// socket says, in its order.
  void drop() => _connection
    ..add(WebSocketConnectionState.disconnected)
    ..add(WebSocketConnectionState.reconnecting);

  /// Still down: a try that fails, as the real socket says it (it starts, it
  /// is lost, the next one is on its way).
  void triesAgain() => _connection
    ..add(WebSocketConnectionState.connecting)
    ..add(WebSocketConnectionState.disconnected)
    ..add(WebSocketConnectionState.reconnecting);

  void networkBack() => _network.add(null);

  /// The phone is signed in as [userId] now; null while it is signing in.
  void signIn(int? userId) =>
      (container.read(authProvider.notifier) as _SignedIn).change(userId);

  /// The socket is open again.
  void back() => _connection.add(WebSocketConnectionState.connected);

  /// The socket drops, then is back.
  void reconnect() => _connection
    ..add(WebSocketConnectionState.reconnecting)
    ..add(WebSocketConnectionState.connected);

  LiveGameNotifier get notifier =>
      container.read(liveGameProvider(gameId).notifier);

  LiveGame get game => container.read(liveGameProvider(gameId)).requireValue;

  /// Loads the game (the first `/me/`) and keeps it alive.
  Future<LiveGame> load() async {
    container.listen(liveGameProvider(gameId), (_, _) {});
    return container.read(liveGameProvider(gameId).future);
  }

  /// The screen the table screen shows now (keeps it alive).
  TableScreen? get screen {
    container.listen(tableScreenProvider, (_, _) {});
    return container.read(tableScreenProvider).value;
  }

  int _count(String method, String path) =>
      http.requests.where((r) => r.method == method && r.path == path).length;

  /// Every `GET /me/` made so far.
  int get meFetches => _count('GET', '$_base/me/');

  /// Every `GET /me/table/` made so far.
  int get tableFetches => _count('GET', '/me/table/');

  /// Every POST to [endpoint] so far.
  int posts(String endpoint) => _count('POST', '$_base$endpoint');

  /// The body of the last request to [endpoint].
  dynamic lastBody(String endpoint) =>
      http.requests.lastWhere((r) => r.path == '$_base$endpoint').data;

  /// Lets every queued answer and fetch finish.
  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Waits [time] of real time, then [settle]s.
  Future<void> wait(Duration time) async {
    await Future<void>.delayed(time);
    await settle();
  }

  /// Waits until [there], in real time, then [settle]s: for a value that
  /// will come, however busy the machine. Never there: the wait ends after
  /// [atMost], and the test's own expectation says what is missing.
  Future<void> until(
    bool Function() there, {
    Duration atMost = const Duration(seconds: 20),
  }) async {
    final waited = Stopwatch()..start();
    while (!there() && waited.elapsed < atMost) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await settle();
  }

  void dispose() {
    container.dispose();
    _resumes.close();
    _connection.close();
    _network.close();
  }
}
