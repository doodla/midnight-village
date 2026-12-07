import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../feel/press.dart';
import '../layout/space.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import 'busy_glow.dart';
import 'fit_line.dart';
import 'paper_mark.dart';
import 'paper_pin.dart';
import 'paper_piece.dart';

export '../copy/copy.dart' show Words;

/// A scrap of bone paper pinned to a board, and tapped as a whole: "What
/// happened", "Leave", a guest's "Play again". Its paper is [paperHeight] tall
/// (more where its words take two lines) and the finger's target is
/// [touchHeight] tall, the paper and an invisible margin round it, so a scrap
/// that looks 40 is hit at 48. The words are in the name face (16), never cut:
/// they are set smaller or on two lines between words. It is a [PaperPiece]
/// (part scrap), with the skin's flat pin through its top left; on a plain
/// screen it is its words in the ground's ink, with the same target. A finger
/// presses it from the frame it lands (`Pressable`): the paper sinks into its
/// shadow; plain, the words dim as a quiet word's do. A scrap that is a mark to
/// set and clear ([marked] not null) wears the [PaperMark] in its end room
/// while it is on, so the mark never changes its size.
class PaperScrap extends StatelessWidget {
  const PaperScrap({
    super.key,
    required this.label,
    required this.onTap,
    this.id,
    this.pinned = true,
    this.width,
    this.sends = false,
    this.busy = false,
    this.marked,
  }) : assert(!busy || sends, 'a scrap that can be busy is one that sends'),
       assert(marked == null || sends, 'a mark is kept in the end room');

  /// The words. A break the caller wants is a newline.
  final Words label;
  final VoidCallback onTap;

  /// Its tap sends a request, so it can be [busy].
  final bool sends;

  /// Its request is on its way: as on `PrimaryButton` and `SecondaryButton`,
  /// the paper is pressed in and lit from inside (bare words on the ground
  /// are lit at their edge, [BusyGlow.around]), the words stay in their place
  /// in their full ink, and a tap does nothing.
  final bool busy;

  /// A mark this scrap sets and clears: on ([PaperMark] in its end room),
  /// off, or null for a scrap that is no mark.
  final bool? marked;

  /// Seeds the tear and the tilt (the label when null).
  final Object? id;
  final bool pinned;

  /// The paper's width; as wide as its words when null.
  final double? width;

  /// The paper's height for one line of words.
  static const paperHeight = 40.0;

  /// The paper's height for two lines of words.
  static const paperHeightTwoLines = 48.0;

  /// What a finger can hit: the paper and the invisible margin round it.
  static const touchHeight = 48.0;

  /// The end room of a scrap that [sends]: what a scrap at rest has always
  /// kept at its end, so lighting it never changes its size or what sits
  /// beside it (12's "Play again" takes the rest of the row).
  static const busyRoom = Space.sm + Space.xl + Space.xxs;

  @override
  Widget build(BuildContext context) {
    final words = _lit(
      context,
      busy,
      _Words(
        label,
        pinned: pinned && context.dress.isPaper,
        endRoom: sends ? busyRoom : Space.md,
        lit: busy,
        marked: marked ?? false,
      ),
    );
    final tap = busy ? null : onTap;
    return Semantics(
      button: true,
      label: label.replaceAll('\n', ' '),
      value: busy ? SpokenCopy.working : null,
      toggled: marked,
      excludeSemantics: true,
      onTap: tap,
      child: Pressable(
        builder: (context, press, _) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: tap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: touchHeight),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: context.dress.isPaper
                  ? SizedBox(
                      width: width,
                      child: PaperPiece(
                        part: PaperPart.scrap,
                        id: id ?? label,
                        press: press,
                        pressed: busy,
                        child: words,
                      ),
                    )
                  : SizedBox(
                      width: width,
                      child: PressFade(
                        press: press,
                        to: context.skin.dimmed,
                        child: words,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// While busy: paper is lit from inside, under its dark ink (light words on
/// the ground are lit at their edge, by [_Words]).
Widget _lit(BuildContext context, bool busy, Widget words) {
  if (!busy || !context.dress.isPaper) return words;
  return Stack(
    children: [
      const Positioned.fill(child: BusyGlow()),
      words,
    ],
  );
}

/// A slip of bone paper that says something and is no control: the words of a
/// step, "{host} starts the next game.", a number on a twine. Pinned when it is
/// on a board, loose when it is not. Its words are in the name face, never cut.
class PaperSlip extends StatelessWidget {
  const PaperSlip({
    super.key,
    required this.label,
    this.id,
    this.pinned = true,
    this.maxWidth,
    this.maxLines,
  });

  final String label;
  final Object? id;
  final bool pinned;

  /// The most lines its words wrap to (null: the lines [label] has): a
  /// sentence of any length on a slip of [maxWidth].
  final int? maxLines;

  /// The most it is wide: its words wrap between words, then are set smaller,
  /// before they are cut.
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final paper = context.dress.isPaper;
    final words = _Words(label, pinned: pinned && paper, maxLines: maxLines);
    final body = paper
        ? PaperPiece(part: PaperPart.scrap, id: id ?? label, child: words)
        : words;
    return Semantics(
      label: label.replaceAll('\n', ' '),
      excludeSemantics: true,
      child: maxWidth == null
          ? body
          : ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth!),
              child: body,
            ),
    );
  }
}

/// The words of a scrap or a slip, on its paper: padded, with the pin's room
/// kept clear on the left when it is pinned.
class _Words extends StatelessWidget {
  const _Words(
    this.label, {
    required this.pinned,
    this.maxLines,
    this.endRoom = Space.md,
    this.lit = false,
    this.marked = false,
  });

  final String label;
  final bool pinned;
  final int? maxLines;

  /// Busy: bare on the ground, its words are lit at their edge.
  final bool lit;

  /// The padding at its end: more on a scrap that sends.
  final double endRoom;

  /// The mark, in the end room: navy wax with a bone tick on the paper (as
  /// a seal's, to stand off bone), the ground's own on a plain screen.
  final bool marked;

  @override
  Widget build(BuildContext context) {
    final paper = context.dress.isPaper;
    final drawn = '\n'.allMatches(label).length + 1;
    final lines = maxLines ?? drawn;
    final style = context.skin.typography.name.copyWith(
      color: paper
          ? PaperPiece.inkOf(context, PaperPart.scrap)
          : context.ground.text,
    );
    final pin = context.skin.parts.pinSize;
    final text = FitWords(
      label,
      style: style,
      textAlign: TextAlign.center,
      maxLines: lines,
    );
    final body = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: drawn > 1
            ? PaperScrap.paperHeightTwoLines
            : PaperScrap.paperHeight,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          pinned ? Space.md + pin : Space.md,
          Space.xxs,
          endRoom,
          Space.xxs,
        ),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: lit && !paper ? BusyGlow.around(child: text) : text,
        ),
      ),
    );
    final ground = context.ground;
    final mark = Positioned(
      right: Space.sm,
      top: 0,
      bottom: 0,
      child: Center(
        child: PaperMark(
          size: PaperMarkCorner.size,
          color: paper ? ground.onMark : null,
          onColor: paper ? ground.mark : null,
        ),
      ),
    );
    if (!pinned && !marked) return body;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        body,
        if (marked) mark,
        if (pinned)
          Positioned(
            left: Space.xs,
            top: Space.xs,
            child: PaperPin(ink: PaperPiece.inkOf(context, PaperPart.scrap)),
          ),
      ],
    );
  }
}
