import 'dart:async';

import 'package:flutter/widgets.dart';

import '../feel/motion_transform.dart';
import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'asked_again.dart';

/// The parts of the candle, the keys tests find them by.
enum ClockCandlePart { slot, wax, flame }

/// The time left, as a candle.
///
/// A plain stick of the candle picture's wax (`CandleArt`) and its flame.
/// With [share] 1 it is whole; as the stage runs out the wax burns down and
/// the flame shrinks, to a short stub with a small flame at 0 (it never goes
/// out: the server says when the stage ends). A new level glides in over
/// [Motion.settle] (at once with reduce motion), then the candle is still:
/// the flame does not flicker, so a screen at rest draws nothing. A step too
/// small to see ([glideFromPixels]) is drawn at once, in the one frame the
/// rebuild already costs.
///
/// It is art: its height is the skin's (`PaperParts.clockCandle`), the same
/// at every text size.
class ClockCandle extends StatefulWidget {
  const ClockCandle({super.key, required this.share});

  /// How much of the stage is left, 0 to 1.
  final double share;

  /// The least a step must move the candle, in device pixels, to glide: a
  /// smaller one is drawn at once. The screen redraws whole on the web, so
  /// every frame of a glide costs a whole screen, and a move under one
  /// device pixel (one second of a long talk) cannot be seen as a glide;
  /// the only frame that shows it is the one that draws it. Judged by size,
  /// never by cause: a short stage, a new stage and a changed timer move
  /// the candle further and glide as they always did.
  static const glideFromPixels = 1.0;

  /// How far, in points, the candle's drawn parts move between [from] and
  /// [to]: the most of the wax's top dropping, the flame's top (it drops
  /// with the wax and its own size changes) and the flame's width.
  static double movedBy(Skin skin, double from, double to) {
    final cut = skin.art.candleCut;
    final scale = skin.parts.clockCandle / cut.view.height;
    final share = (to.clamp(0.0, 1.0) - from.clamp(0.0, 1.0)).abs();
    final wax = (1 - lowWax) * share * (cut.stickBottom - cut.stickTop) * scale;
    final flame = (1 - lowFlame) * share;
    final flameSize = cut.flame.size * scale;
    return [
      wax,
      wax + flameSize.height * flame,
      flameSize.width * flame,
    ].reduce((a, b) => a > b ? a : b);
  }

  @override
  State<ClockCandle> createState() => _ClockCandleState();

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
}

class _ClockCandleState extends State<ClockCandle>
    with SingleTickerProviderStateMixin {
  double get _end => widget.share.clamp(0.0, 1.0);
  late final _shown = AnimationController(vsync: this, value: _end);
  // Both pictures survive every tick. They can still retry independently
  // or ask for the right size when the skin or pixel ratio changes.
  late final _candle = _Candle(level: _shown.view);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && _shown.isAnimating) {
      _shown.value = _end;
    }
  }

  @override
  void didUpdateWidget(ClockCandle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_end == oldWidget.share.clamp(0.0, 1.0)) return;
    // A second step can arrive mid-glide. Measure from what is drawn now.
    final pixels =
        ClockCandle.movedBy(context.skin, _shown.value, _end) *
        MediaQuery.devicePixelRatioOf(context);
    final duration = Motion.within(context, Motion.settle);
    if (pixels < ClockCandle.glideFromPixels || duration == Duration.zero) {
      _shown.value = _end;
    } else {
      unawaited(
        _shown.animateTo(_end, duration: duration, curve: Motion.curve),
      );
    }
  }

  @override
  void dispose() {
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _candle;
}

/// The wick and wax travel together. Their layout stays fixed even while
/// the candle is gliding. Only the drop and the flame's scale change.
class _Candle extends StatelessWidget {
  const _Candle({required this.level});

  final Animation<double> level;

  static Matrix4 _flame(double share) {
    final scale = ClockCandle.flameScale(share);
    return Matrix4.diagonal3Values(scale, scale, 1);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final cut = skin.art.candleCut;
    final size = ClockCandle.sizeOf(skin);
    final scale = size.height / cut.view.height;
    Offset at(Offset canvas) => (canvas - cut.view.topLeft) * scale;
    final wax = at(cut.wax.at);
    final base = at(cut.wick);
    final flameSize = cut.flame.size * scale;
    Matrix4 drop(double share) => Matrix4.translationValues(
      0,
      (1 - ClockCandle.waxScale(share)) *
          (cut.stickBottom - cut.stickTop) *
          scale,
      0,
    );
    return ExcludeSemantics(
      child: SizedBox.fromSize(
        size: size,
        child: ClipRect(
          clipper: _AboveRow(at(Offset(0, cut.stickBottom)).dy),
          child: MotionTransform(
            animation: level,
            matrix: drop,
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
                Positioned(
                  left: base.dx - flameSize.width / 2,
                  top: base.dy - flameSize.height,
                  child: MotionTransform(
                    key: const ValueKey(ClockCandlePart.flame),
                    animation: level,
                    matrix: _flame,
                    alignment: Alignment.bottomCenter,
                    child: _cut(context, cut.flame, scale),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One cut of the candle at [scale].
Widget _cut(BuildContext context, CandleCut c, double scale, {Key? key}) {
  final picture = context.skin.art.candleSprite(c);
  final box = c.size * scale;
  final image = picture.decodedFor(box, MediaQuery.devicePixelRatioOf(context));
  return AskedAgain(
    key: key,
    picture.path,
    builder: (key, lost) => Image(
      key: key,
      image: image,
      width: box.width,
      height: box.height,
      fit: BoxFit.fill,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (context, error, stack) =>
          SizedBox.fromSize(size: box, child: lost(context, error, stack)),
    ),
  );
}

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
