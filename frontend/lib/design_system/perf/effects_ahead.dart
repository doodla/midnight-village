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
/// It draws only while the page has stood still for a second with no finger
/// down: a touch, an arrival or any other frame stops it after the one small
/// piece it is at, and it goes on a still second later. The page itself is not
/// drawn for it. Not [ready], it stops; ready again, it goes on. What was
/// drawn is not drawn again, whoever sits down, until the page was away: the
/// browser may then have dropped what was built. What fails is left for the
/// next time it is ready.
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

  /// A moment is drawn in [pieces], [down] rows of [across]: a tap waits for
  /// the one being drawn, never for a whole screen.
  static const across = 4, down = 16, pieces = across * down;

  /// Forgets what was drawn, as the page being away does.
  @visibleForTesting
  static void forget() => _Drawn.instance.pieces = {};

  @override
  State<EffectsAhead> createState() => _EffectsAheadState();
}

/// A clock that stands. Were its status `forward`, `PartedScreen` would take
/// each part of the next screen for one just arrived, and not draw it.
class _Still extends AlwaysStoppedAnimation<double> {
  const _Still(super.value);

  @override
  AnimationStatus get status => AnimationStatus.completed;
}

/// One of a moment's pieces, as one reads a page.
typedef _Piece = (double moment, int place);

/// The pieces drawn since the page was last away, for as long as the app is
/// open. One begun before that is told to the set it began with.
class _Drawn with WidgetsBindingObserver {
  _Drawn._() {
    WidgetsBinding.instance.addObserver(this);
  }

  static final instance = _Drawn._();

  var pieces = <_Piece>{};

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden) pieces = {};
  }
}

class _EffectsAheadState extends State<EffectsAhead>
    with WidgetsBindingObserver {
  late final bool _supported = widget.supported ?? drawsOnItsOwnThread;
  final _page = GlobalKey();

  final _fingers = <int>{};
  var _touches = 0;
  Completer<void>? _lifted;
  Completer<void>? _paused;
  Timer? _pausing;

  /// The last frame and touch when the page was last found still.
  (Duration, int)? _seenStill;

  /// The moment laid out off the page.
  double? _up;

  /// The moment last taken down for its pictures.
  double? _unread;
  var _running = false;

  static const _rest = Duration(seconds: 1);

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
    if (!_supported || widget.ready == old.ready) return;
    widget.ready ? unawaited(_run()) : _wake();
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
      _wake();
    }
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

  _Piece? get _next {
    for (final moment in widget.moments) {
      for (var place = 0; place < EffectsAhead.pieces; place++) {
        final piece = (moment, place);
        if (!_Drawn.instance.pieces.contains(piece)) return piece;
      }
    }
    return null;
  }

  OffPageElement get _offPage => _page.currentContext! as OffPageElement;

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    try {
      while (_next != null && await _rested()) {
        final piece = _next;
        if (piece == null) break;
        if (_up != piece.$1) {
          _lay(piece.$1);
          if (_unread != piece.$1 && _reading) {
            // A picture read while it is shown would ask for a frame.
            _unread = piece.$1;
            _takeDown();
          }
          // A touch waiting its turn is heard before the first piece.
          await _pause(Duration.zero);
          continue;
        }
        final drawn = _Drawn.instance.pieces;
        await _draw(piece.$2);
        drawn.add(piece);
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
      if (mounted && _up != null) _takeDown();
    }
  }

  bool get _reading =>
      PaintingBinding.instance.imageCache.pendingImageCount > 0;

  void _takeDown() {
    _offPage.clear();
    _up = null;
  }

  Size get _size => (context.findRenderObject()! as RenderBox).size;

  void _lay(double moment) {
    _offPage.show(
      widget.scene(context, _Still(moment)),
      size: _size,
      pixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
    _up = moment;
  }

  Future<void> _draw(int place) async {
    const across = EffectsAhead.across;
    final piece = Size(_size.width / across, _size.height / EffectsAhead.down);
    final image = _offPage.draw(
      Offset(place % across * piece.width, place ~/ across * piece.height) &
          piece,
    );
    try {
      await widget.draw(image);
    } finally {
      image.dispose();
    }
  }

  /// Waits until the page has stood still, untouched, for [_rest]. False:
  /// nothing more is wanted.
  Future<bool> _rested() async {
    while (await _still()) {
      final seen = (
        SchedulerBinding.instance.currentSystemFrameTimeStamp,
        _touches,
      );
      if (seen == _seenStill) return true;
      _seenStill = seen;
      await _pause(_rest);
    }
    return false;
  }

  /// Ends after [time], or as nothing more is wanted.
  Future<void> _pause(Duration time) {
    _pausing = Timer(time, _wake);
    return (_paused = Completer<void>()).future;
  }

  void _wake() {
    _pausing?.cancel();
    _paused?.complete();
    _paused = null;
  }

  /// Waits until nothing on the page moves, no finger is on it and every
  /// picture is read. False: nothing more is wanted.
  Future<bool> _still() async {
    final scheduler = SchedulerBinding.instance;
    while (_wanted) {
      if (_fingers.isNotEmpty) {
        // No frame is asked for under a finger that rests.
        await (_lifted ??= Completer<void>()).future;
      } else if (scheduler.hasScheduledFrame ||
          scheduler.transientCallbackCount > 0) {
        await scheduler.endOfFrame;
      } else if (_reading) {
        await _pause(_rest);
      } else {
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    if (!_supported) return widget.child;
    return ViewAnchor(
      view: OffPage(key: _page, view: View.of(context)),
      child: widget.child,
    );
  }
}
