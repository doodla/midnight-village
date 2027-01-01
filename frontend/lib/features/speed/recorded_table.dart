import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/websocket/websocket_channel.dart';
import 'recording.dart';

/// Stands where the game server is: answers the app's requests and talks on
/// its sockets from a [Recording], one step at a time. Nothing it is asked
/// leaves the phone: what was not recorded fails here and is in [missed].
class RecordedTable implements HttpClientAdapter {
  RecordedTable(this._recording, {DateTime Function()? now})
    : _now = now ?? DateTime.now {
    _enter(0);
  }

  /// No host has this name, so a request that slipped past has nowhere to go.
  static const origin = 'http://speed-run.invalid';
  static const _api = '/api';

  /// A quick line's round trip, so an answer and the tap that asked for it
  /// are never worked out in one picture.
  static const roundTrip = Duration(milliseconds: 50);

  final Recording _recording;
  final DateTime Function() _now;

  final missed = <String>[];
  final _channels = <_RecordedChannel>{};
  final _moved = <String, String>{};
  late DateTime _enteredAt;
  var _step = 0;

  String get step => _steps[_step].name;
  List<RecordedStep> get _steps => _recording.steps;

  void _enter(int index) {
    _step = index;
    _enteredAt = _now().toUtc();
  }

  /// The rest of the table brings the game to the step [name].
  void advance(String name) {
    while (step != name) {
      _next();
    }
  }

  void _next() {
    _enter(_step + 1);
    for (final channel in [..._channels]) {
      _steps[_step].says[channel.socket]!.forEach(channel.say);
    }
  }

  static final _time = RegExp(
    r'\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?(?:Z|\+00:00)',
  );

  /// [body] with its times moved by as much as the replay runs after the
  /// recording. A time told twice is moved alike both times.
  String _today(String body) => body.replaceAllMapped(
    _time,
    (said) => _moved[said[0]!] ??= DateTime.parse(
      said[0]!,
    ).add(_enteredAt.difference(_steps[_step].at)).toIso8601String(),
  );

  String _beat(String socket) => _today(
    _steps
            .take(_step + 1)
            .map((step) => step.beats[socket])
            .nonNulls
            .lastOrNull ??
        '{"type":"beat","every":5}',
  );

  String? _read(String path) => _steps
      .take(_step + 1)
      .map((step) => step.reads[path])
      .nonNulls
      .lastOrNull;

  String? _post(String path) {
    if (_step + 1 < _steps.length && _steps[_step + 1].by == path) _next();
    return _steps
        .take(_step + 1)
        .where((step) => step.by == path)
        .lastOrNull
        ?.answer;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    await Future<void>.delayed(roundTrip);
    final asked = options.uri.path;
    final path = asked.startsWith(_api) ? asked.substring(_api.length) : asked;
    final body = options.method == 'GET' ? _read(path) : _post(path);
    if (body == null) {
      missed.add(
        '${options.method} ${path.replaceAll(RegExp(r'[0-9a-f-]{36}'), ':id')}',
      );
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'Not in the recording',
      );
    }
    final now = _now().millisecondsSinceEpoch / 1000;
    return ResponseBody.fromString(
      _today(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        'server-now': [now.toStringAsFixed(1)],
      },
    );
  }

  @override
  void close({bool force = false}) {}

  WebSocketChannelInterface open(Uri uri) {
    late final _RecordedChannel channel;
    channel = _RecordedChannel(
      uri.path.contains('/ws/game/') ? 'game' : 'lobby',
      beat: _beat,
      onClosed: () => _channels.remove(channel),
    );
    _channels.add(channel);
    return channel;
  }
}

class _RecordedChannel implements WebSocketChannelInterface {
  _RecordedChannel(this.socket, {required this.beat, required this.onClosed}) {
    say(beat(socket));
    final every = (jsonDecode(beat(socket)) as Map)['every'] as num;
    _beats = Timer.periodic(
      Duration(milliseconds: (every * 1000).round()),
      (_) => say(beat(socket)),
    );
  }

  final String socket;
  final String Function(String socket) beat;
  final void Function() onClosed;

  final _heard = StreamController<dynamic>();
  late final Timer _beats;

  void say(String message) {
    if (!isClosed) _heard.add(message);
  }

  @override
  Stream<dynamic> get stream => _heard.stream;

  @override
  Future<void> get ready => Future.value();

  @override
  bool get isClosed => _heard.isClosed;

  @override
  void send(dynamic data) {}

  @override
  Future<void> close([int? code, String? reason]) async {
    if (isClosed) return;
    _beats.cancel();
    onClosed();
    unawaited(_heard.close());
  }
}
