import 'package:flutter/widgets.dart';

import '../feel/step_clock.dart';
import '../layout/space.dart';
import '../primitives/art_picture.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';

/// The light in a friend's window.
enum HouseLight {
  /// The friend is here.
  lit(glass: 1, ember: 1),

  /// Their phone has dropped: an ember behind the sign, dark glass round it.
  dimmed(glass: 0, ember: 1),

  /// Nobody is home.
  out(glass: 0, ember: 0);

  const HouseLight({required this.glass, required this.ember});

  /// How much of the lit glass shows, and of the ember under it with the sign.
  final double glass;
  final double ember;
}

/// One friend's house in the village: a crooked paper front with one window,
/// [light] in it and the friend's [sign] against the light.
///
/// Houses stand wall to wall when each is given [width] and they are laid that
/// far apart, on one line: [width] is the wall's, the foot is flat, and the
/// eaves reach past it ([eaves] on each side) over the neighbour. [heightFor]
/// says how tall one is; [shape] picks the front.
///
/// When [light] goes from out to lit while the house is up, the window warms,
/// flares and settles ([Motion.breath]), and so does a house built as its
/// friend sits down ([arrives]); any other first built lit is lit, and so is
/// every one with reduced motion. Every other change fades. All of it is paint:
/// pictures decoded once, laid over each other, and two flat steps of warm
/// light on the wall, inside the house's own [RepaintBoundary],
/// so one house changing draws no other again.
///
/// A friend who leaves is [HouseLight.out] and no [sign] in one change: the
/// sign goes with the light. Key each house by its friend, so one friend's
/// house never becomes another's.
///
/// It says nothing to a screen reader: the name beside it does.
class FriendHouse extends StatefulWidget {
  const FriendHouse({
    super.key,
    required this.width,
    required this.light,
    this.sign,
    this.shape = 0,
    this.arrives = false,
  }) : assert(shape >= 0 && shape < shapes);

  final double width;
  final HouseLight light;

  /// The friend's token; null for a window with no sign.
  final TokenId? sign;

  /// Which of the [shapes] fronts.
  final int shape;

  /// Its friend sits down as it is built: the light comes on from dark. Read
  /// once.
  final bool arrives;

  static const shapes = 3;

  /// The front of the friend in [seat] (from 0), wherever their house stands:
  /// at the table and on the hill. No two neighbours alike.
  static int shapeOf(int seat) => _street[seat % _street.length];
  static const _street = [0, 1, 2, 0, 1, 2, 1, 0, 2, 0];

  /// How tall the house of [shape] is over its foot.
  static double heightFor(double width, int shape) =>
      HousePiece.houses[shape].pixels.height * width / _wall;

  /// How far the eaves reach past the wall on each side.
  static double eaves(double width) => _eave * width / _wall;

  /// Every picture a street of houses can show, for `precacheArt`: a friend's
  /// sign and light are then there when they sit down, not fetched at that
  /// moment. Each is decoded once, for a house [widest] wide, whatever width
  /// it is drawn at: a street that grows decodes nothing.
  static List<(ArtImage, Size)> pictures(Skin skin) => [
    for (final piece in HousePiece.values)
      (skin.art.house(piece), _decoded(piece.pixels)),
    // A practice player's sign may come a frame late: tables without one,
    // nearly all, never unpack theirs.
    for (final token in TokenId.people)
      (skin.art.sign(token), _decoded(const Size.square(_sign))),
  ];

  /// The widest a house is drawn: a few friends are a street, not a poster.
  static const widest = 108.0;
  static Size _decoded(Size box) => box * (widest / _wall);

  /// The box of [piece] on a house [width] wide, and how high its foot is
  /// over the house's.
  static Size boxOf(HousePiece piece, double width) =>
      piece.pixels * (width / _wall);
  static double footOf(HousePiece piece, double width) =>
      HousePiece.houses.contains(piece) ? 0 : _sill * width / _wall;

  /// The master's measures, in its pixels (`tool/village_art.py`).
  static const _wall = 300.0;
  static const _eave = 40.0;
  static const _sill = 11.0;

  /// The square the sign stands in, and its foot over the house's.
  static const _sign = 116.0;
  static const _signFoot = 35.0;

  @override
  State<FriendHouse> createState() => _FriendHouseState();
}

class _FriendHouseState extends State<FriendHouse> {
  final _clock = StepClock(1);
  late Animation<double> _glass = AlwaysStoppedAnimation(widget.light.glass);
  late Animation<double> _ember = AlwaysStoppedAnimation(widget.light.ember);
  Animation<double> _flare = kAlwaysDismissedAnimation;

  /// The sign on show: a friend who left takes theirs with the light.
  late TokenId? _sign = widget.sign;

