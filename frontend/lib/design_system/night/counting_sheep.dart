import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../feel/press.dart';
import '../layout/space.dart';
import '../primitives/deckle_parts.dart';
import '../primitives/paper_grain.dart';
import '../primitives/paper_light.dart';
import '../skin/elevation.dart';
import '../skin/skin.dart';
import 'board_layout.dart';

/// A small sheep cut from paper, for whoever lies awake: wool in the
/// ground's paper, head and legs in its warm edge, a dark ear, no outline and
/// no face.
///
/// It knows nothing of where it stands: it is handed the two [ends] of its
/// ground, in the box it is given, and its [height], and stands on the first,
/// looking at the second. Any edge will do, a level one or not.
///
/// A tap: it gathers itself, jumps to the other end and gives a little in the
/// legs; it turns round only as the next tap sends it back. A tap in the air
/// does nothing and is not kept. It never moves by itself, makes no sound and
/// tells nobody. Reduce motion: it stands at the other end.
class CountingSheep extends StatefulWidget {
  const CountingSheep({
    super.key,
    required this.ends,
    required this.height,
    this.reach,
  });

  /// Where its feet stand first, and where they land.
  final (Offset, Offset) ends;

  /// Feet to tuft.
  final double height;

  /// Told which touches are the sheep's before anything drawn over it.
  final SheepReach? reach;

  /// How wide it is for a [height].
  static double widthFor(double height) => height * _Cut.width / _Cut.height;

  /// What is the sheep's alone just after a jump, with its feet at [feet]: a
  /// finger's room, round its middle.
  static Rect nearAt(Offset feet, double height) => Rect.fromCenter(
    center: feet - Offset(0, height / 2),
    width: BoardLayout.minTap,
    height: BoardLayout.minTap,
  );

  /// What takes a tap with its feet at [feet]: up to the top of its box, and
  /// down onto the paper by what a name close over it takes from a finger's
  /// room ([SheepReach.onPaper]).
  static Rect touchAt(Offset feet, double height) {
    final near = nearAt(feet, height);
    return Rect.fromLTRB(
      near.left,
      math.min(near.top, 0),
      near.right,
      math.max(near.bottom, feet.dy + BoardLayout.minTap / 3),
    );
  }

  @override
  State<CountingSheep> createState() => _CountingSheepState();
}

/// The touches that are the sheep's before the cards'. At rest only those on
/// the paper under it ([onPaper]): a tap in doubt is a card's. From a jump until [Motion.sheepNear] after it, the room
/// round where it lands is ([near]), so a second tap on it picks nobody; and
/// while it is in the air the place it left ([left]) takes a tap and does
/// nothing. Both in the sheep's own box.
class SheepReach {
  Rect? near;
  Rect? left;

  /// The sheep is being asked before the cards.
  bool asked = false;

  /// The touch is on the paper it stands on, over the card there: a tap is the
  /// sheep's, and a hold still the paper's.
  bool onPaper = false;

  /// Told when a touch of the sheep's turned out to be no tap.
  VoidCallback? lost;

  /// A finger rests on the board: the sheep takes no tap.
  final held = ValueNotifier(false);
}

