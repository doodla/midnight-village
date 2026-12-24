import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:midnight_village/core/websocket/websocket_channel.dart';

typedef Json = Map<String, dynamic>;

/// The address the page's build is given (`API_ORIGIN`). `.invalid` never
/// resolves, on any network.
const madeUpHost = 'truth.invalid';

/// A server in the page: one recorded game (`game.cjs` packs it out of
/// `contract_samples/`), played to one phone by the clock. It is the app's
/// HTTP adapter and what its sockets are made of; no request leaves the page.
class ScriptedServer implements HttpClientAdapter {
  ScriptedServer(
    this._game, {
    DateTime Function() now = DateTime.now,
    this.answersAfter = const Duration(milliseconds: 80),
    this.said,
  }) : _now = now,
       _lobby = (_game['lobbies'] as List).first as Json {
    if (_game['opens_in'] case final Json me) _me = _fromNow(me, me);
  }

  final Json _game;
  final DateTime Function() _now;

  /// How long an answer is on its way.
  final Duration answersAfter;

  /// Hears each step as it is played (`table`, `deal`, `night`, ...).
  final void Function(String step)? said;

  Json _lobby;
  Json? _me;
  Json? _results;
  var _playing = false;
  final _sockets = <_ScriptedSocket>{};

  /// The game starts to play once the app listens on this one: its table's, or
  /// its own where the page opens in a game already running (`opens_in`).
  late final String _firstHeard = _me == null
      ? '/ws/lobby/$_code/'
      : '/ws/game/$_gameId/';

  int get userId => _game['user_id'] as int;
  String get name => _game['name'] as String;
  String get _code => _game['code'] as String;
  String get _gameId => _game['game_id'] as String;

  /// Throws for any address but the made-up one.
  static void refuseReal(Uri uri) {
    if (uri.host != madeUpHost) {
      throw StateError('This page talks to no server, and was asked for $uri');
    }
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    refuseReal(options.uri);
    await Future<void>.delayed(answersAfter);
    final body = _answer(
      options.method,
      options.uri.path.replaceFirst('/api', ''),
      options.data,
    );
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}

  Object? _answer(String method, String path, Object? sent) {
    final game = '/onuw/games/$_gameId';
    if (method == 'GET') {
      final answer = switch (path) {
        '/stats/online/' => _game['online'],
        '/onuw/me/recent-games/' => _game['recent'],
        '/me/table/' => _table,
        _ when path == '/lobbies/$_code/' => _lobby,
        _ when path == '$game/me/' => _me,
        _ when path == '$game/results/' => _results,
        _ => null,
      };
      if (answer != null) return answer;
    }
    final body = (sent is String ? jsonDecode(sent) : sent) as Json? ?? {};
    final answers = (_game['answers'] as Json)['$method ${_short(path)}'];
    if (answers is List) {
      final stage = '${body['stage']}'.split('.').first;
      for (final answer in answers.cast<Json>()) {
        if (answer['stage'] != null && answer['stage'] != stage) continue;
        if (answer['lock'] != null && answer['lock'] != body['lock']) continue;
        final said = {...answer['body'] as Json};
        if (body.containsKey('target_player_id')) {
          said['target_player_id'] = body['target_player_id'];
        }
        _keep(_short(path), body);
        if (said['progress'] != null) said['progress'] = _me?['progress'];
        return said;
      }
    }
    throw StateError('The made-up game has no answer to $method $path');
  }

  /// Keeps this player's own tap, as the real server does: the app reads
  /// `/me/` again after it, and one that forgot the vote takes it back.
  void _keep(String tap, Json body) {
    final me = _me;
    if (me == null) return;
    if (tap == 'ready') me['ready'] = body['ready'];
    if (tap == 'vote') {
      me['my_vote'] = {
        'target_player_id': body['target_player_id'],
        'locked': body['lock'] == true,
      };
    }
    if (me['progress'] case final Json progress) {
      me['progress'] = _withOwn(progress);
    }
  }

  /// The recorded count with this player in it only once they have tapped.
  Json _withOwn(Json count) {
    final vote = _me?['my_vote'] as Json?;
    final given = vote?['locked'] == true;
    final ready = _me?['ready'] == true;
    final tapped = count['stage'] == 'vote' ? given : ready;
    final pending = [
      if (!tapped) userId,
      ...(count['pending'] as List).where((id) => id != userId),
    ];
    return {
      ...count,
      'pending': pending,
      'done': (count['needed'] as int) - pending.length,
    };
  }

  static String _short(String path) =>
      path.split('/').where((part) => part.isNotEmpty).skip(3).join('/');

  Json get _table {
    final tables = _game['tables'] as Json;
    return tables[_me?['phase'] ?? 'waiting'] as Json;
  }

  WebSocketChannelInterface open(Uri uri) {
    refuseReal(uri);
    final socket = _ScriptedSocket(uri.path);
    _sockets.add(socket);
    if (uri.path == _firstHeard && !_playing) {
      _playing = true;
      unawaited(_play());
    }
    return socket;
  }

  void _send(String path, Object event) {
    _sockets.removeWhere((socket) => socket.isClosed);
    final text = jsonEncode(event);
    for (final socket in _sockets) {
      if (socket.path == path) socket.hear(text);
    }
  }

  Future<void> _play() async {
    final lobby = '/ws/lobby/$_code/';
    final game = '/ws/game/$_gameId/';
    for (final step in (_game['script'] as List).cast<Json>()) {
      await Future<void>.delayed(Duration(milliseconds: step['after'] as int));
      if (step['say'] case final String moment) said?.call(moment);
      if (step['lobby'] case final int at) {
        _lobby = (_game['lobbies'] as List)[at] as Json;
        _send(lobby, {'type': 'lobby_update', 'data': _lobby});
      }
      if (step['me'] case final Json me) _me = _fromNow(me, me);
      if (step['results'] case final Json results) _results = results;
      if (step['lobby_event'] case final Json event) _send(lobby, event);
      for (final event in (step['events'] as List? ?? const []).cast<Json>()) {
        _send(game, _fromNow(_heard(event), step['me'] as Json?));
      }
    }
  }

  Json _heard(Json event) {
    if (event['type'] != 'progress') return event;
    final counted = _withOwn(event);
    _me?['progress'] = {...counted}..remove('type');
    return counted;
  }

  static final _time = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$');

  /// [body] with its recorded times moved so that the stage of [me] starts now.
  Json _fromNow(Json body, Json? me) {
    final start = me?['stage_started_at'] as String?;
    if (start == null) return body;
    final by = _now().toUtc().difference(DateTime.parse(start));
    Object? moved(Object? value) => switch (value) {
      final String time when _time.hasMatch(time) =>
        '${DateTime.parse(time).add(by).toIso8601String().split('.').first}Z',
      final Map<String, dynamic> map => {
        for (final MapEntry(:key, :value) in map.entries) key: moved(value),
      },
      final List<dynamic> list => [for (final value in list) moved(value)],
      _ => value,
    };
    return moved(body)! as Json;
  }
}

class _ScriptedSocket implements WebSocketChannelInterface {
  _ScriptedSocket(this.path);

  final String path;
  final _events = StreamController<dynamic>.broadcast();

  void hear(String text) => _events.add(text);

  @override
  Stream<dynamic> get stream => _events.stream;

  @override
  Future<void> get ready => Future.value();

  @override
  void send(dynamic data) =>
      throw StateError('The app sends nothing over a socket: $data');

  @override
  Future<void> close([int? code, String? reason]) => _events.close();

  @override
  bool get isClosed => _events.isClosed;
}
