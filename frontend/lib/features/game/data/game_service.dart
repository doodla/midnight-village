import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/api/authenticated_client.dart';
import '../../../core/requests/player_request.dart';
import '../../../core/logging/app_logger.dart';
import '../../../features/auth/presentation/auth_notifier.dart';
import '../domain/game_me.dart';
import '../domain/game_outcome.dart';
import 'stage_requests.dart';

export 'stage_requests.dart';

part 'game_service.g.dart';

/// HTTP service for the game's requests (every
/// stage-scoped request echoes `/me/`'s `stage`).
///
/// Uses [AuthenticatedClient] for JWT-authenticated requests.
class GameService {
  GameService({required AuthenticatedClient client}) : _client = client;

  final AuthenticatedClient _client;

  /// Fetches full game results.
  ///
  /// `GET /onuw/games/{id}/results/`
  /// Returns the raw results map for the caller to parse.
  Future<Map<String, dynamic>> fetchResults(String gameId) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/onuw/games/$gameId/results/',
      );
      return response.data!;
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  // Every stage-scoped request answers a [StageReply]: a 409 is "fetch /me/
  // again", never an error.

  /// `GET /onuw/games/{id}/me/`.
  Future<GameMe> fetchMe(String gameId) async =>
      (await fetchMeTimed(gameId)).me;

  /// [fetchMe] with the server's time the answer carries ([serverTimeOf]).
  Future<FetchedMe> fetchMeTimed(String gameId) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/onuw/games/$gameId/me/',
      );
      return FetchedMe(
        GameMe.fromJson(response.data!),
        serverTime: serverTimeOf(response.headers),
      );
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  /// `GET /onuw/games/{id}/results/`, parsed.
  Future<GameOutcome> fetchOutcome(String gameId) async =>
      GameOutcome.fromJson(await fetchResults(gameId));

  /// Sends [request] (choose, ready, vote or the results ack) as it is.
  /// [asked]: when it was tapped, for a ready or a vote (contract, section
  /// 9), the same on every copy.
  Future<StageReply> send(
    Door door,
    String gameId,
    StageRequest request, {
    int? asked,
  }) => _stage(
    door,
    switch (request) {
      ChooseRequest() => _choose(gameId),
      ReadyRequest() => _ready(gameId),
      VoteRequest() => _vote(gameId),
      AckRequest() => '/onuw/games/$gameId/night-results/seen/',
    },
    {...request.toJson(), 'asked': ?asked},
  );

  /// Knocks for [playerId], the last one the table waits for in [stage]. The
  /// table hears it (`knock`), and so does this phone; the answer itself
  /// changes nothing on it.
  Future<StageAnswer> knock(
    Door door,
    String gameId, {
    required int playerId,
    required String stage,
  }) async {
    final reply = await _stage(door, '/onuw/games/$gameId/knock/', {
      'player_id': playerId,
      'stage': stage,
    });
    return reply.answer;
  }

  static String _choose(String gameId) => '/onuw/games/$gameId/action/';
  static String _ready(String gameId) => '/onuw/games/$gameId/ready/';
  static String _vote(String gameId) => '/onuw/games/$gameId/vote/';

  /// Asks ahead ([AuthenticatedClient.askAhead]) for the taps of [me]'s stage
  /// and of the next. By the stage alone, so every phone asks the same.
  void askAhead(GameMe me) {
    final id = me.gameId;
    final addresses = switch (me.phase) {
      GamePhase.night => [_ready(id), _choose(id)],
      GamePhase.discussion => [_ready(id), _vote(id)],
      GamePhase.voting => [_vote(id)],
      GamePhase.results => const <String>[],
    };
    addresses.forEach(_client.askAhead);
  }

  Future<StageReply> _stage(
    Door door,
    String path,
    Map<String, Object?> body,
  ) async {
    try {
      final response = await _client.post<Map<String, dynamic>>(
        door,
        path,
        data: body,
      );
      return StageReply(StageAnswer.taken, body: response.data);
    } on DioException catch (e) {
      final answer = stageAnswerOf(e);
      logger.d(
        'GameService: $path answered ${e.response?.statusCode} '
        '(${answer.name})',
      );
      final body = e.response?.data;
      final newest = body is Map && body['code'] == 'stale_request'
          ? body['newest']
          : null;
      return StageReply(
        answer,
        reached: e.response != null,
        newest: newest is int ? newest : null,
      );
    }
  }

  // The host's stage requests. The contract keeps them
  // (each names its stage); the screens have no button for them
  // (first-time play spec: the look, the talk and the vote never wait on the
  // host), so nothing in the app calls them. Delete them if the contract
  // drops them.

  /// Host: open the night now (look) or close the window now, for [stage].
  Future<StageAnswer> advanceStage(
    Door door,
    String gameId, {
    required String stage,
  }) => _hostStage(door, '/onuw/games/$gameId/advance-wave/', stage);

  /// Host: end the talk now, for [stage].
  Future<StageAnswer> endTalk(
    Door door,
    String gameId, {
    required String stage,
  }) => _hostStage(door, '/onuw/games/$gameId/end-discussion/', stage);

  /// Host: reveal the votes now, for [stage].
  Future<StageAnswer> revealVotesAt(
    Door door,
    String gameId, {
    required String stage,
  }) => _hostStage(door, '/onuw/games/$gameId/reveal-votes/', stage);

  Future<StageAnswer> _hostStage(Door door, String path, String stage) async =>
      (await _stage(door, path, {'stage': stage})).answer;
}

