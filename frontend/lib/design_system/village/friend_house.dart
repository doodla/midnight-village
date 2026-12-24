import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../primitives/art_picture.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';

/// The light in a friend's window.
enum HouseLight {
  /// The friend is here.
  lit(1),

  /// Their phone has dropped: an ember, the sign still in it.
  dimmed(0.3),

  /// Nobody is home.
  out(0);

  const HouseLight(this.strength);

  /// How much of the lit glass shows.
  final double strength;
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
/// flares and settles ([Motion.breath]); a house first built lit is lit, and so is
/// any with reduced motion. Every other change fades. All of it is paint: two
/// pictures decoded once, one laid over the other at a strength, and two flat
/// steps of warm paper on the wall, inside the house's own [RepaintBoundary],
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
  }) : assert(shape >= 0 && shape < shapes);

  final double width;
  final HouseLight light;

  /// The friend's token; null for a window with no sign.
  final TokenId? sign;

  /// Which of the [shapes] fronts.
  final int shape;

  static const shapes = 3;

  /// How tall the house of [shape] is over its foot.
  static double heightFor(double width, int shape) =>
      HousePiece.houses[shape].pixels.height * width / _wall;

  /// How far the eaves reach past the wall on each side.
  static double eaves(double width) => _eave * width / _wall;

  /// Every picture a street of houses [width] wide can show, each at its size,
  /// for `precacheArt`: a friend's sign and light are then there when they
  /// sit down, not fetched at that moment.
  static List<(ArtImage, Size)> pictures(Skin skin, double width) => [
    for (final piece in HousePiece.values)
      (skin.art.house(piece), piece.pixels * (width / _wall)),
    for (final token in TokenId.values)
      (skin.art.sign(token), const Size.square(_sign) * (width / _wall)),
  ];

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

class _FriendHouseState extends State<FriendHouse>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, value: 1);
  late Animation<double> _light = AlwaysStoppedAnimation(widget.light.strength);
  Animation<double> _flare = kAlwaysDismissedAnimation;

  /// The sign on show: a friend who left takes theirs with the light.
  late TokenId? _sign = widget.sign;

  @override
  void didUpdateWidget(FriendHouse old) {
    super.didUpdateWidget(old);
    if (widget.sign != null) _sign = widget.sign;
    if (old.light != widget.light) _change(from: old.light);
    if (widget.sign == null && !_clock.isAnimating) _sign = null;
  }

  void _change({required HouseLight from}) {
    final strength = Tween(begin: _light.value, end: widget.light.strength);
    if (MediaQuery.disableAnimationsOf(context)) {
      _clock.value = 1;
      _light = AlwaysStoppedAnimation(widget.light.strength);
      _flare = kAlwaysDismissedAnimation;
      return;
    }
    final arrives = from == HouseLight.out && widget.light == HouseLight.lit;
    _light = _clock.drive(
      strength.chain(CurveTween(curve: arrives ? _warms : Motion.curve)),
    );
    // From where the wall's light is, so a change in the middle of an arrival
    // never cuts it off.
    final wall = _flare.value;
    _flare = arrives || wall > 0
        ? _clock.drive(arrives ? _flares(wall) : Tween(begin: wall, end: 0.0))
        : kAlwaysDismissedAnimation;
    _clock
      ..duration = arrives ? Motion.breath : Motion.settle
      ..forward(from: 0).whenComplete(_settled);
  }

  void _settled() {
    if (mounted && widget.sign == null && _sign != null) {
      setState(() => _sign = null);
    }
  }

  /// The glass is full before the wall is brightest.
  static const _warms = Interval(0, 0.25, curve: Motion.curve);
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
              over(house.pixels, 0, ArtPicture(skin.art.house(house))),
              Positioned.fill(
                child: CustomPaint(
                  painter: _WarmWall(_flare, skin.mood.lantern),
                ),
              ),
              over(
                glass.pixels,
                FriendHouse._sill,
                ArtPicture(skin.art.house(glass), opacity: _light),
              ),
              if (sign != null)
                over(
                  const Size.square(FriendHouse._sign),
                  FriendHouse._signFoot,
                  ArtPicture(
                    key: ValueKey(sign),
                    skin.art.sign(sign),
                    opacity: _light.drive(_signShows),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The sign is whole in an ember too, and gone with the last of the light.
  static final _signShows = Animatable<double>.fromCallback(
    (light) => (light / HouseLight.dimmed.strength).clamp(0.0, 1.0),
  );
}

/// The light a window throws on its own wall as it is lit: two flat steps of
/// warm paper, cut by hand, never a blur.
class _WarmWall extends CustomPainter {
  _WarmWall(this.flare, this.color) : super(repaint: flare);

  final Animation<double> flare;
  final Color color;

  /// Each step's corners, round the whole [_frame], from the middle of the foot, in the master's pixels,
  /// and its strength.
  static const _steps = [
    (
      [
        Offset(-134, 0),
        Offset(-140, -92),
        Offset(-122, -172),
        Offset(-98, -191),
        Offset(98, -191),
        Offset(126, -164),
        Offset(138, -78),
        Offset(130, 0),
      ],
      0.17,
    ),
    (
      [
        Offset(-108, 0),
        Offset(-116, -84),
        Offset(-96, -158),
        Offset(-92, -186),
        Offset(90, -189),
        Offset(100, -152),
        Offset(114, -72),
        Offset(106, 0),
      ],
      0.22,
    ),
  ];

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
    for (final (corners, strength) in _steps) {
      canvas.drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addPolygon(laid(corners), true)
          ..addPolygon(laid(_frame), true),
        Paint()..color = color.withValues(alpha: strength * flare.value),
      );
    }
  }

  @override
  bool shouldRepaint(_WarmWall old) => flare != old.flare || color != old.color;
}
