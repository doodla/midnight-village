import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// The three phone shapes the board is painted for. A phone takes the nearest
/// one, and the picture and its landmarks stretch to it together.
enum BoardShape {
  tall(
    Size(411, 915),
    sky: 152,
    roofline: 122,
    hills: 101,
    top: 237,
    bottom: 796,
    foot: 88,
    lamp: Rect.fromLTWH(251.5, 237.6, 44.9, 65.3),
  ),
  short(
    Size(360, 640),
    sky: 84,
    roofline: 62,
    hills: 48,
    top: 143,
    bottom: 556,
    foot: 62,
    lamp: Rect.fromLTWH(246.6, 138.3, 26.7, 38.9),
  ),
  low(
    Size(360, 560),
    sky: 74,
    roofline: 52,
    hills: 38,
    top: 125,
    bottom: 482,
    foot: 56,
    lamp: Rect.fromLTWH(246.6, 124.3, 26.7, 38.9),
  );

  const BoardShape(
    this.size, {
    required this.sky,
    required this.roofline,
    required this.hills,
    required this.top,
    required this.bottom,
    required this.foot,
    required this.lamp,
  });

  /// The screen it is painted for.
  final Size size;

  /// Landmarks in the painting, in its own points: where the wall begins, the
  /// edge the sky ends at in the middle and, over the hills, on the right, the
  /// cloth's upper and lower edge, and the height of the ground under it.
  final double sky;
  final double roofline;
  final double hills;
  final double top;
  final double bottom;
  final double foot;

  /// Where the lamp's picture hangs on its painted bracket.
  final Rect lamp;

  /// The height of the strip of roofs cut out of it.
  double get roofs => sky + 26;

  /// How it is written in a picture's file name.
  String get file => '${size.width.round()}x${size.height.round()}';

  /// The lamp's picture on a [screen], stretched with the painting it hangs in,
  /// whoever is on the board.
  static Rect lampOn(Size screen) {
    final BoardShape(:lamp, size: Size(:width, :height)) = nearest(screen);
    final (across, down) = (screen.width / width, screen.height / height);
    return Rect.fromLTRB(
      lamp.left * across,
      lamp.top * down,
      lamp.right * across,
      lamp.bottom * down,
    );
  }

  /// The lamp itself in its picture, without the clear rim: no card hangs on it.
  static Rect lampBodyOn(Size screen) {
    final lamp = lampOn(screen);
    return Rect.fromLTRB(
      lamp.left + lamp.width * 0.16,
      lamp.top,
      lamp.left + lamp.width * 0.83,
      lamp.top + lamp.height * 0.87,
    );
  }

  /// The ring the lamp hangs by and turns round, as a share of its picture.
  static const lampRing = FractionalOffset(0.49, 0.04);

  /// The room left of the lamp for a paper [height] high, no higher than
  /// [under] and clear of everything in [taken]: over a sign that reaches past
  /// the lamp from the right.
  static Rect besideLamp(
    Size screen, {
    required double height,
    double under = 0,
    Iterable<Rect> taken = const [],
  }) {
    const gap = 4.0;
    final lamp = lampOn(screen);
    var top = lamp.center.dy - height / 2;
    for (final other in taken) {
      final reaches = other.left < lamp.left && other.right > lamp.left;
      if (reaches && other.bottom > lamp.top) {
        top = math.min(top, other.top - gap - height);
      }
    }
    top = math.max(under, top);
    var left = 2 * gap;
    for (final other in taken) {
      if (other.bottom <= top || other.top >= top + height) continue;
      if (other.left < lamp.left) left = math.max(left, other.right + gap);
    }
    return Rect.fromLTRB(left, top, lamp.left - gap, top + height);
  }

  /// A phone with room for the board's larger parts.
  static bool tallOn(Size screen) => screen.height > 720;

  static BoardShape nearest(Size screen) => values.reduce(
    (a, b) =>
        (b.size.aspectRatio - screen.aspectRatio).abs() <
            (a.size.aspectRatio - screen.aspectRatio).abs()
        ? b
        : a,
  );
}
