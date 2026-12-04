import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import 'hanging_lantern.dart';
import 'kit_pieces.dart';
import 'paper_lantern.dart';

/// The screen's own lantern, over [child] (the whole screen), for what is
/// lost with nothing to try (the server out of reach): let down out, with
/// its one curl of smoke, while anything is lost ([LostRegistration]) and no
/// sign shows a lantern of its own (a `LostSign` with its "Try again", a
/// `Waiting`); when nothing is lost any more it relights and is drawn up.
///
/// It lies over the screen and takes no room: nothing else moves. Its short
/// cord starts at the foot of the screen's header ([LanternPlaque]), else
/// at the top of the screen, in the middle, or where a card, a word or a
/// control lies under that, along the edge to the nearest spot with room;
/// a scroll takes it along with the header.
/// It is as large as the room under its spot, down to the first card, word
/// or control, lets it be: never larger than a wait's lantern
/// ([Sizes.hangLantern]), and where it can, not smaller than
/// [Sizes.hangLanternLeast].
class ScreenLantern extends StatefulWidget {
  const ScreenLantern({super.key, required this.child});

  final Widget child;

  /// How many lost signs show no lantern of their own.
  static final lost = ValueNotifier<int>(0);

  /// How many signs show a lantern of their own.
  static final owned = ValueNotifier<int>(0);

  /// Its cord, from the edge to the lantern's cap.
  static const cord = Space.xs;

  @override
  State<ScreenLantern> createState() => _ScreenLanternState();
}

/// The foot of a screen's header: the edge the screen's own lantern hangs
/// from ([ScreenLantern]), and an edge like any other ([LanternEdge]).
class LanternPlaque extends LanternEdge {
  const LanternPlaque({super.key, super.child});
}

/// Where the lantern hangs, in the screen's own box, and its width.
typedef _Spot = ({Offset top, double size});

class _ScreenLanternState extends State<ScreenLantern> {
  _Spot? _spot;
  var _down = false;

  @override
  void initState() {
    super.initState();
    ScreenLantern.lost.addListener(_later);
    ScreenLantern.owned.addListener(_later);
    _later();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.sizeOf(context);
    MediaQuery.textScalerOf(context);
    _later();
  }

  void _later() {
    SchedulerBinding.instance
      ..addPostFrameCallback((_) => _changed())
      ..ensureVisualUpdate();
  }

  bool get _out =>
      ScreenLantern.lost.value > 0 && ScreenLantern.owned.value == 0;

  void _changed() {
    if (!mounted) return;
    if (!_out) {
      if (_down) setState(() => _down = false);
      return;
    }
    final spot = _measure();
    if (spot == null || (_down && spot == _spot)) return;
    setState(() {
      _spot = spot;
      _down = true;
    });
  }

  @override
  void dispose() {
    ScreenLantern.lost.removeListener(_later);
    ScreenLantern.owned.removeListener(_later);
    super.dispose();
  }

  _Spot? _measure() {
    final own = context.findRenderObject();
    if (own is! RenderBox || !own.hasSize) return null;
    final screen = _onScreen(own);
    Rect? plaque;
    final keepOff = <Rect>[];
    void walk(Element e) {
      final widget = e.widget;
      if (widget is _Hung) return;
      if (e is RenderObjectElement && _hidden(e.renderObject)) return;
      final box = e.renderObject;
      final shown = box is RenderBox && box.hasSize && !box.size.isEmpty;
      if (widget is LanternPlaque && shown) {
        plaque ??= _onScreen(box);
        return;
      }
      if (shown &&
          (isKitPiece(widget) || widget is RichText || _takesTap(widget))) {
        final rect = _shownOf(box);
        final page =
            rect.width >= screen.width - 0.5 && rect.height > screen.height / 2;
        if (!rect.isEmpty && !(page && _takesTap(widget))) keepOff.add(rect);
      }
      e.visitChildren(walk);
    }

    context.visitChildElements(walk);
    final along = plaque ?? screen;
    final edge = plaque?.bottom ?? screen.top;
    final at = _spotOn(along, edge, screen.bottom, keepOff);
    return (top: own.globalToLocal(at.$1), size: at.$2);
  }

  static bool _hidden(RenderObject r) =>
      (r is RenderOffstage && r.offstage) ||
      (r is RenderOpacity && r.opacity < 0.05) ||
      (r is RenderAnimatedOpacity && r.opacity.value < 0.05);

