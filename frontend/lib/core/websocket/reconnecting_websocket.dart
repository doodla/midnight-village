import 'dart:async';
import 'dart:convert';
import 'dart:math' show min;

import '../logging/app_logger.dart';
import '../perf/perf.dart';
import '../storage/token_storage.dart';
import 'live_websocket_channel.dart';
import 'websocket_channel.dart';

/// Factory type for creating underlying WebSocket channels.
///
/// The default factory wraps the real `web_socket_channel` package.
/// Inject a mock factory in tests via the [ReconnectingWebSocket] constructor.
typedef WebSocketChannelFactory = WebSocketChannelInterface Function(Uri uri);

/// Production WebSocket client with automatic exponential-backoff reconnection.
///
/// An established connection gets one immediate retry. Opening failures
/// and repeated drops start at [initialBackoff] and failures double the wait
/// up to [maxBackoff].
///
/// JWT is re-read from [tokenStorage] on every connection attempt so that
/// a token refreshed by [AuthInterceptor] is always used.
///
/// Usage:
/// ```dart
/// final ws = ReconnectingWebSocket(url: wsUrl, tokenStorage: storage);
/// await ws.connect();
/// ws.stream.listen(handleEvent);
/// ws.send({'type': 'ready'});
/// ws.dispose();
/// ```
class ReconnectingWebSocket implements WebSocketChannelInterface {
  ReconnectingWebSocket({
    required String url,
    required TokenStorage tokenStorage,
    Duration initialBackoff = const Duration(seconds: 1),
    Duration maxBackoff = const Duration(seconds: 2),
    Duration openTimeout = const Duration(seconds: 10),
    WebSocketChannelFactory? channelFactory,
    this.at,
    this.expectsBeat = false,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       _url = url,
       _openTimeout = openTimeout,
       _tokenStorage = tokenStorage,
       _initialBackoff = initialBackoff,
       _maxBackoff = maxBackoff,
       _channelFactory = channelFactory ?? _defaultFactory,
       _currentBackoff = initialBackoff;

  final String _url;

  /// Where this phone is, in the server's words (`at=` in the address, asked
  /// anew at each opening): a server that sees the phone is behind sends what
  /// it missed as the new connection's first frame. The stage alone, which
  /// the whole table knows; never a role or anything of this player's.
  final String Function()? at;

  /// Whether a server not heard from yet is taken to beat ([_patience]).
  final bool expectsBeat;
  final TokenStorage _tokenStorage;
  final Duration _initialBackoff;

  /// The longest wait between two attempts. Short on purpose: on an awake
  /// phone whose network never went, nothing else brings a socket back, and
  /// after a deploy the server gives phones seconds, not half a minute, to be
  /// back before it counts them away. A table is a handful of phones, so there
  /// is no crowd to hold off. (Until "connected" meant "open", the backoff was
  /// reset on every attempt and a phone retried every second.)
  final Duration _maxBackoff;

  /// The longest an opening connection is waited for before it counts as
  /// failed and the next attempt is scheduled. It bounds a server that never
  /// answers; a healthy one answers in a fraction of a second, and nothing
  /// waits this out.
  final Duration _openTimeout;
  final WebSocketChannelFactory _channelFactory;

  /// Counts connection attempts, so what a superseded attempt hears late (its
  /// channel closing, its opening failing) is not taken for the current one's.
  int _attempt = 0;
  final _firstOpen = Completer<void>();

  Duration _currentBackoff;
  DateTime? _lastImmediate;
  bool _disposed = false;

  Timer? _reconnectTimer;
  final _openTimers = <Timer>{};
  WebSocketChannelInterface? _currentChannel;
  StreamSubscription<dynamic>? _channelSubscription;

  // ---------------------------------------------------------------------------
  // The beat: "connected" is believed only while frames keep coming.
  // ---------------------------------------------------------------------------

  /// Whether this server sends beats (`{"type": "beat", "every": s, ...}`,
  /// every socket as it opens and every `every` seconds), and how often.
  /// Learned from the first beat any socket hears. Forgotten once a socket
  /// had two connections in a row dropped for silence with no beat at all (a
  /// rollback, or an older instance answering during a deploy): they would
  /// otherwise be dropped again and again. "Connected" is then believed as it
  /// is ([_beatless]), until a beat is heard or the phone is back
  /// ([_expectBeats]): it may have been the line, not the server.
  static Duration? _beatEvery;
  static bool _beatless = false;

  /// This socket's own: one line's death silences every open socket at once.
  int _beatlessInARow = 0;

  /// Forgets what was learned of the server's beat (tests).
  static void forgetTheBeat() {
    _beatEvery = null;
    _beatless = false;
  }

  void _expectBeats() {
    _beatless = false;
    _beatlessInARow = 0;
  }

  final DateTime Function() _now;

  /// When the current connection last heard a frame, on the wall clock: what
  /// [verify] compares, since a phone's timers may not run while it sleeps.
  DateTime? _lastHeard;
  bool _heardBeat = false;

  /// Whether the connection now up has heard its first beat. The server sends
  /// it after what the phone missed: a frame from before it may be old news.
  bool get heardBeat => _heardBeat;

  /// When the connection now opening was started, on the same clock (null:
  /// none is opening).
  DateTime? _openingSince;

  /// While the app is hidden ([pause]) nothing watches the silence; [verify]
  /// decides by the clock when it comes back.
  bool _paused = false;

  /// How long a connection may be silent before it counts as dead: two beats
  /// and a half (a line that stands still for 4 s and then lives stays under
  /// it). Before any pace is known, it gets what an opening gets
  /// ([_openTimeout]): the server reads its database between accepting and
  /// its first beat. Null: this server sends none.
  Duration? get _patience {
    if (_probing) return _quiet + _reply;
    // A server test reads the next line (backend/tests/app_socket.py).
    if (_beatEvery != null) return _beatEvery! * 2.5;
    return expectsBeat && !_beatless ? _openTimeout : null;
  }

  /// Fires when this connection has heard nothing for its [_patience]: it is
  /// dead though it looks open (a phone that slept, a network that
  /// changed under it), so it is closed and opened again, and opening again
  /// reads everything the screen depends on.
  Timer? _silence;

  /// Drops the connection of the current attempt (closes it; the usual
  /// "disconnected", then the reconnect).
  void Function()? _dropCurrent;

  /// Closes the current connection and opens a new one at once ([verify]).
  void Function()? _reopenCurrent;

  /// A frame came on the current connection: the clock starts again.
  void _heard() {
    _lastHeard = _now();
    _watch(_patience);
  }

  // An active ballot cannot wait for the ordinary heartbeat. Only probe
  // after a quiet stretch. Any frame proves the connection is still alive.
  static const _quiet = Duration(milliseconds: 500);
  static const _reply = Duration(milliseconds: 900);
  bool _probing = false;

  set probeWhenQuiet(bool enabled) {
    if (_disposed || enabled == _probing) return;
    _probing = enabled;
    _watch(_patience);
  }

  void _probe(Duration remaining) {
    _silence = Timer(remaining, () => _dropCurrent?.call());
    try {
      send('{"type":"ping"}');
    } catch (_) {
      _dropCurrent?.call();
    }
  }

  /// The silence watchdog, due in [due] (none: no beat known, or paused).
  void _watch(Duration? due) {
    _silence?.cancel();
    _silence = null;
    if (due == null || _paused || _dropCurrent == null) return;
    if (_probing) {
      final delay = due - _reply;
      if (delay <= Duration.zero) {
        _probe(due);
      } else {
        _silence = Timer(delay, () => _probe(_reply));
      }
      return;
    }
    _silence = Timer(due, () {
      logger.w('WebSocket silent for too long: opening it again');
      if (!_heardBeat && ++_beatlessInARow >= 2) {
        logger.w('WebSocket: two silences without a beat; not expecting one');
        _beatEvery = null;
        _beatless = true;
      }
      _currentBackoff = Duration.zero; // it has been waited for already
      _dropCurrent?.call();
    });
  }

  /// Learns from [event] if it is the server's beat (it is passed on like any
  /// event: the screens read the table's token on it).
  void _learn(dynamic event) {
    if (event is! String || event.length > 200 || !event.contains('"beat"')) {
      return;
    }
    try {
      final frame = jsonDecode(event);
      if (frame is! Map || frame['type'] != 'beat') return;
      final every = frame['every'];
      if (every is num && every > 0) {
        _beatEvery = Duration(milliseconds: (every * 1000).round());
        _heardBeat = true;
        _expectBeats();
      }
    } on FormatException {
      return;
    }
  }

  final _disposers = <void Function()>[];

  /// Runs [then] when this socket is disposed (what is held for its life).
  void whenDisposed(void Function() then) => _disposers.add(then);

  /// The app is hidden: the silence is not watched until [verify].
  void pause() {
    _paused = true;
    _watch(null);
  }

  /// The app came back to the foreground. A socket that is down is tried at
  /// once; one that missed a beat by the wall clock while the phone was away
  /// may be dead though it looks open, so it is reopened at once (opening
  /// reads everything again). True when it reconnects (its "connected" reads
  /// what the screen depends on); false when it is hearing its beats (or this
  /// server sends none), and the watchdog goes on from the clock.
  ///
  /// One still opening for longer than [_maxBackoff] was most likely started
  /// on a network the phone has since left: it is replaced at once, not
  /// waited for until [_openTimeout]. False then: the new one may not open
  /// either, so the screen reads for itself.
  bool verify() {
    if (_disposed) return false;
    _paused = false;
    _expectBeats();
    if (_reconnectTimer?.isActive ?? false) {
      _reconnectTimer?.cancel();
      unawaited(_doConnect(isReconnect: true));
      return true;
    }
    final opening = _openingSince;
    if (opening != null && _now().difference(opening) > _maxBackoff) {
      unawaited(_doConnect(isReconnect: true));
      return false;
    }
    final patience = _patience;
    final last = _lastHeard;
    if (patience == null || last == null || _dropCurrent == null) return false;
    final quiet = _now().difference(last);
    final every = _beatEvery;
    if (quiet >= (_probing || every == null ? patience : every * 1.2)) {
      _reopenCurrent?.call();
      return true;
    }
    _watch(patience - quiet);
    return false;
  }

  /// The phone is on a network again, or on another one: a connection from
  /// before is most likely dead though it looks open, so it is opened again
  /// at once, whatever its last beat (opening reads everything again), and
  /// one still opening or waiting to is tried on the new network now. Hidden:
  /// left for [verify], which takes it for silent unless a frame came since.
  void networkReturned() {
    if (_disposed) return;
    _expectBeats();
    if (_paused) {
      final longAgo = DateTime.utc(1970);
      if (_lastHeard != null) _lastHeard = longAgo;
      if (_openingSince != null) _openingSince = longAgo;
    } else if ((_reconnectTimer?.isActive ?? false) || _openingSince != null) {
      _reconnectTimer?.cancel();
      unawaited(_doConnect(isReconnect: true));
    } else {
      _reopenCurrent?.call();
    }
  }

  final _messageController = StreamController<dynamic>.broadcast(sync: true);
  final _stateController = StreamController<WebSocketConnectionState>.broadcast(
    sync: true,
  );

  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  /// Broadcast stream of connection state transitions.
  Stream<WebSocketConnectionState> get connectionState =>
      _stateController.stream;

  // ---------------------------------------------------------------------------
  // WebSocketChannelInterface
  // ---------------------------------------------------------------------------

  @override
  Stream<dynamic> get stream => _messageController.stream;

  /// Completes the first time a connection is open, or at [dispose]; never
  /// with an error (a failed opening is tried again, it is not the end). It
  /// stays complete through later drops: [connectionState] says what the
  /// socket is now.
  @override
  Future<void> get ready => _firstOpen.future;

  @override
  void send(dynamic data) => _currentChannel?.send(data);

  @override
  Future<void> close([int? code, String? reason]) async => dispose();

  @override
  bool get isClosed => _disposed;

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  /// Starts the initial connection attempt.
  ///
  /// Emits [WebSocketConnectionState.connecting] immediately, and
  /// [WebSocketConnectionState.connected] when the server has accepted the
  /// connection. If it cannot be opened, begins the backoff reconnect loop.
  Future<void> connect() async {
    if (_disposed) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _currentBackoff = _initialBackoff;
    await _doConnect(isReconnect: false);
  }

  /// Cancels any pending reconnect timer and releases all resources.
  ///
  /// After [dispose], [isClosed] is `true`. No further reconnection attempts
  /// will be made.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (!_firstOpen.isCompleted) _firstOpen.complete();
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _silence?.cancel();
    for (final then in _disposers) {
      then();
    }
    _disposers.clear();
    for (final timer in _openTimers) {
      timer.cancel();
    }
    _openTimers.clear();
    unawaited(_channelSubscription?.cancel() ?? Future.value());
    _channelSubscription = null;
    unawaited(_currentChannel?.close() ?? Future.value());
    _currentChannel = null;
    // A synchronous listener may dispose us during its own callback.
    scheduleMicrotask(() {
      unawaited(_messageController.close());
      unawaited(_stateController.close());
    });
  }

  // ---------------------------------------------------------------------------
  // Internal connection logic
  // ---------------------------------------------------------------------------

  Future<void> _doConnect({required bool isReconnect}) async {
    if (_disposed) return;
    final attempt = ++_attempt;
    _emitState(WebSocketConnectionState.connecting);
    final token = await _tokenStorage.accessToken;
    if (_disposed || attempt != _attempt) return;

    final uri = _buildUri(token);
    var over = false;

    // This attempt's connection is gone (it never opened, or it closed): once.
    void lost() {
      if (over || _disposed || attempt != _attempt) return;
      over = true;
      _onChannelClosed();
    }

    final WebSocketChannelInterface channel;
    try {
      channel = _channelFactory(uri);
    } catch (e, stack) {
      logger.w('WebSocket connect failed', error: e, stackTrace: stack);
      if (!isReconnect) {
        // Emit disconnected once before entering the reconnect loop so
        // listeners see the full state transition.
        _emitState(WebSocketConnectionState.disconnected);
      }
      _scheduleReconnect();
      return;
    }

    unawaited(_channelSubscription?.cancel() ?? Future.value());
    // An earlier attempt's channel is never left open behind this one: the
    // server would hold a socket nobody listens to.
    final earlier = _currentChannel;
    if (earlier != null && !earlier.isClosed) unawaited(earlier.close());
    _currentChannel = channel;
    _openingSince = _now();
    _heardBeat = false; // this connection's own (its first beat may come early)
    // Listened to from the start: nothing the server sends once the
    // connection opens can arrive before there is a listener.
    _channelSubscription = channel.stream.listen(
      (event) {
        // A connection being dropped passes nothing on and starts no clock.
        if (!_disposed && !over && attempt == _attempt) {
          Perf.recorder.socketMessage(_url, event);
          _learn(event); // a beat may teach the pace first
          _heard();
          if (!_isPong(event)) _messageController.add(event);
        }
      },
      onError: (Object _) => lost(),
      onDone: lost,
      cancelOnError: false,
    );

    // Making the channel only STARTS the connection. "Connected" is said when
    // the server has accepted it, and not before: whoever reads state again on
    // "connected" must not read before the socket can hear what follows.
    final opened = Completer<void>();
    // Each attempt has its own timer: one that is superseded still gives up.
    late final Timer giveUp;
    giveUp = Timer(_openTimeout, () {
      _openTimers.remove(giveUp);
      if (!opened.isCompleted) {
        opened.completeError(TimeoutException('not open in $_openTimeout'));
      }
    });
    _openTimers.add(giveUp);
    unawaited(
      channel.ready.then(
        (_) {
          if (!opened.isCompleted) opened.complete();
        },
        onError: (Object e) {
          if (!opened.isCompleted) opened.completeError(e);
        },
      ),
    );
    try {
      await opened.future;
    } catch (e) {
      logger.w('WebSocket did not open', error: e);
      if (!over && !_disposed && attempt == _attempt) {
        unawaited(channel.close());
        lost();
      }
      return;
    } finally {
      giveUp.cancel();
      _openTimers.remove(giveUp);
    }
    if (over || _disposed || attempt != _attempt) return;
    _openingSince = null;
    _currentBackoff = _initialBackoff; // an open connection resets the backoff
    if (!_firstOpen.isCompleted) _firstOpen.complete();
    _dropCurrent = () {
      if (over || _disposed || attempt != _attempt) return;
      unawaited(channel.close());
      lost();
    };
    _reopenCurrent = () {
      if (over || _disposed || attempt != _attempt) return;
      over = true;
      unawaited(channel.close());
      _endConnection();
      // Straight to the new connection: no backoff, no "reconnecting" (whose
      // read the new connection's "connected" makes anyway).
      _emitState(WebSocketConnectionState.disconnected);
      unawaited(_doConnect(isReconnect: true));
    };
    _heard();
    _emitState(WebSocketConnectionState.connected);
  }

  bool _isPong(dynamic event) {
    if (event is! String || event.length > 64 || !event.contains('"pong"')) {
      return false;
    }
    try {
      final frame = jsonDecode(event);
      return frame is Map && frame['type'] == 'pong';
    } on FormatException {
      return false;
    }
  }

  void _onChannelClosed() {
    final open = _dropCurrent != null;
    _endConnection();
    _emitState(WebSocketConnectionState.disconnected);
    // One immediate attempt per interval, even if a server repeatedly
    // accepts then closes. A failed opening still triggers the HTTP read
    // on "reconnecting". An immediate success only needs the "connected" read.
    final last = _lastImmediate;
    if (open &&
        !_paused &&
        _currentBackoff != Duration.zero &&
        (last == null || _now().difference(last) >= _initialBackoff)) {
      _lastImmediate = _now();
      unawaited(_doConnect(isReconnect: true));
      return;
    }
    _scheduleReconnect();
  }

  void _endConnection() {
    _probing = false;
    _silence?.cancel();
    _silence = null;
    _dropCurrent = null;
    _reopenCurrent = null;
    _lastHeard = null;
    _openingSince = null;
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    _emitState(WebSocketConnectionState.reconnecting);

    final backoff = _currentBackoff;
    _currentBackoff = backoff == Duration.zero
        ? _initialBackoff
        : Duration(
            milliseconds: min(
              backoff.inMilliseconds * 2,
              _maxBackoff.inMilliseconds,
            ),
          );

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(backoff, () {
      if (!_disposed) unawaited(_doConnect(isReconnect: true));
    });
  }

  Uri _buildUri(String? token) {
    final base = Uri.parse(_url);
    final params = Map<String, String>.from(base.queryParameters);
    if (token != null) {
      params['token'] = token;
    }
    if (at case final at?) params['at'] = at();
    return base.replace(queryParameters: params);
  }

  void _emitState(WebSocketConnectionState state) {
    if (!_disposed && !_stateController.isClosed) {
      Perf.recorder.socketState(_url, state);
      _stateController.add(state);
    }
  }

  // ---------------------------------------------------------------------------
  // Default factory (production)
  // ---------------------------------------------------------------------------

  static WebSocketChannelInterface _defaultFactory(Uri uri) =>
      LiveWebSocketChannel(uri);
}
