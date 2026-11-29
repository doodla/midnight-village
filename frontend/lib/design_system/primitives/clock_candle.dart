import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';

/// The parts of the candle, the keys tests find them by.
enum ClockCandlePart { slot, wax, flame }

/// The clock banner's gauge of time left: a plain stick of the candle
/// picture's wax (`CandleArt`) and its flame, standing on the banner's paper.
/// With [share] 1 it is whole; as the stage runs out the wax burns down and
/// the flame shrinks, to a short stub with a small flame at 0 (it never goes
/// out: the server says when the stage ends). A new level glides in over
/// [Motion.settle] (at once with reduce motion), then the candle is still:
/// the flame does not flicker, so a screen at rest draws nothing.
///
/// It is art: its height is the skin's (`PaperParts.clockCandle`), the same
/// at every text size.
class ClockCandle extends StatelessWidget {
  const ClockCandle({super.key, required this.share});

  /// How much of the stage is left, 0 to 1.
  final double share;

  /// The flame at the end of the stage, as a share of the whole flame: the
  /// least that still reads as a flame.
  static const lowFlame = 0.6;

  /// The wax at the end of the stage, as a share of the whole stick: a stub
  /// about as tall as it is wide.
  static const lowWax = 0.35;

  /// The wax's height, of the whole stick's, for [share].
  static double waxScale(double share) =>
      lowWax + (1 - lowWax) * share.clamp(0.0, 1.0);

  /// The flame's size for [share].
  static double flameScale(double share) =>
      lowFlame + (1 - lowFlame) * share.clamp(0.0, 1.0);

  /// The candle's size: the skin's height, the wax's width.
  static Size sizeOf(Skin skin) {
    final height = skin.parts.clockCandle;
    return Size(skin.art.candleCut.widthFor(height), height);
  }

  /// Decodes the candle's cuts at the size the banner draws them, so the
  /// first timed screen finds them. Not awaited.
  static void precache(BuildContext context) {
    final skin = context.skin;
    final cut = skin.art.candleCut;
    final scale = skin.parts.clockCandle / cut.view.height;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    for (final c in [cut.wax, cut.flame]) {
      precacheImage(
        skin.art.candleSprite(c).decodedFor(c.size * scale, ratio),
        context,
        onError: (_, _) {},
      );
    }
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: share.clamp(0.0, 1.0)),
    duration: Motion.within(context, Motion.settle),
    curve: Motion.curve,
    builder: (context, share, _) => _Candle(share: share),
  );
}

/// The candle at [share], its flame standing on the wick.
class _Candle extends StatelessWidget {
  const _Candle({required this.share});

  final double share;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final cut = skin.art.candleCut;
    final size = ClockCandle.sizeOf(skin);
    final scale = size.height / cut.view.height;
    final drop =
        (1 - ClockCandle.waxScale(share)) * (cut.stickBottom - cut.stickTop);
    Offset at(Offset canvas) => (canvas - cut.view.topLeft) * scale;
    final wax = at(cut.wax.at + Offset(0, drop));
    final base = at(cut.wick + Offset(0, drop));
    final flameSize = cut.flame.size * scale;
    return ExcludeSemantics(
      child: SizedBox.fromSize(
        size: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: ClipRect(
                clipper: _AboveRow(at(Offset(0, cut.stickBottom)).dy),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: wax.dx,
                      top: wax.dy,
                      child: _cut(
                        context,
                        cut.wax,
                        scale,
                        key: const ValueKey(ClockCandlePart.wax),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: base.dx - flameSize.width / 2,
              top: base.dy - flameSize.height,
              child: _Flame(share: share),
            ),
          ],
        ),
      ),
    );
  }
}

/// The flame, shrunk about its foot for [share].
class _Flame extends StatelessWidget {
  const _Flame({required this.share});

  final double share;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final cut = skin.art.candleCut;
    final scale = skin.parts.clockCandle / cut.view.height;
    return Transform.scale(
      key: const ValueKey(ClockCandlePart.flame),
      scale: ClockCandle.flameScale(share),
      alignment: Alignment.bottomCenter,
      child: _cut(context, cut.flame, scale),
    );
  }
}

/// One cut of the candle at [scale].
Widget _cut(BuildContext context, CandleCut c, double scale, {Key? key}) =>
    Image(
      key: key,
      image: context.skin.art
          .candleSprite(c)
          .decodedFor(c.size * scale, MediaQuery.devicePixelRatioOf(context)),
      width: c.size.width * scale,
      height: c.size.height * scale,
      fit: BoxFit.fill,
      gaplessPlayback: true,
      excludeFromSemantics: true,
    );

/// The picture above [bottom] only: the stick burns down into its foot,
/// never below it.
class _AboveRow extends CustomClipper<Rect> {
  const _AboveRow(this.bottom);

  final double bottom;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-size.width, -size.height, size.width * 2, bottom);

  @override
  bool shouldReclip(_AboveRow old) => old.bottom != bottom;
}
