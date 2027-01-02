import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../feel/ambient.dart';
import '../feel/press.dart';
import '../layout/space.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import 'busy_glow.dart';
import 'fit_line.dart';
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
/// shadow; plain, the words dim as a quiet word's do.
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
    this.snug = false,
  }) : assert(!busy || sends, 'a scrap that can be busy is one that sends');

  /// The words. A break the caller wants is a newline.
  final Words label;
  final VoidCallback onTap;

  /// Its tap sends a request, so it can be [busy].
  final bool sends;

  /// Its request is on its way: the paper is pressed in and its words
  /// breathe, between their full ink and [busyInk] of it, in their place
  /// (bone paper takes no lantern light: the screen's one amber is its main
  /// button's); bare words on the ground are lit at their edge
  /// ([BusyGlow.around]). A tap does nothing.
  final bool busy;

  /// The least of their ink busy words breathe down to: still past 7:1 on
  /// bone.
  static const busyInk = 0.8;

  /// The paper ends close round its words: a scrap in the corner of a foot
  /// (`FootRow.aside`).
  final bool snug;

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
        room: snug ? Space.xs : Space.md,
        endRoom: snug
            ? Space.xs
            : sends
            ? busyRoom
            : Space.md,
        lit: busy,
      ),
    );
    final tap = busy ? null : onTap;
    return Semantics(
      button: true,
      label: label.replaceAll('\n', ' '),
      value: busy ? SpokenCopy.working : null,
      excludeSemantics: true,
      onTap: tap,
      child: Pressable(
        contactEnabled: tap != null,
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

/// While busy on paper its words breathe (light words on the ground are lit
/// at their edge, by [_Words]).
Widget _lit(BuildContext context, bool busy, Widget words) {
  if (!busy || !context.dress.isPaper) return words;
  return Ambient.continuous(
    still: 1,
    period: Motion.breath,
    builder: (context, breath, child) => FadeTransition(
      opacity: breath.drive(Tween(begin: PaperScrap.busyInk, end: 1)),
      child: child,
    ),
    child: words,
  );
}

/// A slip of bone paper that says something and is no control: the words of a
/// step, "{host} starts the next game.", a number on a twine. Pinned when it is
/// on a board, loose when it is not. Its words are in the name face ([small]:
/// the small one, 14), never cut.
class PaperSlip extends StatelessWidget {
  const PaperSlip({
    super.key,
    required this.label,
    this.id,
    this.pinned = true,
    this.maxWidth,
    this.maxLines,
    this.small = false,
  });

  final String label;
  final Object? id;
  final bool pinned;

  /// A line said in passing beside the controls it is about: the small name
  /// face, on paper no taller than its words.
  final bool small;

  /// The most lines its words wrap to (null: the lines [label] has): a
  /// sentence of any length on a slip of [maxWidth].
  final int? maxLines;

  /// The most it is wide: its words wrap between words, then are set smaller,
  /// before they are cut.
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final paper = context.dress.isPaper;
    final words = _Words(
      label,
      pinned: pinned && paper,
      maxLines: maxLines,
      small: small,
    );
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
    this.room = Space.md,
    this.endRoom = Space.md,
    this.lit = false,
    this.small = false,
  });

  final String label;
  final bool pinned;
  final int? maxLines;
  final bool small;

  /// Busy: bare on the ground, its words are lit at their edge.
  final bool lit;

  /// The padding before the words.
  final double room;

  /// The padding at its end: more on a scrap that sends.
  final double endRoom;

  @override
  Widget build(BuildContext context) {
    final paper = context.dress.isPaper;
    final drawn = '\n'.allMatches(label).length + 1;
    final lines = maxLines ?? drawn;
    final type = context.skin.typography;
    final style = (small ? type.nameSmall : type.name).copyWith(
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
        minHeight: small
            ? 0
            : drawn > 1
            ? PaperScrap.paperHeightTwoLines
            : PaperScrap.paperHeight,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          pinned ? room + pin : room,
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
    if (!pinned) return body;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        body,
        Positioned(
          left: Space.xs,
          top: Space.xs,
          child: PaperPin(ink: PaperPiece.inkOf(context, PaperPart.scrap)),
        ),
      ],
    );
  }
}