/// A `/me/` and the server's time its answer carries: the server's clock had
/// reached it (null: not readable, e.g. a browser not shown the headers).
@immutable
class FetchedMe {
  const FetchedMe(this.me, {this.serverTime});

  final GameMe me;
  final DateTime? serverTime;
}

/// The latest time an answer says the server's clock had reached: its
/// `Server-Now` or its `Date`, whichever knows more. `Server-Now` is taken as
/// the request arrives, so after slow work a fresh `Date` is later; a `Date`
/// the live host held is seconds old. An answer the game's own code did not
/// make, or an older server's, has the `Date` alone.
DateTime? serverTimeOf(Headers headers) {
  String? only(String name) => switch (headers[name]) {
    [final value] => value,
    _ => null,
  };
  final now = parseServerNow(only('server-now'));
  final date = parseHttpDate(only('date'));
  if (now == null || date == null) return now ?? date;
  return now.isAfter(date) ? now : date;
}

final _serverNow = RegExp(r'^(\d{10})\.(\d)$');

/// A `Server-Now` (`1709844600.3`: unix seconds, always one decimal), or null
/// when there is none or it has any other form.
DateTime? parseServerNow(String? value) {
  final match = _serverNow.firstMatch(value ?? '');
  if (match == null) return null;
  final tenths = int.parse('${match.group(1)}${match.group(2)}');
  return DateTime.fromMillisecondsSinceEpoch(tenths * 100, isUtc: true);
}

const _months = [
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

final _httpDate = RegExp(
  r'^\w{3}, (\d{2}) (\w{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT$',
);

/// An HTTP date (`Thu, 07 Mar 2024 21:13:00 GMT`, RFC 9110), or null when
/// there is none or it cannot be read.
DateTime? parseHttpDate(String? value) {
  final match = _httpDate.firstMatch(value?.trim() ?? '');
  if (match == null) return null;
  final month = _months.indexOf(match.group(2)!);
  if (month < 0) return null;
  int part(int i) => int.parse(match.group(i)!);
  return DateTime.utc(part(3), month + 1, part(1), part(4), part(5), part(6));
}

/// Provides the game service with an authenticated client.
@riverpod
GameService gameService(Ref ref) {
  return GameService(client: ref.watch(authenticatedClientProvider));
}
