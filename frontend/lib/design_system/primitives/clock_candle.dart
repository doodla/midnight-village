import 'package:flutter/widgets.dart';

import '../feel/ambient.dart';
import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';

/// The parts of the candle, the keys tests find them by.
enum ClockCandlePart { slot, wax, holder, flame }

/// The clock banner's gauge of time left: the candle picture's own stick,
/// flame and iron holder (`CandleArt`), each with a hard shadow, standing on
/// the banner's paper. With [share] 1 it is whole; as the stage runs out the
/// wax burns down into the holder and the flame shrinks, to a stub with a
/// small flame at 0 (it never goes out: the server says when the stage
/// ends). A new level glides in over [Motion.settle], then the candle is
/// still; now and then the flame swells a little ([Ambient]); with reduce
/// motion it holds still at each level.
///
/// It is art: its height is the skin's (`PaperParts.clockCandle`), the same
/// at every text size.
class ClockCandle extends StatelessWidget {
  const ClockCandle({super.key, required this.share});

  /// How much of the stage is left, 0 to 1.
  final double share;

  /// The flame at the end of the stage, as a share of the whole flame.
  static const lowFlame = 0.4;

  /// The wax at the end of the stage, as a share of the whole stick.
  static const lowWax = 0.2;

  /// How much the flame swells when it flickers.
  static const flicker = 0.08;

  /// The wax's height, of the whole stick's, for [share].
  static double waxScale(double share) =>
      lowWax + (1 - lowWax) * share.clamp(0.0, 1.0);

  /// The flame's size for [share].
  static double flameScale(double share) =>
      lowFlame + (1 - lowFlame) * share.clamp(0.0, 1.0);

  /// Decodes the candle's cuts at the size the banner draws them, so the
  /// first timed screen finds them. Not awaited.
  static void precache(BuildContext context) {
    final skin = context.skin;
    final cut = skin.art.candleCut;
    final scale = skin.parts.clockCandle / cut.view.height;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    for (final c in [cut.wax, cut.flame, cut.holder]) {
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
    final art = skin.art;
    final cut = art.candleCut;
    final height = skin.parts.clockCandle;
    final scale = height / cut.view.height;
    final width = cut.widthFor(height);
    final shadow = skin.parts.clockCandleShadow;
    final ink = context.ground.shadow;
    final drop =
        (1 - ClockCandle.waxScale(share)) * (cut.stickBottom - cut.stickTop);
    final clipBottom = (cut.stickBottom - cut.view.top) * scale;

    Offset at(Offset canvas) => (canvas - cut.view.topLeft) * scale;

    Widget placed(
      CandleCut c, {
      double dy = 0,
      double dx = 0,
      Key? key,
      Color? tint,
    }) {
      final top = at(c.at + Offset(0, dy));
      return Positioned(
        left: top.dx + dx,
        top: top.dy + dx,
        child: _cut(context, c, scale, key: key, tint: tint),
      );
    }

    Widget stick({double dx = 0, Key? key, Color? tint}) => Positioned.fill(
      child: ClipRect(
        clipper: _AboveRow(clipBottom + dx),
        child: Stack(
          clipBehavior: Clip.none,
          children: [placed(cut.wax, dy: drop, dx: dx, key: key, tint: tint)],
        ),
      ),
    );

    final base = at(cut.wick + Offset(0, drop));
    final flameSize = cut.flame.size * scale;
    return ExcludeSemantics(
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            placed(cut.holder, dx: shadow, tint: ink),
            stick(dx: shadow, tint: ink),
            stick(key: const ValueKey(ClockCandlePart.wax)),
            placed(cut.holder, key: const ValueKey(ClockCandlePart.holder)),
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

/// The flame, shrunk about its foot for [share], swelling now and then.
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
      child: Ambient(
        id: (ClockCandle).toString(),
        still: 0,
        period: Motion.beat,
        builder: (context, loop, child) => ScaleTransition(
          scale: loop.drive(Tween(begin: 1, end: 1 + ClockCandle.flicker)),
          alignment: Alignment.bottomCenter,
          child: child,
        ),
        child: _cut(context, cut.flame, scale),
      ),
    );
  }
}

/// One cut of the candle at [scale], in its own colours or as a [tint]
/// silhouette (its shadow).
Widget _cut(
  BuildContext context,
  CandleCut c,
  double scale, {
  Key? key,
  Color? tint,
}) {
  final image = Image(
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
  if (tint == null) return image;
  return ColorFiltered(
    colorFilter: ColorFilter.mode(tint, BlendMode.srcIn),
    child: image,
  );
}

/// The picture above [bottom] only (a stick burnt down into its holder is
/// not drawn below the dish).
class _AboveRow extends CustomClipper<Rect> {
  const _AboveRow(this.bottom);

  final double bottom;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-size.width, -size.height, size.width * 2, bottom);

  @override
  bool shouldReclip(_AboveRow old) => old.bottom != bottom;
}