class _CountingSheepState extends State<CountingSheep>
    with SingleTickerProviderStateMixin {
  late final _jump = AnimationController(
    vsync: this,
    duration: Motion.sheepJump,
    value: 1,
  )..addListener(_landed);

  /// It stands at the second end, or is on its way there.
  var _over = false;

  /// Its last jump was the one back.
  var _back = false;

  /// How low it already was as the jump began, under the finger.
  var _low = 0.0;
  Timer? _near;

  bool get _inAir => _jump.value < Motion.sheepLands.begin;

  void _landed() {
    if (!_inAir) widget.reach?.left = null;
  }

  void _tap(Animation<double> press) {
    if (_inAir) return;
    final still = MediaQuery.disableAnimationsOf(context);
    final (first, second) = widget.ends;
    final (from, to) = _over ? (second, first) : (first, second);
    widget.reach
      ?..near = CountingSheep.nearAt(to, widget.height)
      ..left = still ? null : CountingSheep.nearAt(from, widget.height);
    _near?.cancel();
    _near = Timer(
      Motion.sheepNear + Motion.within(context, Motion.sheepJump),
      () => widget.reach?.near = null,
    );
    _low = _SheepPainter.lowAt(_jump.value, _low, press.value);
    setState(() {
      _back = _over;
      _over = !_over;
    });
    still ? _jump.value = 1 : _jump.forward(from: 0);
  }

  @override
  void dispose() {
    _near?.cancel();
    _jump.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ground = context.ground;
    final (first, second) = widget.ends;
    final (from, to) = _over ? (first, second) : (second, first);
    final right = second.dx >= first.dx;
    // Its own layer: a jump draws the sheep again, never the board over it.
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          Positioned.fromRect(
            rect: CountingSheep.touchAt(to, widget.height),
            child: Pressable(
              builder: (context, press, _) => ValueListenableBuilder(
                valueListenable:
                    widget.reach?.held ?? const AlwaysStoppedAnimation(false),
                builder: (context, held, child) => Semantics(
                  button: true,
                  label: SpokenCopy.sheep,
                  onTap: held ? null : () => _tap(press),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: held ? null : () => _tap(press),
                    onTapCancel: held ? null : () => widget.reach?.lost?.call(),
                    child: child,
                  ),
                ),
                child: CustomPaint(
                  painter: _SheepPainter(
                    jump: _jump,
                    press: MediaQuery.disableAnimationsOf(context)
                        ? kAlwaysDismissedAnimation
                        : press,
                    low: _low,
                    stands:
                        to - CountingSheep.touchAt(to, widget.height).topLeft,
                    from: from - to,
                    looksRight: right != _back,
                    height: widget.height,
                    wool: ground.paper,
                    edge: ground.paperEdge,
                    ear: context.skin.parts.gonePaper,
                    shadow: ground.shadow,
                    lean: PaperLight.of(context),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The sheep's pieces, looking right, its feet's middle at the origin.
abstract final class _Cut {
  static const width = 42.0;
  static const height = 32.4;

  /// How long its legs are, up to the wool.
  static const leg = 10.0;

  static const _lobes = 11;
  static const _body = Rect.fromLTRB(-18, -30.5, 12, -10.5);

  static final Path wool = _wool();
  static final Path tuft = _piece(const [
    Offset(8.6, -26.4),
    Offset(8.8, -30),
    Offset(12, -32.4),
    Offset(16, -31.6),
    Offset(18.4, -28.4),
    Offset(17, -25.4),
    Offset(12.6, -24.6),
  ]);
  static final Path head = _piece(const [
    Offset(8.6, -25.6),
    Offset(13, -27.6),
    Offset(18, -26),
    Offset(21.6, -20),
    Offset(22.4, -15.4),
    Offset(20, -13),
    Offset(15.6, -13.6),
    Offset(10.6, -18.4),
  ]);
  static final Path ear = _piece(const [
    Offset(11.6, -25),
    Offset(6, -24.4),
    Offset(3.4, -20.6),
    Offset(5.4, -18.6),
    Offset(9.6, -20),
  ]);
  static final Path legs = [-11.5, -7.5, 3.0, 7.0].fold(
    Path(),
    (legs, x) => legs
      ..addPath(
        _piece([
          Offset(x - 1.6, -10),
          Offset(x + 1.6, -10),
          Offset(x + 1.3, 0),
          Offset(x - 1.4, 0),
        ]),
        Offset.zero,
      ),
  );

  static Path _piece(List<Offset> corners) => Path()..addPolygon(corners, true);

  /// Scallops cut round an oval, no two quite alike.
  static Path _wool() {
    Offset at(int i) {
      final turn = (i + 0.18 * math.sin(i * 2.4)) / _lobes * 2 * math.pi;
      return _body.center +
          Offset(
            math.cos(turn) * _body.width / 2,
            math.sin(turn) * _body.height / 2,
          );
    }

    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i <= _lobes; i++) {
      final from = at(i - 1);
      final to = at(i % _lobes);
      path.arcToPoint(to, radius: Radius.circular((to - from).distance * 0.62));
    }
    return path..close();
  }
}

/// The sheep in its touch's box, round where it lands.
class _SheepPainter extends CustomPainter {
  _SheepPainter({
    required this.jump,
    required this.press,
    required this.low,
    required this.stands,
    required this.from,
    required this.looksRight,
    required this.height,
    required this.wool,
    required this.edge,
    required this.ear,
    required this.shadow,
    required this.lean,
  }) : super(repaint: Listenable.merge([jump, press]));

  /// The jump, 1 at rest.
  final Animation<double> jump;

  /// The finger on it: it goes down in the legs.
  final Animation<double> press;

  /// How low it was as the jump began.
  final double low;

  /// Where its feet land.
  final Offset stands;

  /// Where it jumps from, seen from where it lands.
  final Offset from;
  final bool looksRight;
  final double height;
  final Color wool;
  final Color edge;
  final Color ear;
  final Color shadow;
  final double lean;

  /// How thick its paper is and how far its shadow falls, in the cut's own
  /// measure.
  static const _thick = Offset(0, 1.1);
  static const _drop = 2.2;

  /// How high it jumps, of its height; how far it tips up and then down on
  /// the way; how short its legs go; how much of that the landing takes.
  static const _rise = 0.42;
  static const _tip = 0.13;
  static const _short = 0.55;
  static const _give = 0.75;

  /// How low it is in its legs, 0 to 1, at [jump]: down as it gathers, up as
  /// it leaves, a give as it lands, and as low as the [press] at rest.
  static double lowAt(double jump, double low, double press) {
    if (jump >= 1) return press;
    if (jump < Motion.sheepOver.begin) {
      return low + (1 - low) * Motion.sheepGathers.transform(jump);
    }
    if (jump < Motion.sheepLands.begin) {
      return math.max(0, 1 - 4 * Motion.sheepOver.transform(jump));
    }
    final lands = Motion.sheepLands.transform(jump);
    return math.max(_give * math.sin(math.pi * lands), press * lands);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scale = height / _Cut.height;
    final over = Motion.sheepOver.transform(jump.value);
    final low = lowAt(jump.value, this.low, press.value);
    final feet =
        stands +
        from * (1 - over) -
        Offset(0, 4 * _rise * height * over * (1 - over));
    canvas
      ..save()
      ..translate(feet.dx, feet.dy)
      ..scale(looksRight ? scale : -scale, scale)
      ..rotate(-_tip * math.sin(2 * math.pi * over));
    final legs = 1 - _short * low;
    // The light stays where it is when the sheep turns round.
    final side = looksRight ? lean : -lean;
    final down = Offset(0, _Cut.leg * (1 - legs));
    final legsNow = _Cut.legs.transform(
      Matrix4.diagonal3Values(1, legs, 1).storage,
    );
    for (final cast in PaperShadow.of(Offset(side * _drop, _drop), shadow)) {
      final paint = Paint()..color = cast.color;
      canvas
        ..drawPath(_Cut.wool.shift(cast.offset + down), paint)
        ..drawPath(_Cut.head.shift(cast.offset + down), paint)
        ..drawPath(legsNow.shift(cast.offset), paint);
    }
    canvas
      ..drawPath(legsNow, Paint()..color = edge)
      ..translate(down.dx, down.dy);
    _lay(canvas, _Cut.wool);
    canvas
      ..drawPath(_Cut.head.shift(_thick), Paint()..color = shadow)
      ..drawPath(_Cut.head, Paint()..color = edge)
      ..drawPath(_Cut.ear.shift(_thick), Paint()..color = shadow)
      ..drawPath(_Cut.ear, Paint()..color = ear);
    _lay(canvas, _Cut.tuft);
    canvas.restore();
  }

  /// A piece of wool: its paper's edge, then its face with the grain.
  void _lay(Canvas canvas, Path piece) {
    canvas
      ..drawPath(piece.shift(_thick), Paint()..color = edge)
      ..drawPath(piece, Paint()..color = wool);
    PaperGrain.paintParts(canvas, piece.getBounds(), DeckleParts.whole(piece));
  }

  @override
  bool shouldRepaint(_SheepPainter old) =>
      old.jump != jump ||
      old.press != press ||
      old.low != low ||
      old.stands != stands ||
      old.from != from ||
      old.looksRight != looksRight ||
      old.height != height ||
      old.wool != wool ||
      old.edge != edge ||
      old.ear != ear ||
      old.shadow != shadow ||
      old.lean != lean;
}
