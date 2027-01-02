import 'package:dio/dio.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/api/authenticated_client.dart';
import '../../../core/requests/player_request.dart';
import '../domain/card_offer.dart';
import '../domain/lobby_state.dart';
import '../domain/meant_for.dart';
import '../domain/where_am_i.dart';

/// HTTP service for lobby CRUD operations.
///
/// Each method maps to one REST endpoint. Responses are parsed into
/// [LobbyState] via [LobbyState.fromJson]. Dio exceptions are mapped
/// to typed [ApiException]s. The [AuthInterceptor] handles 401s
/// automatically.
class LobbyService {
  LobbyService({required AuthenticatedClient client}) : _client = client;

  final AuthenticatedClient _client;

  /// Opens a table: POST /lobbies/ with
  /// `{"game_type": "onuw", "defaults": "v2"}`, always (the app's starting
  /// set). The server writes the table's defaults (the look stage, the
  /// automatic Simple deck) and no timer length.
  Future<LobbyState> createTable(Door door) async {
    try {
      final response = await _client.post<Map<String, dynamic>>(
        door,
        '/lobbies/',
        data: {'game_type': 'onuw', 'defaults': 'v2'},
      );
      return _parseLobbyResponse(response);
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  /// The host picks a deck chip: the deck goes back to automatic and the
  /// server builds it at the deal for the players then at the table.
  ///
  /// PATCH /lobbies/<code>/ with
  /// `{"settings": {"deck": "auto", "deck_chip": <chip>}}` (merged into the
  /// stored settings; refused 409 while a game runs).
  Future<LobbyState> setDeckChip(Door door, String code, DeckChip chip) =>
      _patchSettings(door, code, deckChip(chip));

  /// The host edits the cards: the deck is custom from now on.
  ///
  /// PATCH /lobbies/<code>/ with `{"settings": {"deck": "custom", "roles"}}`.
  Future<LobbyState> setCustomDeck(
    Door door,
    String code,
    Map<String, int> roles,
  ) => _patchSettings(door, code, customDeck(roles));

  /// The settings a deck chip writes ([setDeckChip]).
  static Map<String, Object> deckChip(DeckChip chip) => {
    'deck': 'auto',
    'deck_chip': chip.server,
  };

  /// The settings a custom deck writes ([setCustomDeck]).
  static Map<String, Object> customDeck(Map<String, int> roles) => {
    'deck': 'custom',
    'roles': roles,
  };

  /// PATCH /lobbies/<code>/ with `{"settings": settings}`: the server merges
  /// them over the stored ones (shallow) and answers the whole lobby.
  Future<LobbyState> patchSettings(
    Door door,
    String code,
    Map<String, Object?> settings,
  ) => _patchSettings(door, code, settings);

  Future<LobbyState> _patchSettings(
    Door door,
    String code,
    Map<String, Object?> settings,
  ) async {
    try {
      final response = await _client.patch<Map<String, dynamic>>(
        door,
        '/lobbies/$code/',
        data: {'settings': settings},
      );
      return _parseLobbyResponse(response);
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  /// Practice players (host, waiting table): POST /lobbies/<code>/practice/
  /// with `{"on": bool}` (switched on or off for the table: off takes every
  /// one away) and/or `{"count": n}` (how many sit at it; a target, safe to
  /// send twice). Answers the whole lobby.
  Future<LobbyState> setPractice(
    Door door,
    String code, {
    bool? on,
    int? count,
  }) async {
    try {
      final response = await _client.post<Map<String, dynamic>>(
        door,
        '/lobbies/$code/practice/',
        data: {'on': ?on, 'count': ?count},
      );
      return _parseLobbyResponse(response);
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  /// The caller's own name, changed at a waiting table: POST
  /// /lobbies/<code>/rename/ with `{"display_name"}`. Answers the whole lobby;
  /// safe to send twice.
  Future<LobbyState> rename(Door door, String code, String name) async {
    try {
      final response = await _client.post<Map<String, dynamic>>(
        door,
        '/lobbies/$code/rename/',
        data: {'display_name': name},
      );
      return _parseLobbyResponse(response);
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  /// Uses the cards the server offered (host, waiting table):
  /// POST /lobbies/<code>/use-offer/ with the offer as it was shown. All of
  /// it or nothing: 409 `offer_moved` when the table has moved since. Answers
  /// the whole lobby.
  Future<LobbyState> useOffer(
    Door door,
    String code,
    CardOffer offer, {
    required int asked,
  }) async {
    try {
      final response = await _client.post<Map<String, dynamic>>(
        door,
        '/lobbies/$code/use-offer/',
        data: {'offer': offer.toJson(), 'asked': asked},
      );
      return _parseLobbyResponse(response);
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  /// Where am I: GET /me/table/. Null when at no table.
  Future<MyTable?> fetchMyTable({bool retryOnSilence = true}) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/me/table/',
        retryOnSilence: retryOnSilence,
      );
      return MyTable.parse(response.data!);
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  /// This player's finished games, newest first:
  /// GET /onuw/me/recent-games/ (the server's default of five).
  Future<List<RecentGame>> fetchRecentGames() async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/onuw/me/recent-games/',
      );
      return RecentGame.listFrom(response.data!);
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  /// Joins an existing lobby by code.
  ///
  /// POST /lobbies/<code>/join/
  Future<LobbyState> joinLobby(Door door, String code) async {
    try {
      final response = await _client.post<Map<String, dynamic>>(
        door,
        '/lobbies/$code/join/',
      );
      return _parseLobbyResponse(response);
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  /// Leaves a lobby: POST /lobbies/<code>/leave/ with what the tap was
  /// [meant] for. 409 `game_dealt`: the table has dealt since.
  Future<void> leaveLobby(
    Door door,
    String code, {
    required MeantFor meant,
  }) async {
    try {
      await _client.post<Map<String, dynamic>>(
        door,
        '/lobbies/$code/leave/',
        data: meant.leaveBody,
      );
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  /// Starts the game from the lobby (host only).
  ///
  /// POST /onuw/lobbies/<code>/start/
  /// Returns the game ID.
  Future<String> startGame(Door door, String code) async {
    try {
      final response = await _client.post<Map<String, dynamic>>(
        door,
        '/onuw/lobbies/$code/start/',
      );
      return response.data!['game_id'] as String;
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  /// Takes the table back to waiting after a finished game (host only).
  ///
  /// POST /lobbies/<code>/play-again/
  /// 403 for a non-host, 409 when the game is not in results, or when the
  /// table has dealt since what the tap was [meant] for (`game_dealt`).
  /// Returns the lobby (same players, same deck, waiting).
  Future<LobbyState> playAgain(
    Door door,
    String code, {
    required MeantFor meant,
  }) async {
    try {
      final response = await _client.post<Map<String, dynamic>>(
        door,
        '/lobbies/$code/play-again/',
        data: meant.playAgainBody,
      );
      return _parseLobbyResponse(response);
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  /// A guest's "Play again" mark on the end board, set or cleared.
  ///
  /// POST /lobbies/<code>/again/ with `{"again": bool}`. 403 `not_in_lobby`,
  /// 409 `wrong_stage` (the game is not at its end). Returns the mark as
  /// stored.
  Future<bool> setAgain(Door door, String code, {required bool again}) async {
    try {
      final response = await _client.post<Map<String, dynamic>>(
        door,
        '/lobbies/$code/again/',
        data: {'again': again},
      );
      return response.data!['again'] as bool;
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  /// Fetches the current lobby state.
  ///
  /// GET /lobbies/<code>/
  Future<LobbyState> fetchLobby(String code) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/lobbies/$code/',
      );
      return _parseLobbyResponse(response);
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  LobbyState _parseLobbyResponse(Response<Map<String, dynamic>> response) =>
      LobbyState.fromJson(response.data!);
}
