import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import 'board_hour.dart';
import 'board_pictures.dart';
import 'board_places.dart';

/// The painted board in the light of one hour, or on its way to the next:
/// [coming] drawn over [now] as strongly as [change] says (0 to 1), with
/// [between] (the moon) behind the roofs, and the lamp on its ring as [swing]
/// says. Everything there is to the light is here, so another way of changing
/// it is another one of these.
///
/// Each picture fades by its own paint, not as a layer: no off-screen surface.
class BoardLight extends StatelessWidget {
  const BoardLight({
    super.key,
    required this.places,
    required this.now,
    required this.coming,
    required this.change,
    required this.swing,
    required this.between,
  });

  final BoardPlaces places;
  final LightPictures now;
  final LightPictures? coming;
  final Animation<double> change;

  /// The lamp's one swing (0 to 1); at 1 it hangs still.
  final Animation<double> swing;
  final Widget between;

  @override
  Widget build(BuildContext context) {
    final roofs =
        places.shape.roofs * places.size.height / places.shape.size.height;
    final lamp = BoardShape.lampOn(places.size);
    Widget painted(ui.Image? image, [Animation<double>? opacity]) => RawImage(
      image: image,
      fit: BoxFit.fill,
      opacity: opacity,
      filterQuality: FilterQuality.medium,
    );
    Widget picture(
      ui.Image? image,
      double height,
      Animation<double>? opacity,
    ) => Positioned(
      left: 0,
      top: 0,
      width: places.size.width,
      height: height,
      child: RepaintBoundary(child: painted(image, opacity)),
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
        Positioned.fromRect(
          rect: lamp,
          child: Flow(
            delegate: LanternSwing(swing, lamp.size),
            clipBehavior: Clip.none,
            children: [
              Stack(
                fit: StackFit.expand,
                children: [
                  painted(now.lamp),
                  if (coming case final coming?) painted(coming.lamp, change),
                ],
              ),
            ],
          ),
        ),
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

/// The lamp on its ring: one swing that dies away.
class LanternSwing extends FlowDelegate {
  LanternSwing(this.way, this.size) : super(repaint: way);

  final Animation<double> way;
  final Size size;

  static const takes = Motion.swing;
  static const _most = 2.4 * math.pi / 180;

  @override
  void paintChildren(FlowPaintingContext context) {
    final ring = BoardShape.lampRing.alongSize(size);
    final at = way.value * takes.inMilliseconds;
    final angle = way.isCompleted
        ? 0.0
        : math.sin(at / 260) * _most * math.exp(-at / 650);
    context.paintChild(
      0,
      transform: Matrix4.translationValues(ring.dx, ring.dy, 0)
        ..rotateZ(angle)
        ..translateByDouble(-ring.dx, -ring.dy, 0, 1),
    );
  }

  @override
  bool shouldRepaint(LanternSwing old) => old.way != way || old.size != size;
}
