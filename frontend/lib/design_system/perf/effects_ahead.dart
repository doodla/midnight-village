import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../core/perf/perf_env.dart';
import 'off_page.dart';

/// Draws the [moments] of the change of screen to come ([scene], on a clock of
/// its own) once, off the page, while [child] stands still. A browser builds
/// each effect as it is first drawn, which would stop the change as it moves.
///
/// It begins once the page has stood still for a second: an arrival has still
/// gaps of its own. One at a time, and none while a finger is down, anything
/// moves or a picture is still being read. Not [ready], it stops; ready again,
/// it goes on. Each is drawn once, and again after the page was away: the
/// browser may have dropped what was built. What fails is left for the next
/// time it is ready.
///
/// Only where a thread of its own draws the page ([drawsOnItsOwnThread]):
/// elsewhere it would stop the page's own, and is [child] alone.
class EffectsAhead extends StatefulWidget {
  const EffectsAhead({
    super.key,
    required this.ready,
    required this.moments,
    required this.scene,
    required this.child,
    @visibleForTesting this.supported,
    @visibleForTesting this.draw = drawNow,
  });

  final bool ready;

  /// Each from 0 to 1, in the order they are drawn.
  final List<double> moments;
  final Widget Function(BuildContext context, Animation<double> clock) scene;
  final Widget child;
  final bool? supported;
  final Future<void> Function(ui.Image image) draw;

  /// Forgets what was drawn, as the page being away does.
  @visibleForTesting
  static void forget() => _Drawn.instance.moments = {};

  @override
  State<EffectsAhead> createState() => _EffectsAheadState();
}

/// The moments drawn since the page was last away, for as long as the app is
/// open. One begun before that is told to the set it began with.
class _Drawn with WidgetsBindingObserver {
  _Drawn._() {
    WidgetsBinding.instance.addObserver(this);
  }

  static final instance = _Drawn._();

  var moments = <double>{};

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden) moments = {};
  }
}

class _EffectsAheadState extends State<EffectsAhead>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final bool _supported = widget.supported ?? drawsOnItsOwnThread;
  late final _clock = AnimationController(vsync: this);
  final _page = GlobalKey();

  final _fingers = <int>{};
  var _touches = 0;
  Completer<void>? _lifted;
  Completer<void>? _paused;
  Timer? _pausing;

  /// The scene is laid out, off the page.
  var _up = false;
  var _running = false;

  static const _rest = Duration(seconds: 1);
  static const _readAgain = Duration(milliseconds: 200);

  @override
  void initState() {
    super.initState();
    if (!_supported) return;
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_seen);
    unawaited(_run());
  }

  @override
  void didUpdateWidget(EffectsAhead old) {
    super.didUpdateWidget(old);
    if (_supported && widget.ready && !old.ready) unawaited(_run());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_run());
  }

  @override
  void dispose() {
    if (_supported) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_seen);
      WidgetsBinding.instance.removeObserver(this);
      _lifted?.complete();
      _lifted = null;
      _pausing?.cancel();
      _paused?.complete();
      _paused = null;
    }
    _clock.dispose();
    super.dispose();
  }

  void _seen(PointerEvent event) {
    if (event is PointerDownEvent || event is PointerPanZoomStartEvent) {
      _fingers.add(event.pointer);
      _touches++;
    } else if (event is PointerUpEvent ||
        event is PointerCancelEvent ||
        event is PointerPanZoomEndEvent) {
      _fingers.remove(event.pointer);
      if (_fingers.isNotEmpty) return;
      _lifted?.complete();
      _lifted = null;
    }
  }

  bool get _wanted => mounted && widget.ready;

  double? get _next => widget.moments
      .where((moment) => !_Drawn.instance.moments.contains(moment))
      .firstOrNull;

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    try {
      if (!await _rested()) return;
      while (await _still()) {
        final moment = _next;
        if (moment == null) break;
        if (!_up) setState(() => _up = true);
        _clock.value = moment;
        await SchedulerBinding.instance.endOfFrame;
        if (!await _still(reading: true)) break;
        final drawn = _Drawn.instance.moments;
        await _draw();
        drawn.add(moment);
      }
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'effects ahead',
          silent: true,
        ),
      );
    } finally {
      _running = false;
      if (mounted && _up) setState(() => _up = false);
    }
  }

  Future<void> _draw() async {
    final page = _page.currentContext!.findRenderObject()! as RenderOffPage;
    final image = page.draw(MediaQuery.devicePixelRatioOf(context));
    try {
      await widget.draw(image);
    } finally {
      image.dispose();
    }
  }

  /// Waits until the page has stood still, untouched, for [_rest]. False:
  /// nothing more is wanted.
  Future<bool> _rested() async {
    final scheduler = SchedulerBinding.instance;
    while (await _still()) {
      final (drawn, touched) = (_lastFrame, _touches);
      await _pause(_rest);
      if (!_wanted) return false;
      if (drawn == _lastFrame &&
          touched == _touches &&
          !scheduler.hasScheduledFrame) {
        return true;
      }
    }
    return false;
  }

  Duration get _lastFrame =>
      SchedulerBinding.instance.currentSystemFrameTimeStamp;

  /// Ends after [time], or as this is taken down.
  Future<void> _pause(Duration time) {
    final paused = _paused = Completer<void>();
    _pausing = Timer(time, () {
      _paused = null;
      paused.complete();
    });
    return paused.future;
  }

  /// Waits until nothing on the page moves and no finger is on it, and while
  /// pictures are [reading]. False: nothing more is wanted.
  Future<bool> _still({bool reading = false}) async {
    final scheduler = SchedulerBinding.instance;
    while (_wanted) {
      if (_fingers.isNotEmpty) {
        // No frame is asked for under a finger that rests.
        await (_lifted ??= Completer<void>()).future;
      } else if (scheduler.hasScheduledFrame ||
          scheduler.transientCallbackCount > 0) {
        await scheduler.endOfFrame;
      } else if (reading &&
          PaintingBinding.instance.imageCache.pendingImageCount > 0) {
        await _pause(_readAgain);
      } else {
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    if (!_supported) return widget.child;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        if (_up && widget.ready)
          OffPage(
            key: _page,
            child: Builder(builder: (context) => widget.scene(context, _clock)),
          ),
      ],
    );
  }
}
