import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'audio_backend.dart';
import 'sound_set.dart';

/// Web Audio under the [SoundEngine]: one context, made in the first
/// gesture; a file is fetched and decoded by the browser (`decodeAudioData`),
/// so its bytes and samples stay on the browser's side and never pass
/// through Dart. A cue is a new `AudioBufferSourceNode` on a decoded buffer,
/// started in the same call as the tap. A theme variant is a looping source
/// (`loop`, with the file's loop points when it has them: a sample-exact
/// loop with no gap) through its own gain, crossfaded with gain ramps.
///
/// Pure `package:web`, no Flutter, so `tool/audio_proof/` compiles the same
/// code for a real browser. [open] may make an `OfflineAudioContext` there.
class WebAudioBackend implements AudioBackend {
  WebAudioBackend({
    required String Function(String path) urlOf,
    web.BaseAudioContext Function()? create,
  }) : _urlOf = urlOf,
       _create = create;

  final String Function(String) _urlOf;
  final web.BaseAudioContext Function()? _create;

  web.BaseAudioContext? _context;
  web.GainNode? _master;
  final _fetched = <String, Future<JSArrayBuffer>>{};
  web.HTMLAudioElement? _probe;

  /// The context, once open (for the proof's measurements).
  web.BaseAudioContext? get context => _context;

  web.AudioContext? get _live {
    final c = _context;
    return c != null && c.isA<web.AudioContext>()
        ? c as web.AudioContext
        : null;
  }

  @override
  bool get isOpen => _context != null;

  @override
  void open(double gain) {
    if (_context != null) return;
    final context = _create?.call() ?? _live24k();
    final master = context.createGain();
    master.gain.value = gain;
    master.connect(context.destination);
    _context = context;
    _master = master;
  }

  /// 24 kHz: a decoded tune takes half the memory, and nothing in the game's
  /// sound lies above 12 kHz. A browser that refuses the rate gets its own.
  static web.AudioContext _live24k() {
    _mixWithOthers();
    try {
      return web.AudioContext(web.AudioContextOptions(sampleRate: 24000));
    } on Object {
      return web.AudioContext();
    }
  }

  /// Safari: the table's own music goes on under the game's
  /// (`navigator.audioSession`, which no other browser has: they mix).
  static void _mixWithOthers() {
    final navigator = web.window.navigator as JSObject;
    if (!navigator.has('audioSession')) return;
    (navigator['audioSession'] as JSObject?)?['type'] = 'ambient'.toJS;
  }

  @override
  bool? get activated {
    final navigator = web.window.navigator as JSObject;
    if (!navigator.has('userActivation')) return null;
    return web.window.navigator.userActivation.hasBeenActive;
  }

  @override
  void discard() {
    _context = null;
    _master = null;
  }

  @override
  AudioState get state => switch (_context?.state) {
    'running' => AudioState.running,
    'closed' => AudioState.closed,
    'interrupted' => AudioState.interrupted,
    _ => AudioState.suspended,
  };

  @override
  double get now => _context?.currentTime ?? 0;

  @override
  double get wallClock =>
      // The proof's own context measures from the tune's first bar.
      _create == null ? DateTime.now().millisecondsSinceEpoch / 1000 : 0;

  @override
  double get baseLatency {
    final live = _live;
    // Not every browser has it (older Safari): 0 then.
    if (live == null || !(live as JSObject).has('baseLatency')) return 0;
    final v = live.baseLatency;
    return v.isFinite && v > 0 ? v : 0;
  }

  @override
  Future<void> resume() async {
    final live = _live;
    if (live != null) await live.resume().toDart;
  }

  @override
  Future<void> suspend() async {
    final live = _live;
    if (live != null) await live.suspend().toDart;
  }

  static const _types = {
    'ogg': 'audio/ogg',
    'oga': 'audio/ogg',
    'opus': 'audio/ogg; codecs="opus"',
    'm4a': 'audio/mp4',
    'mp4': 'audio/mp4',
    'aac': 'audio/aac',
    'mp3': 'audio/mpeg',
    'wav': 'audio/wav',
  };

