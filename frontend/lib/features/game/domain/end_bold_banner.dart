import 'dart:math' as math;
import 'dart:ui';

import '../../../design_system/board/board_places.dart';
import 'end_bold_numbers.dart';
import 'end_bold_result.dart';
import 'end_bold_words.dart';

/// The banner over the board: its paper, and its words in the middle of the
/// paper's flat part.
class BoldBannerPlan {
  factory BoldBannerPlan(
    BoardPlaces places,
    List<BoldSaying> sayings,
    BoldMeasure measure, {
    required double textScale,
  }) {
    final big = places.big;
    final tall = big ? BoldEnd.bannerBig : BoldEnd.banner;
    final scale = tall / BoldEnd.bannerPixels.height;
    final width = math.min(
      BoldEnd.bannerMost,
      places.size.width - BoldEnd.bannerAside,
    );
    final top = places.inset + (big ? BoldEnd.bannerTopBig : BoldEnd.bannerTop);
    final flat = BoldEnd.bannerFlat;
    final room = width - (BoldEnd.bannerPixels.width - flat.width) * scale;
    final most = math.max(
      flat.height * scale,
      places.top - top - tall + flat.height * scale - BoldEnd.bannerCurl,
    );
    final text = _set(
      sayings,
      room: room,
      height: most,
      from: (big ? BoldEnd.bannerSizeBig : BoldEnd.bannerSize) * textScale,
      wide: big,
      measure: measure,
    );
    final over = text.height(BoldEnd.bannerLine) - flat.height * scale;
    final more = over > 0 ? over + BoldEnd.bannerCurl : 0.0;
    final box = Rect.fromLTWH(
      (places.size.width - width) / 2,
      top,
      width,
      tall + more,
    );
    return BoldBannerPlan._(
      box: box,
      scale: scale,
      words: Rect.fromLTWH(
        box.left + flat.left * scale,
        box.top + flat.top * scale,
        room,
        flat.height * scale + math.max(0, over),
      ),
      text: text,
    );
  }

  const BoldBannerPlan._({
    required this.box,
    required this.scale,
    required this.words,
    required this.text,
  });

  final Rect box;

  /// The points of one of the picture's pixels.
  final double scale;

  /// Where the words may lie.
  final Rect words;
  final BoldText text;
}

/// The first of [sayings] that fits, as large as it does; who won begins a line
/// of its own, and each sentence keeps to one where a little smaller does it.
BoldText _set(
  List<BoldSaying> sayings, {
  required double room,
  required double height,
  required double from,
  required bool wide,
  required BoldMeasure measure,
}) {
  final least = math.min(from, BoldEnd.bannerLeast);
  BoldText? whole(BoldSaying saying, double least, int lines) {
    for (var size = from; size >= least; size -= BoldEnd.bannerSmaller) {
      double w(String text) => measure(BoldFace.name, text, size);
      final died = boldLines(saying.died, room, wide: w);
      final won = boldLines(saying.won, room, wide: w);
      if (died == null || won == null) continue;
      final text = BoldText([...died, ...won], size);
      if (text.lines.length <= lines &&
          text.height(BoldEnd.bannerLine) <= height) {
        return text;
      }
    }
    return null;
  }

  for (final saying in sayings) {
    if (saying.wide && !wide) continue;
    final text =
        whole(saying, math.max(least, from * BoldEnd.bannerWhole), 2) ??
        whole(saying, least, saying.lines);
    if (text != null) return text;
  }
  double w(String text) => measure(BoldFace.name, text, least);
  return BoldText([
    ...boldLinesBroken(sayings.last.died, room, wide: w),
    ...boldLinesBroken(sayings.last.won, room, wide: w),
  ], least);
}