  /// Along [along]'s width, at [edge], the spot nearest its middle with room
  /// for the least lantern, else the one with the most room; and the width
  /// that room takes.
  static (Offset, double) _spotOn(
    Rect along,
    double edge,
    double floor,
    List<Rect> keepOff,
  ) {
    const widest = Sizes.hangLantern;
    final perWidth = PaperLantern.heightFor(1, 0);
    double room(double x) {
      final left = x - widest / 2 - Space.xs;
      final right = x + widest / 2 + Space.xs;
      var room = floor - edge;
      for (final r in keepOff) {
        if (r.bottom <= edge + 0.5 || r.right <= left || r.left >= right) {
          continue;
        }
        if (r.top - edge < room) room = r.top - edge;
      }
      return room;
    }

    double sizeIn(double room) =>
        ((room - Space.xs - ScreenLantern.cord) / perWidth).clamp(0.0, widest);

    final middle = along.center.dx;
    final reach = along.width / 2 - Space.gutter - widest / 2;
    (double, double)? best;
    for (var step = 0.0; step <= reach; step += Space.sm) {
      for (final x in step == 0 ? [middle] : [middle + step, middle - step]) {
        final size = sizeIn(room(x));
        if (size >= Sizes.hangLanternLeast) {
          return (Offset(x - size / 2, edge), size);
        }
        if (best == null || size > best.$2) best = (x, size);
      }
    }
    final (x, size) = best ?? (middle, sizeIn(room(middle)));
    return (Offset(x - size / 2, edge), size);
  }

  static Rect _onScreen(RenderBox box) => MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );

  /// The part of [box] a scroll or a clip round it lets show.
  static Rect _shownOf(RenderBox box) {
    var rect = _onScreen(box);
    for (var p = box.parent; p != null; p = p.parent) {
      if (p is RenderBox &&
          p.hasSize &&
          (p is RenderAbstractViewport ||
              p is RenderClipRect ||
              p is RenderClipRRect ||
              p is RenderClipPath)) {
        rect = rect.intersect(_onScreen(p));
        if (rect.width <= 0 || rect.height <= 0) return Rect.zero;
      }
    }
    return rect;
  }

  static final _tapsOrHolds = <Type, bool>{};

  static bool _takesTap(Widget widget) =>
      widget is RawGestureDetector &&
      widget.gestures.entries.any(
        (g) => _tapsOrHolds.putIfAbsent(g.key, () {
          final recognizer = g.value.constructor();
          final takes =
              recognizer is BaseTapGestureRecognizer ||
              recognizer is LongPressGestureRecognizer ||
              recognizer is DoubleTapGestureRecognizer;
          recognizer.dispose();
          return takes;
        }),
      );

  /// The screen scrolled: the header, and what lies under it, moved.
  bool _scrolled(ScrollNotification _) {
    if (_spot != null && _down) _later();
    return false;
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      NotificationListener<ScrollNotification>(
        onNotification: _scrolled,
        child: widget.child,
      ),
      if (_spot case final spot?)
        Positioned(
          left: spot.top.dx,
          top: spot.top.dy,
          child: _Hung(
            child: IgnorePointer(
              child: HangingLantern(
                lit: !_down,
                down: _down,
                cord: ScreenLantern.cord,
                size: spot.size,
                onUp: () => setState(() => _spot = null),
              ),
            ),
          ),
        ),
    ],
  );
}

/// The screen's own lantern, which its measure leaves out. Its spot is the
/// edge it hangs from, so its cord never runs up past it, even for the one
/// frame a resize leaves it where the header's foot was.
class _Hung extends LanternEdge {
  const _Hung({required Widget super.child});
}

/// Counts [State]s that are lost ([lostNow]) or show a lantern of their own
/// ([ownsLantern]) for every [ScreenLantern], while they are mounted.
mixin LostRegistration<T extends StatefulWidget> on State<T> {
  var _lost = false;
  var _owns = false;

  /// Whether this counts as lost with no lantern of its own.
  bool get lostNow;

  /// Whether this shows a lantern of its own (the screen hangs no other).
  bool get ownsLantern => false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final lost = lostNow;
    final owns = ownsLantern;
    if (lost != _lost) ScreenLantern.lost.value += lost ? 1 : -1;
    if (owns != _owns) ScreenLantern.owned.value += owns ? 1 : -1;
    _lost = lost;
    _owns = owns;
  }

  @override
  void dispose() {
    if (_lost) ScreenLantern.lost.value -= 1;
    if (_owns) ScreenLantern.owned.value -= 1;
    _lost = false;
    _owns = false;
    super.dispose();
  }
}
