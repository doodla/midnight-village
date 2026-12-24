import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../../design_system/copy/copy.dart';
import '../../../design_system/models/role.dart';
import '../../../design_system/models/swap_words.dart';
import 'end_board_metrics.dart';
import 'my_card.dart';
import 'night_timeline.dart';

// The head of the settled board (docs/specs/frontend/end-board.md, section
// 3a): what the night did to the card of this phone's player, beside the
// lantern and over the cards. Pure: what it says and where each piece lies.

typedef HeadSlip = ({SwapWords words, Rect rect});

/// The head: the cards the player held, first to last, and a slip for each
/// step that moved the card; or the one quiet slip that says it stayed.
@immutable
class EndHead {
  const EndHead({required this.slips, this.chain});

  final List<HeadSlip> slips;

  /// Null when the card stayed.
  final ({ChainFit fit, Rect rect})? chain;

  /// Whether the night moved the card: then the board goes up to the head
  /// once every card has turned.
  bool get moved => chain != null;

  double get bottom => slips.last.rect.bottom;

  EndHead shift(double dy) => EndHead(
    slips: [
      for (final s in slips) (words: s.words, rect: s.rect.translate(0, dy)),
    ],
    chain: switch (chain) {
      (:final fit, :final rect) => (fit: fit, rect: rect.translate(0, dy)),
      null => null,
    },
  );
}

/// The head for [card] on a board [boardWidth] wide, from its top; [names] by
/// player id, words as [measure] sets them.
EndHead endHeadOf(
  MyCard card, {
  required String Function(int id) names,
  required double boardWidth,
  required double nameLine,
  required double roleLine,
  required EndMeasure measure,
}) {
  final left = EndMetrics.headLeft;
  final width = EndMetrics.headWidthFor(boardWidth);
  SwapEnd end(CardPlace place) => switch (place) {
    PlayerPlace(:final playerId) => SwapEnd.player(names(playerId)),
    CenterPlace() => const SwapEnd.middle(),
  };
  final held = [card.dealt.strip, for (final m in card.moves) m.held.strip];
  final words = card.moves.isEmpty
      ? const [SwapWords.stayed()]
      : [
          for (final m in card.moves)
            SwapWords(
              role: m.role,
              doer: m.byOneOfTheTwo ? null : names(m.doer),
              first: end(m.first),
              second: end(m.second),
              spoken: EndCopy.spokenSwap.fillIn([
                m.line.substring(0, m.line.length - 1),
                m.held.strip.displayName,
              ]),
            ),
        ];
  var y = card.moves.isEmpty ? EndMetrics.stayedTop : EndMetrics.headTop;
  ({ChainFit fit, Rect rect})? chain;
  if (held.length > 1) {
    final fit = ChainFit.of(
      held,
      room: width,
      roleLine: roleLine,
      measure: (text) => measure(EndText.role, text),
    );
    chain = (fit: fit, rect: Rect.fromLTWH(left, y, width, fit.height));
    y += fit.height + EndMetrics.headGap;
  }
  final slips = <HeadSlip>[];
  for (final w in words) {
    final fit = SwapFit.of(
      w,
      room: width,
      nameLine: nameLine,
      measure: (text) => measure(EndText.name, text),
    );
    slips.add((
      words: w,
      rect: Rect.fromLTWH(left, y, fit.width ?? width, fit.height),
    ));
    y += fit.height + EndMetrics.headGap;
  }
  return EndHead(slips: slips, chain: chain);
}
