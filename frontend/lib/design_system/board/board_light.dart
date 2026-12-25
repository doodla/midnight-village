import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import 'board_hour.dart';
import 'board_pictures.dart';
import 'board_places.dart';

/// The painted board in the light of one hour, or on its way to the next:
/// [coming] drawn over [now] as strongly as [change] says (0 to 1), with
/// [between] (the moon) behind the roofs. Everything there is to the light is
/// here, so another way of changing it is another one of these.
///
/// Each picture fades by its own paint, not as a layer: no off-screen surface.
class BoardLight extends StatelessWidget {
  const BoardLight({
    super.key,
    required this.places,
    required this.now,
    required this.coming,
    required this.change,
    required this.between,
  });

  final BoardPlaces places;
  final LightPictures now;
  final LightPictures? coming;
  final Animation<double> change;
  final Widget between;

  @override
  Widget build(BuildContext context) {
    final roofs =
        places.shape.roofs * places.size.height / places.shape.size.height;
    Widget picture(
      ui.Image? image,
      double height,
      Animation<double>? opacity,
    ) => Positioned(
      left: 0,
      top: 0,
      width: places.size.width,
      height: height,
      child: RepaintBoundary(
        child: RawImage(
          image: image,
          fit: BoxFit.fill,
          opacity: opacity,
          filterQuality: FilterQuality.medium,
        ),
      ),
    );
    return Stack(
      children: [
        picture(now.plate, places.size.height, null),
        if (coming case final coming?)
          picture(coming.plate, places.size.height, change),
        between,
        // Without its plate there is no village for the roofs to stand on.
        if (now.plate != null) picture(now.roofs, roofs, null),
        if (coming case final coming?) picture(coming.roofs, roofs, change),
      ],
    );
  }
}

/// The moon on its path, from one hour's place to the next's. Only the part of
/// its picture that is over the horizon is drawn, so nothing is cut off as it
/// moves.
class MoonWay extends CustomPainter {
  MoonWay(this.way, this.picture, this.places, this.from, this.to)
    : super(repaint: way);

  final Animation<double> way;
  final ui.Image? picture;
  final BoardPlaces places;
  final BoardHour from;
  final BoardHour to;

  @override
  void paint(Canvas canvas, Size size) {
    final image = picture;
    if (image == null || places.moon.isEmpty) return;
    final at = Rect.fromCenter(
      center: BoardHour.moonAt(
        places,
        ui.lerpDouble(
          from.moon,
          to.moon,
          Curves.easeInOutSine.transform(way.value),
        )!,
      ),
      width: places.moon.width,
      height: places.moon.height,
    );
    final up = ((places.sky - 2 - at.top) / at.height).clamp(0.0, 1.0);
    if (up == 0) return;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height * up),
      Rect.fromLTWH(at.left, at.top, at.width, at.height * up),
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(MoonWay old) =>
      old.places != places ||
      old.from != from ||
      old.to != to ||
      old.picture != picture;
}

/// One strength times another.
class BothStrengths extends CompoundAnimation<double> {
  BothStrengths(Animation<double> light, Animation<double> burn)
    : super(first: light, next: burn);

  @override
  double get value => first.value * next.value;
}

/// The lantern's picture; where it does not burn the same one, dark. By its
/// own paint, so no off-screen surface.
class LanternPaint extends CustomPainter {
  LanternPaint(this.burn, this.picture) : super(repaint: burn);

  final Animation<double> burn;
  final ui.Image? picture;

  static const _dark = Color(0xFF4A4E6B);

  @override
  void paint(Canvas canvas, Size size) {
    final image = picture;
    if (image == null) return;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    if (burn.value < 1) {
      paint.colorFilter = ColorFilter.mode(
        Color.lerp(_dark, const Color(0xFFFFFFFF), burn.value)!,
        BlendMode.modulate,
      );
    }
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      paint,
    );
  }

  @override
  bool shouldRepaint(LanternPaint old) => old.picture != picture;
}

/// The lantern on its hook: one swing that dies away.
class LanternSwing extends FlowDelegate {
  LanternSwing(this.way, this.size) : super(repaint: way);

  final Animation<double> way;
  final Size size;

  static const takes = Motion.swing;
  static const _most = 2.4 * math.pi / 180;

  @override
  void paintChildren(FlowPaintingContext context) {
    final at = way.value * takes.inMilliseconds;
    final angle = way.isCompleted
        ? 0.0
        : math.sin(at / 260) * _most * math.exp(-at / 650);
    context.paintChild(
      0,
      transform: Matrix4.translationValues(size.width / 2, 0, 0)
        ..rotateZ(angle)
        ..translateByDouble(-size.width / 2, 0, 0, 1),
    );
  }

  @override
  bool shouldRepaint(LanternSwing old) => old.way != way;
}