  @override
  bool canDecode(String path) {
    final type = _types[path.split('.').last.toLowerCase()];
    if (type == null) return false;
    final probe = _probe ??= web.HTMLAudioElement();
    return probe.canPlayType(type).isNotEmpty;
  }

  @override
  Future<void> fetch(String path) => _bytes(path);

  /// Behind whatever the game itself is asking for. A fetch that failed is
  /// forgotten, so the next ask sends it again.
  Future<JSArrayBuffer> _bytes(String path) =>
      _fetched.putIfAbsent(path, () async {
        try {
          final response = await web.window
              .fetch(_urlOf(path).toJS, web.RequestInit(priority: 'low'))
              .toDart;
          if (!response.ok) throw StateError('$path: HTTP ${response.status}');
          return await response.arrayBuffer().toDart;
        } on Object {
          unawaited(_fetched.remove(path));
          rethrow;
        }
      });

  @override
  Future<Clip> decode(String path) async {
    final context = _context;
    if (context == null) throw StateError('decode before open');
    final Future<JSArrayBuffer> bytes = _bytes(path);
    // decodeAudioData takes the buffer over: a later decode fetches again
    // (from the browser's cache).
    unawaited(_fetched.remove(path));
    final buffer = await context.decodeAudioData(await bytes).toDart;
    return Clip(buffer, buffer.duration);
  }

  @override
  void release(Clip clip) {}

  @override
  void master(double to, double seconds) {
    final context = _context;
    final master = _master;
    if (context == null || master == null) return;
    _ramp(master.gain, context.currentTime, to, seconds);
  }

  @override
  void fire(Clip clip) {
    final context = _context!;
    final source = context.createBufferSource()
      ..buffer = clip.native as web.AudioBuffer;
    source.connect(_master!);
    source.onended = ((web.Event _) => source.disconnect()).toJS;
    source.start();
  }

  @override
  Shot shoot(
    Clip clip, {
    required double gain,
    required void Function() ended,
  }) {
    final context = _context!;
    final own = context.createGain()..gain.value = gain;
    own.connect(_master!);
    final source = context.createBufferSource()
      ..buffer = clip.native as web.AudioBuffer;
    source.connect(own);
    source.onended = ((web.Event _) {
      source.disconnect();
      own.disconnect();
      ended();
    }).toJS;
    source.start();
    return Shot((source, own));
  }

  @override
  void cut(Shot shot, double seconds) {
    final context = _context;
    if (context == null) return;
    final (source, own) =
        shot.native as (web.AudioBufferSourceNode, web.GainNode);
    final now = context.currentTime;
    _ramp(own.gain, now, 0, seconds);
    source.stop(now + seconds);
  }

  @override
  Voice loop(
    Clip clip,
    ThemeVariant variant, {
    required double at,
    required double offset,
    required double fadeIn,
    LoopPoints? points,
    Tone tone = Tone.open,
    double into = 0,
  }) {
    final context = _context!;
    final gain = context.createGain();
    gain.gain
      // What a fade out starts from where a browser does not tell a ramp's
      // value.
      ..value = tone.level
      ..setValueAtTime(0, at)
      ..linearRampToValueAtTime(tone.level, at + fadeIn);
    gain.connect(_master!);
    final source = loopSource(
      context,
      clip.native as web.AudioBuffer,
      points: points,
    );
    web.AudioNode last = source;
    if (tone.lowPass case final hertz?) {
      for (final q in _steep) {
        final filter = context.createBiquadFilter()
          ..type = 'lowpass'
          ..frequency.value = hertz
          ..Q.value = q;
        last.connect(filter);
        last = filter;
      }
    }
    if (tone.pulse case final pulse?) {
      // Laid out ahead on the audio clock: a busy page never makes it stumble.
      final beat = context.createGain();
      final level = beat.gain..value = 0;
      for (final (at: stroke, :strength) in pulse.strokes(into: into)) {
        level
          ..setTargetAtTime(strength, at + stroke, 0.012)
          ..setTargetAtTime(0, at + stroke + 0.07, 0.06);
      }
      last.connect(beat);
      last = beat;
    }
    web.OscillatorNode? bow;
    if (tone.tremble case final times?) {
      // A square wave with its corners rounded: struck, and let go.
      final trembling = context.createGain()..gain.value = 0.65;
      final rounded = context.createBiquadFilter()
        ..type = 'lowpass'
        ..frequency.value = 14;
      final depth = context.createGain()..gain.value = 0.35;
      bow = context.createOscillator()
        ..type = 'square'
        ..frequency.value = times;
      bow.connect(rounded);
      rounded.connect(depth);
      depth.connect(trembling.gain);
      last.connect(trembling);
      last = trembling;
      bow.start(at);
    }
    last.connect(gain);
    source.start(at, offset);
    return Voice((source, gain, bow), variant);
  }

