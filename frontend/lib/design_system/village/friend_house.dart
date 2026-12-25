import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../primitives/art_picture.dart';
import '../skin/art_set.dart';
import '../skin/card_back.dart';
import '../skin/skin.dart';

/// How a friend's window burns: at the table, their phone away, nobody in.
enum HouseLight { lit, dimmed, out }

/// One friend's house, front on: a gable, one window, the friend's [sign] dark
/// in its light. Its foot is flat, so houses stand wall to wall on one line;
/// its height follows from its [width] and its [shape] ([heightFor]).
///
/// A light that comes on while the house is on screen plays its arrival, once;
/// a house first built lit is simply lit, as every house is with reduced
/// motion. Each house repaints alone.
class FriendHouse extends StatefulWidget {
  const FriendHouse({
    super.key,
    required this.width,
    required this.light,
    this.sign,
    this.shape = 0,
  });

  final double width;
  final HouseLight light;
  final TokenId? sign;

  /// Which of the street's [shapes] fronts.
  final int shape;

  static const shapes = 3;

  /// Height over width of each front, so a row's roofs are not one line.
  static const _tall = [0.98, 1.08, 0.92];

  static double heightFor(double width, int shape) =>
      width * _tall[shape % shapes];

  @override
  State<FriendHouse> createState() => _FriendHouseState();
}

class _FriendHouseState extends State<FriendHouse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _arrival = AnimationController(
    vsync: this,
    duration: Motion.scene,
    value: 1,
  );

  @override
  void didUpdateWidget(FriendHouse old) {
    super.didUpdateWidget(old);
    if (old.light == HouseLight.out &&
        widget.light == HouseLight.lit &&
        !MediaQuery.disableAnimationsOf(context)) {
      _arrival.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _arrival.dispose();
    super.dispose();
  }

  /// The card back's own window and where it lies in the picture (pixels): the
  /// house is the wall round it, under a gable of its own.
  static const _picture = Size(600, 800);
  static const _windowTop = 98.0;
  static const _windowWide = 165.0;
  static const _windowShare = 0.56;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final (width, light) = (widget.width, widget.light);
    final height = FriendHouse.heightFor(width, widget.shape);
    final window = width * _windowShare;
    final scale = window / _windowWide;
    final sign = widget.sign;
    final signSide = window * 0.62;
    final front = ColorFiltered(
      colorFilter: _lightOf(light),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: (width - _picture.width * scale) / 2,
            top: -_windowTop * scale,
            width: _picture.width * scale,
            height: _picture.height * scale,
            child: ArtPicture(skin.art.cardBack(CardBack.window)),
          ),
          if (sign != null && light != HouseLight.out)
            Positioned(
              left: (width - signSide) / 2,
              top: window * 0.73,
              width: signSide,
              height: signSide,
              child: ClipOval(
                child: ColorFiltered(
                  colorFilter: _shadow,
                  child: ArtPicture(skin.art.token(sign), inset: 0.11),
                ),
              ),
            ),
        ],
      ),
    );
    return RepaintBoundary(
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          fit: StackFit.expand,
          children: [
            ClipPath(clipper: const _Front(), child: front),
            CustomPaint(
              painter: _RoofAndArrival(
                roof: light == HouseLight.out
                    ? skin.night.edge
                    : skin.night.panel,
                warm: skin.parts.poolColor,
                arrival: _arrival,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static ColorFilter _scaled(double r, double g, double b) =>
      ColorFilter.matrix(<double>[
        r, 0, 0, 0, 0, //
        0, g, 0, 0, 0,
        0, 0, b, 0, 0,
        0, 0, 0, 1, 0,
      ]);

  static final _lit = _scaled(0.88, 0.86, 0.8);
  static final _dimmed = _scaled(0.5, 0.48, 0.46);

  /// Nobody in: the window's yellow turned to the night's blue.
  static const _out = ColorFilter.matrix(<double>[
    0.12, 0.12, 0.04, 0, 0, //
    0.12, 0.14, 0.05, 0, 0,
    0.18, 0.2, 0.12, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  static ColorFilter _lightOf(HouseLight light) => switch (light) {
    HouseLight.lit => _lit,
    HouseLight.dimmed => _dimmed,
    HouseLight.out => _out,
  };

  /// The token's bone figure as a dark shape, its navy ground gone: how light
  /// a pixel is becomes how much of the shadow is there.
  static const _shadow = ColorFilter.matrix(<double>[
    0, 0, 0, 0, 16, //
    0, 0, 0, 0, 14,
    0, 0, 0, 0, 22,
    1.0, 1.0, 0.4, 0, -200,
  ]);
}

/// The front's outline: a gable whose eaves reach past the walls.
class _Front extends CustomClipper<Path> {
  const _Front();

  static const eaves = 0.33;

  @override
  Path getClip(Size size) {
    final (w, h) = (size.width, size.height);
    return Path()
      ..moveTo(w / 2, 0)
      ..lineTo(w, h * eaves)
      ..lineTo(w * 0.985, h * (eaves + 0.03))
      ..lineTo(w * 0.985, h)
      ..lineTo(w * 0.015, h)
      ..lineTo(w * 0.015, h * (eaves + 0.03))
      ..lineTo(0, h * eaves)
      ..close();
  }

  @override
  bool shouldReclip(_Front old) => false;
}

/// The roof's cut strip of paper, and the arrival: two flat steps of warm paper
/// over the front, gone again.
class _RoofAndArrival extends CustomPainter {
  _RoofAndArrival({
    required this.roof,
    required this.warm,
    required this.arrival,
  }) : super(repaint: arrival);

  final Color roof;
  final Color warm;
  final Animation<double> arrival;

  @override
  void paint(Canvas canvas, Size size) {
    final (w, h) = (size.width, size.height);
    final t = arrival.value;
    if (t < 1) {
      final glow = math.sin(math.pi * math.min(1, t + 0.25));
      canvas.save();
      canvas.clipPath(const _Front().getClip(size));
      for (final (reach, alpha) in const [(0.5, 0.35), (0.34, 0.45)]) {
        canvas.drawCircle(
          Offset(w / 2, h * 0.62),
          w * reach,
          Paint()..color = warm.withValues(alpha: alpha * glow),
        );
      }
      canvas.restore();
    }
    canvas.drawPath(
      Path()
        ..moveTo(w / 2, 0)
        ..lineTo(w, h * _Front.eaves)
        ..lineTo(w * 0.99, h * (_Front.eaves + 0.08))
        ..lineTo(w / 2, h * 0.09)
        ..lineTo(w * 0.01, h * (_Front.eaves + 0.08))
        ..lineTo(0, h * _Front.eaves)
        ..close(),
      Paint()..color = roof,
    );
  }

  @override
  bool shouldRepaint(_RoofAndArrival old) =>
      roof != old.roof || warm != old.warm || arrival != old.arrival;
}