  late bool _arrives = widget.arrives;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_arrives) return;
    _arrives = false;
    _glass = _ember = kAlwaysDismissedAnimation;
    _change(from: HouseLight.out);
  }

  @override
  void didUpdateWidget(FriendHouse old) {
    super.didUpdateWidget(old);
    if (widget.sign != null) _sign = widget.sign;
    if (old.light != widget.light) _change(from: old.light);
    if (widget.sign == null && !_clock.running) _sign = null;
  }

  void _change({required HouseLight from}) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _clock.value = 1;
      _glass = AlwaysStoppedAnimation(widget.light.glass);
      _ember = AlwaysStoppedAnimation(widget.light.ember);
      _flare = kAlwaysDismissedAnimation;
      return;
    }
    final arrives = from == HouseLight.out && widget.light == HouseLight.lit;
    Animation<double> to(double from, double end, Curve arrival) =>
        _clock.view.drive(
          Tween(
            begin: from,
            end: end,
          ).chain(CurveTween(curve: arrives ? arrival : Motion.curve)),
        );
    _glass = to(_glass.value, widget.light.glass, _warms);
    _ember = to(_ember.value, widget.light.ember, _catches);
    // From where the wall's light is, so a change in the middle of an arrival
    // never cuts it off.
    final wall = _flare.value;
    _flare = arrives || wall > 0
        ? _clock.view.drive(
            arrives ? _flares(wall) : Tween(begin: wall, end: 0.0),
          )
        : kAlwaysDismissedAnimation;
    _clock
      ..value = 0
      ..moveTo(
        1,
        over: arrives ? Motion.breath : Motion.settle,
        onEnd: _settled,
      );
  }

  void _settled() {
    if (mounted && widget.sign == null && _sign != null) {
      setState(() => _sign = null);
    }
  }

  /// A lamp being lit: the ember and the sign first, then the whole glass,
  /// full before the wall is brightest.
  static const _catches = Interval(0, 0.1, curve: Motion.curve);
  static const _warms = Interval(0.08, 0.25, curve: Motion.curve);
  static Animatable<double> _flares(double from) => TweenSequence([
    TweenSequenceItem(
      tween: Tween(
        begin: from,
        end: 1.0,
      ).chain(CurveTween(curve: Motion.curve)),
      weight: 30,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 0.0,
      ).chain(CurveTween(curve: Curves.easeInOutSine)),
      weight: 70,
    ),
  ]);

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final house = HousePiece.houses[widget.shape];
    final scale = widget.width / FriendHouse._wall;
    final height = FriendHouse.heightFor(widget.width, widget.shape);
    final sign = _sign;
    // No two windows alike: the friend's own light, the same on every phone.
    final glass = HousePiece
        .lights[(sign?.index ?? widget.shape) % HousePiece.lights.length];

    Widget over(Size box, double foot, Widget child) => Positioned(
      left: (widget.width - box.width * scale) / 2,
      bottom: foot * scale,
      width: box.width * scale,
      height: box.height * scale,
      child: child,
    );

    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          width: widget.width,
          height: height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              over(
                house.pixels,
                0,
                ArtPicture(
                  skin.art.house(house),
                  decodeAt: FriendHouse._decoded(house.pixels),
                ),
              ),
              Positioned.fill(
                child: CustomPaint(
                  painter: _WarmWall(
                    _flare,
                    Color.lerp(skin.night.accent, skin.night.danger, 0.5)!,
                  ),
                ),
              ),
              for (final (light, shown) in [
                (HousePiece.ember, _ember),
                (glass, _glass),
              ])
                over(
                  light.pixels,
                  FriendHouse._sill,
                  ArtPicture(
                    skin.art.house(light),
                    decodeAt: FriendHouse._decoded(light.pixels),
                    opacity: shown,
                  ),
                ),
              if (sign != null)
                over(
                  const Size.square(FriendHouse._sign),
                  FriendHouse._signFoot,
                  ArtPicture(
                    key: ValueKey(sign),
                    skin.art.sign(sign),
                    decodeAt: FriendHouse._decoded(
                      const Size.square(FriendHouse._sign),
                    ),
                    opacity: _ember,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The light a window throws on its own wall as it is lit: two flat steps of
/// warm light, cut by hand, never a blur; the wall's paper shows through.
class _WarmWall extends CustomPainter {
  _WarmWall(this.flare, this.color) : super(repaint: flare);

  final Animation<double> flare;
  final Color color;

  /// Each step's corners round the whole [_frame], from the middle of the
  /// foot, in the master's pixels.
  static const _steps = [
    [
      Offset(-124, 0),
      Offset(-134, -92),
      Offset(-118, -168),
      Offset(-96, -191),
      Offset(97, -191),
      Offset(122, -160),
      Offset(131, -74),
      Offset(119, 0),
    ],
    [
      Offset(-103, 0),
      Offset(-112, -84),
      Offset(-97, -158),
      Offset(-92, -186),
      Offset(90, -189),
      Offset(99, -152),
      Offset(110, -70),
      Offset(102, 0),
    ],
  ];

  /// How strong each step's light is at its brightest.
  static const _strength = 0.34;

  /// The window's frame, which the light behind it does not reach.
  static const _frame = [
    Offset(-90, -184),
    Offset(89, -188),
    Offset(91, -13),
    Offset(-88, -14),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (flare.value == 0) return;
    final scale = size.width / FriendHouse._wall;
    final foot = Offset(size.width / 2, size.height);
    List<Offset> laid(List<Offset> corners) => [
      for (final corner in corners) foot + corner * scale,
    ];
    final paint = Paint()
      ..color = color.withValues(alpha: _strength * flare.value);
    for (final step in _steps) {
      canvas.drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addPolygon(laid(step), true)
          ..addPolygon(laid(_frame), true),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WarmWall old) => flare != old.flare || color != old.color;
}
