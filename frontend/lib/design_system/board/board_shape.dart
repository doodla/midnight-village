import 'package:flutter/painting.dart';

import 'board_bands.dart';

/// The three phone shapes the board is painted for. A phone takes the nearest
/// one, and the picture and its landmarks lie on it together ([BoardBands]).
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

  /// The ring the lamp hangs by and turns round, as a share of its picture.
  static const lampRing = FractionalOffset(0.49, 0.04);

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
