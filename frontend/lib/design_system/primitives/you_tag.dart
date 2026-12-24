import 'package:material_ui/material_ui.dart';

import '../copy/copy.dart';
import '../layout/space.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import 'fit_line.dart';
import 'paper_piece.dart';
import 'text_backing.dart';

/// "You" beside the viewer's own name wherever players are listed (02's
/// table, 10's count, 11's results): outlined in [ink], never filled, so it
/// does not read as a role's tag (cold read on the real screens: "which one
/// is me?").
class YouTag extends StatelessWidget {
  const YouTag({
    super.key,
    required this.ink,
    this.compact = false,
    this.style,
    this.bleed,
  });

  /// The room round the word on its own piece of paper.
  static const pad = EdgeInsets.symmetric(
    horizontal: Space.smPlus,
    vertical: Space.xs,
  );

  /// The colour of the words on what it sits on.
  final Color ink;

  /// One line tall, no more: under a board card, in the room of a name.
  final bool compact;

  /// A compact tag's face, one line tall exactly (the name's, under a card).
  final TextStyle? style;

  /// How far a compact tag's plate reaches past the word: the skin's
  /// `backingBleed` where null (a name tag's own is in proportion to it).
  final Offset? bleed;

  @override
  Widget build(BuildContext context) => _OutlineTag(
    NightCopy.you,
    ink: ink,
    compact: compact,
    style: style,
    bleed: bleed,
  );
}

/// "Practice" after a practice player's name (a seat the server plays) at
/// the table and in the vote, on the name's line: quieter than [YouTag],
/// which stays the one outlined tag in a list. The word alone in the tag's
/// face, no outline, in full ink (it says something true); the token, the
/// thing the seat is named for, says the rest.
class PracticeTag extends StatelessWidget {
  const PracticeTag({super.key, required this.ink});

  /// The colour of the words on what it sits on.
  final Color ink;

  @override
  Widget build(BuildContext context) => FitLine(
    TableCopy.practice,
    style: context.skin.typography.tag.copyWith(color: ink),
  );
}

class _OutlineTag extends StatelessWidget {
  const _OutlineTag(
    this.text, {
    required this.ink,
    required this.compact,
    this.style,
    this.bleed,
  });

  final String text;
  final bool compact;
  final Color ink;
  final TextStyle? style;
  final Offset? bleed;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    // Dressed up: a cut-paper tag (a [PaperPiece]), never an outline.
    if (context.dress.isPaper) {
      // A plate of paper in the ink of what it lies on (a navy tag on a bone
      // row, a bone one on the night), the words the other way round, in the
      // tag face the table's own "You" is set in everywhere.
      final face = ((compact ? style : null) ?? skin.typography.tag).copyWith(
        color: ink.computeLuminance() < 0.3
            ? skin.night.text
            : skin.night.ground,
      );
      // Under a card (compact) the plate is paint only and takes no room, so
      // the name keeps the room it had; in a row it is a piece with its own.
      if (compact) {
        final bleed = this.bleed ?? skin.parts.backingBleed;
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: bleed.dx),
          child: TextBacking(
            bleed: bleed,
            part: PaperPart.tag,
            id: text,
            fill: ink,
            child: FitWords(text, maxLines: 1, style: face),
          ),
        );
      }
      return PaperPiece(
        part: PaperPart.tag,
        id: text,
        fill: ink,
        child: Padding(
          padding: YouTag.pad,
          child: FitWords(text, maxLines: 1, style: face),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.sm,
        vertical: Space.xxs,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(skin.shape.radiusTiny),
        border: Border.all(color: ink, width: skin.shape.ring),
      ),
      child: FitWords(
        text,
        maxLines: 1,
        style: skin.typography.tag.copyWith(color: ink),
      ),
    );
  }
}
