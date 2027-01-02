import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/features/game/presentation/game_socket.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';

import 'contract/contract_samples.dart';
import 'game_events.dart';
import 'live_game_setup.dart';
import 'mock_http_client.dart';
import 'mock_websocket.dart';

/// From a connection's opening to its offer: the server's first frames.
const greeting = 50;

/// How the phone hears that its line has gone: not at all, from the browser
/// (every dial fails until it says the network is back), or by a close.
enum LineDrop { silent, told, closed }

typedef TapCase = ({
  String name,
  OutboxLane lane,
  String me,
  String endpoint,
  String answer,
  int overHttp,
  Future<TapOutcome> Function(LiveGameSetup) send,
});

final tapCases = [
  lookReady,
  talkReady,
  nightChoice,
  resultsSeen,
  votePick,
  voteLock,
];

final TapCase lookReady = (
  name: 'Ready in the look',
  lane: OutboxLane.ready,
  me: 'me_look_stage',
  endpoint: '/ready/',
  answer: 'game/ready_look',
  overHttp: 2000,
  send: (s) => s.notifier.setReady(true),
);

final TapCase talkReady = (
  name: 'Ready in the talk',
  lane: OutboxLane.ready,
  me: 'me_discussion_choose_seer',
  endpoint: '/ready/',
  answer: 'game/ready_talk',
  overHttp: 2000,
  send: (s) => s.notifier.setReady(true),
);

final TapCase nightChoice = (
  name: 'night choice',
  lane: OutboxLane.choose,
  me: 'me_choose_prompt_robber',
  endpoint: '/action/',
  answer: 'game/choose_submitted_robber',
  overHttp: 2000,
  send: (s) =>
      s.notifier.choose(s.game.me.prompt!.stage, [const PlayerPick(27)]),
);

final TapCase resultsSeen = (
  name: 'night results seen',
  lane: OutboxLane.ack,
  me: 'me_discussion_choose_seer',
  endpoint: '/night-results/seen/',
  answer: 'game/night_results_seen',
  overHttp: 2000,
  send: (s) => s.notifier.acknowledgeNightResults(),
);

final TapCase votePick = (
  name: 'pick',
  lane: OutboxLane.vote,
  me: 'me_voting_unpicked',
  endpoint: '/vote/',
  answer: 'game/vote_repicked',
  overHttp: 450,
  send: (s) => s.notifier.pickVote(29),
);

final TapCase voteLock = (
  name: 'vote',
  lane: OutboxLane.vote,
  me: 'me_voting_unpicked',
  endpoint: '/vote/',
  answer: 'game/vote_locked',
  overHttp: 250,
  send: (s) => s.notifier.lockVote(29),
);

void playTap(
  TapCase tap,
  void Function(TapTable table) body, {
  bool offers = true,
}) {
  fakeAsync((time) {
    final table = TapTable(tap, time, offers: offers);
    body(table);
    table.phone.dispose();
    table.wait(20000);
  });
}

/// The phone, its line and the server behind it.
class TapTable {
  TapTable(this._tap, this._time, {required this.offers}) {
    phone = LiveGameSetup.create(
      recordedMe(_tap.me),
      timing: const HealTiming(),
      clock: () => sampleClockStart.add(_time.elapsed),
      channels: (_) => _dial(),
    )..answerPost(_tap.endpoint, _tap.answer);
    phone.http.answerEach(
      method: 'POST',
      path: '/onuw/games/${phone.gameId}${_tap.endpoint}',
      answer: (request) {
        if (_httpDead) return;
        _land('http', request.data);
        if (httpLag > 0) _answerLate();
      },
    );
    unawaited(phone.load());
    wait(1000);
  }

  final TapCase _tap;
  final FakeAsync _time;
  late final LiveGameSetup phone;
  final wires = <TapWire>[];
  final landings = <(int, String)>[];
  final taken = <Map<String, dynamic>>[];
  final bool offers;
  int lag = 0;
  int httpLag = 0;
  int dialTime = 0;

  /// The server answers pings and nothing else.
  bool mute = false;
  LineDrop? _down;
  bool _httpDead = false;
  HeldReplies? _heldTaps;
  Completer<void> _back = Completer();

  int get posts => phone.posts(_tap.endpoint);
  Leg? get leg => phone.game.outbox.current(_tap.lane)?.leg;
  int get _now => _time.elapsed.inMilliseconds;

  void wait(int ms) => _time.elapse(Duration(milliseconds: ms));

  void _answerLate() {
    final path = '/onuw/games/${phone.gameId}${_tap.endpoint}';
    final held = phone.http.hold(method: 'POST', path: path);
    Timer(Duration(milliseconds: httpLag), held.releaseAll);
  }