  /// Two filters in a row, 24 dB an octave with no bump (Butterworth; a
  /// low-pass's Q is in decibels).
  static const _steep = [-5.33, 2.32];

  /// A looping source on [buffer], over [points] when given (the proof
  /// renders the same node offline).
  static web.AudioBufferSourceNode loopSource(
    web.BaseAudioContext context,
    web.AudioBuffer buffer, {
    LoopPoints? points,
  }) {
    final source = context.createBufferSource()
      ..buffer = buffer
      ..loop = true;
    if (points != null) {
      source
        ..loopStart = points.start
        ..loopEnd = points.end;
    }
    return source;
  }

  @override
  void fadeOut(
    Voice voice,
    double seconds, {
    double? at,
    void Function()? ended,
    bool falls = false,
  }) {
    final context = _context;
    if (context == null) return;
    final (source, gain, bow) =
        voice.native
            as (web.AudioBufferSourceNode, web.GainNode, web.OscillatorNode?);
    final now = context.currentTime;
    final from = at == null || at < now ? now : at;
    _ramp(gain.gain, now, 0, seconds, from: from);
    source.onended = ((web.Event _) {
      source.disconnect();
      gain.disconnect();
      ended?.call();
    }).toJS;
    source.stop(from + seconds);
    bow?.stop(from + seconds);
    if (!falls) return;
    for (final speed in [source.playbackRate, ?bow?.frequency]) {
      speed
        ..setValueAtTime(speed.value, from)
        ..exponentialRampToValueAtTime(speed.value / 4, from + seconds);
    }
  }

  /// Ramps [param] from where it is to [to] over [s] seconds starting at
  /// [from] (now by default), holding it until then.
  static void _ramp(
    web.AudioParam param,
    double now,
    double to,
    double s, {
    double? from,
  }) {
    final start = from ?? now;
    final value = param.value;
    param
      ..cancelScheduledValues(now)
      ..setValueAtTime(value, now);
    if (start > now) param.setValueAtTime(value, start);
    param.linearRampToValueAtTime(to, start + s);
  }

  /// The events that are a user activation whatever the pointer (HTML's
  /// activation-triggering events). A touch's pointerdown is not one on
  /// Android, so a context made or resumed there may stay suspended; a
  /// mouse's pointerdown is, and [_activeNow] says so.
  static const _activating = {'pointerup', 'touchend', 'click', 'keydown'};

  static const _gestures = [
    'pointerdown',
    'pointerup',
    'touchend',
    'mousedown',
    'keydown',
    'click',
  ];

  @override
  void listen({
    required void Function(bool activates) gesture,
    required void Function(bool shown) visible,
  }) {
    // On the window, in the capture phase: it runs before the app sees the
    // event, so the tap that unlocks is already inside a gesture. Passive:
    // it never holds a scroll or a touch.
    final options = web.AddEventListenerOptions(capture: true, passive: true);
    final onGesture = ((web.Event e) => gesture(
      _activating.contains(e.type) || _activeNow(),
    )).toJS;
    for (final type in _gestures) {
      web.window.addEventListener(type, onGesture, options);
    }
    web.document.addEventListener(
      'visibilitychange',
      ((web.Event _) => visible(
        web.document.visibilityState == 'visible',
      )).toJS,
    );
  }

  /// Whether the page holds a transient user activation now
  /// (`navigator.userActivation.isActive`; false where it is missing).
  static bool _activeNow() {
    final navigator = web.window.navigator as JSObject;
    if (!navigator.has('userActivation')) return false;
    return web.window.navigator.userActivation.isActive;
  }
}
