import 'dart:ui';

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
  ),
  short(
    Size(360, 640),
    sky: 84,
    roofline: 62,
    hills: 48,
    top: 143,
    bottom: 556,
    foot: 62,
  ),
  low(
    Size(360, 560),
    sky: 74,
    roofline: 52,
    hills: 38,
    top: 125,
    bottom: 482,
    foot: 56,
  );

  const BoardShape(
    this.size, {
    required this.sky,
    required this.roofline,
    required this.hills,
    required this.top,
    required this.bottom,
    required this.foot,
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

  /// The height of the strip of roofs cut out of it.
  double get roofs => sky + 26;

  /// How it is written in a picture's file name.
  String get file => '${size.width.round()}x${size.height.round()}';

  static BoardShape nearest(Size screen) => values.reduce(
    (a, b) =>
        (b.size.aspectRatio - screen.aspectRatio).abs() <
            (a.size.aspectRatio - screen.aspectRatio).abs()
        ? b
        : a,
  );
}