  /// Both roads answer after [ms], and a new line takes 600 ms to open.
  void slow(int ms) {
    lag = httpLag = ms;
    dialTime = 600;
  }

  /// Milliseconds from now until the phone has the tap's answer.
  int untilAnswered() {
    final from = _now;
    while (leg == Leg.inFlight || leg == Leg.unsent) {
      wait(10);
      if (_now - from > 60000) fail('no answer within a minute');
    }
    return _now - from;
  }

  ReconnectingWebSocket get _socket =>
      phone.container.read(gameWebSocketProvider(phone.gameId))!;

  void hide() => _socket.pause();

  void comeBack() {
    phone.resume();
    wait(0);
  }

  void tap() {
    unawaited(_tap.send(phone));
    wait(0);
  }

  void drop(LineDrop how, {bool http = true}) {
    _down = how;
    _back = Completer();
    for (final wire in wires) {
      wire.dead = true;
      if (how == LineDrop.closed) unawaited(wire.close());
    }
    if (http) httpHangs();
    wait(0);
  }

  void httpHangs() {
    _httpDead = true;
    final held = <(String, String), HeldReplies>{
      for (final (method, path) in [
        ('POST', '/onuw/games/${phone.gameId}${_tap.endpoint}'),
        ('GET', '/onuw/games/${phone.gameId}/me/'),
        ('GET', '/me/table/'),
      ])
        (method, path): phone.http.hold(method: method, path: path),
    };
    _heldTaps = held.values.first;
    unawaited(
      _back.future.then((_) async {
        await Future<void>.delayed(const Duration(seconds: 10));
        _httpDead = false;
        for (final MapEntry(key: (method, path), value: replies)
            in held.entries) {
          phone.http.stopHolding(method: method, path: path);
          while (replies.length > 0) {
            replies.lose();
          }
        }
      }),
    );
  }

  /// The network is back; HTTP hangs on its dead connection for ten seconds
  /// more.
  void lineBack() {
    final how = _down;
    _down = null;
    _back.complete();
    if (how == LineDrop.told) phone.networkBack();
  }

  void landedNow({required String by}) => expect(landings, [(_now, by)]);

  void landedOnce() {
    expect(landings, hasLength(1));
    expect(leg, isNot(anyOf(Leg.inFlight, Leg.unsent)));
  }

  void _land(String by, dynamic body) {
    landings.add((_now, by));
    taken.add((body as Map).cast<String, dynamic>());
  }

  void answerHeldTaps() {
    _heldTaps!.releaseAll();
    wait(0);
  }

  TapWire _dial() {
    final wire = TapWire(this, switch (_down) {
      null when dialTime > 0 => Future<void>.delayed(
        Duration(milliseconds: dialTime),
      ),
      null => Future<void>.value(),
      LineDrop.told => Future<void>.error(StateError('no network')),
      LineDrop.silent || LineDrop.closed => _back.future,
    });
    wires.add(wire);
    return wire;
  }

  void _take(TapWire wire, String data) {
    final frame = jsonDecode(data) as Map<String, dynamic>;
    final reply = frame['type'] == 'ping'
        ? {'type': 'pong'}
        : {
            'type': 'action_reply',
            'id': frame['id'],
            'status': 200,
            'body': ContractSamples.load('http/${_tap.answer}'),
          };
    if (frame['type'] == 'action') {
      if (mute) return;
      _land('socket', frame['body']);
    }
    // One connection's frames are handled in order: a pong waits for the tap
    // before it.
    final begins = math.max(_now, wire.busyUntil);
    wire.busyUntil = begins + (frame['type'] == 'action' ? lag : 0);
    Timer(
      Duration(milliseconds: wire.busyUntil - _now),
      () => wire.addOffContractEvent(jsonEncode(reply)),
    );
  }
}

class TapWire extends MockWebSocketChannel {
  TapWire(this._table, Future<void> opens)
    : super(acceptsSends: true, opens: opens) {
    unawaited(
      opens.then(
        (_) => Timer(const Duration(milliseconds: greeting), () {
          _beat();
          if (_table.offers) {
            addServerEvent(ContractSamples.map('ws/game/actions'));
          }
        }),
        onError: (Object _) {},
      ),
    );
  }

  final TapTable _table;
  bool dead = false;
  int busyUntil = 0;
  int get pings => sentMessages.where((m) => m == '{"type":"ping"}').length;

  void _beat() {
    if (dead || isClosed) return;
    final phase = recordedMe(_table._tap.me)['phase'] as String;
    addServerEvent(GameEvents.beat(every: 5.0, phase: phase));
    Timer(const Duration(seconds: 5), _beat);
  }

  @override
  void send(dynamic data) {
    super.send(data);
    if (!dead) _table._take(this, data as String);
  }
}
