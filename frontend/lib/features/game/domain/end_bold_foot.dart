import 'dart:math' as math;
import 'dart:ui';

import '../../../design_system/board/board_places.dart';
import '../../../design_system/copy/copy.dart';
import 'end_bold_numbers.dart';
import 'end_bold_words.dart';

/// The four papers on the cobbles, each with its words, at the reader's text
/// size as far as the paper holds them.
class BoldFootPlan {
  /// [starts]: who starts the next game, under "Play again"; its paper is as
  /// tall as that takes, a name whole and at a name's size.
  factory BoldFootPlan(
    BoardPlaces places,
    BoldMeasure measure, {
    required double textScale,
    required String? starts,
  }) {
    final big = places.big;
    final width = places.size.width;
    final top = places.size.height - places.foot;
    final high = big ? BoldEnd.footTallBig : BoldEnd.footTall;
    Rect paper((double, double) share, {required bool amber}) => Rect.fromLTWH(
      share.$1 * width,
      top +
          (amber
              ? (big ? BoldEnd.againTopBig : BoldEnd.againTop)
              : (big ? BoldEnd.footTopBig : BoldEnd.footTop)),
      share.$2 * width,
      amber ? (big ? BoldEnd.againTallBig : BoldEnd.againTall) : high,
    );
    BoldText fit(List<String> lines, double size, Rect box, BoldFace face) {
      final room = box.width - 2 * BoldEnd.footSide;
      var now = size * textScale;
      bool fits() =>
          lines.every((line) => measure(face, line, now) <= room) &&
          lines.length * now * BoldEnd.footLine <= box.height - 2;
      while (now > BoldEnd.footLeast && !fits()) {
        now -= BoldEnd.smaller;
      }
      return BoldText(lines, math.max(now, BoldEnd.footLeast));
    }

    final leave = paper(BoldEnd.leave, amber: false);
    final what = paper(BoldEnd.what, amber: false);
    var again = paper(BoldEnd.again, amber: true);
    final face = Rect.fromLTWH(
      again.left,
      again.top,
      again.width,
      again.height - BoldEnd.againEdge,
    );
    // The words of both share the paper: what one takes the other has not, and
    // "Play again" stays the larger.
    BoldText labelOver(BoldText says) => fit(
      const [EndCopy.playAgain],
      big ? BoldEnd.againTextBig : BoldEnd.againText,
      says.lines.length > 1
          ? face
          : Rect.fromLTWH(
              face.left,
              face.top,
              face.width,
              face.height - says.height(BoldEnd.footLine),
            ),
      BoldFace.strong,
    );
    var from = BoldEnd.startsText * textScale;
    BoldText under() => starts == null
        ? const BoldText([], 0)
        : _starts(starts, face.width - 2 * BoldEnd.footSide, from, measure);
    var says = under();
    var label = labelOver(says);
    while (from > BoldEnd.nameLeast &&
        label.size < says.size * BoldEnd.againOver) {
      from = math.max(BoldEnd.nameLeast, from - BoldEnd.smaller);
      says = under();
      label = labelOver(says);
    }
    final more = math.max(
      0.0,
      says.height(BoldEnd.footLine) +
          label.height(BoldEnd.footLine) +
          2 -
          face.height,
    );
    again = Rect.fromLTRB(
      again.left,
      again.top - more,
      again.right,
      again.bottom,
    );
    return BoldFootPlan._(
      cog: paper(BoldEnd.cog, amber: false),
      leave: leave,
      what: what,
      again: again,
      leaveText: fit(
        const [EndCopy.leave],
        big ? BoldEnd.leaveTextBig : BoldEnd.leaveText,
        leave,
        BoldFace.strong,
      ),
      whatText: fit(
        EndCopy.whatHappenedTwoLines.split('\n'),
        big ? BoldEnd.footTextBig : BoldEnd.footText,
        what,
        BoldFace.strong,
      ),
      againText: label,
      markedText: fit(
        const [EndCopy.playAgainMarked],
        label.size / textScale,
        Rect.fromLTWH(
          face.left,
          face.top,
          face.width - label.size * (BoldEnd.check + BoldEnd.checkGap),
          face.height,
        ),
        BoldFace.strong,
      ),
      starts: says,
    );
  }

  const BoldFootPlan._({
    required this.cog,
    required this.leave,
    required this.what,
    required this.again,
    required this.leaveText,
    required this.whatText,
    required this.againText,
    required this.markedText,
    required this.starts,
  });

  final Rect cog;
  final Rect leave;
  final Rect what;

  /// The amber paper, its thickness ([BoldEnd.againEdge]) in it.
  final Rect again;
  final BoldText leaveText;
  final BoldText whatText;
  final BoldText againText;

  /// A guest's who has pressed it: the check stands before it.
  final BoldText markedText;
  final BoldText starts;

  /// What a finger may touch for [paper].
  static Rect touch(Rect paper) => Rect.fromCenter(
    center: paper.center,
    width: math.max(paper.width, BoldEnd.tap),
    height: math.max(paper.height, BoldEnd.tap),
  );
}

BoldText _starts(String starts, double room, double from, BoldMeasure measure) {
  double Function(String) at(double size) =>
      (text) => measure(BoldFace.foot, text, size);
  for (var size = from; size > BoldEnd.nameLeast; size -= BoldEnd.smaller) {
    final lines = boldLines(starts, room, wide: at(size));
    if (lines != null && lines.length == 1) return BoldText(lines, size);
  }
  const least = BoldEnd.nameLeast;
  return BoldText(
    boldLines(starts, room, wide: at(least)) ??
        boldLinesBroken(starts, room, wide: at(least)),
    least,
  );
}
