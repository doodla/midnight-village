import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import 'art_picture.dart';
import 'paper_mark.dart';
import 'paper_piece.dart';
import 'you_seal.dart';
import 'you_tag.dart';

/// Where a player is in a stage the table waits on (04, 08, 09).
enum TagState {
  /// No stage waits, or the server did not say who is done.
  plain,

  /// Still to go: bright, raised, the hourglass ([WaitingMark]) on it.
  pending,

  /// Done: pressed flat and dimmed.
  done,

  /// Left the table while it waited: torn and dark, "Left" on it.
  gone,
}

/// A player's name on a tag of paper, set down square: their sigil and their
/// whole name, in every [state] ([TagState]). It is as wide as the name needs
/// and as wide in every state ([widthOf]), so nothing round it moves when it
/// turns; the hourglass has room of its own past the name's end and never
/// covers a letter. Your own ([you]) says "You" where another's sigil is, and
/// is no wider for it: the table's tags lie the same whichever seat is yours.
///
/// Everything on it is in proportion to [size], the height its name's letters
/// are drawn at, the phone's text size already in it: the caller fits a table
/// of tags in its room by giving them all one smaller size (`TagPlan`), never
/// by cutting a name. It is not a button. Plain (no paper), it is the sigil,
/// the name and the sign.
class NameTag extends StatelessWidget {
  const NameTag({
    super.key,
    required this.name,
    required this.token,
    required this.size,
    this.state = TagState.plain,
    this.you = false,
  });

  final String name;

  /// The player's sigil; none drawn when this app does not know it.
  final TokenId? token;
  final TagState state;

  /// This phone's own player.
  final bool you;

  /// The size the name is drawn at, as pixels on the phone.
  final double size;

  /// The parts, each a share of [size]: before the first thing on the tag;
  /// between two things on it; the sigil; the hourglass, how far it hangs
  /// over the corner and how clear of the last letter it stays; the tag's
  /// height.
  static const _start = 0.5;
  static const _gap = 0.55;
  static const _sigil = 1.5;
  static const _sign = 1.45;
  static const _hang = 0.45;
  static const _clear = 0.12;
  static const _tall = 2.05;

  /// How far "You"'s plate reaches past the word, sideways and up and down,
  /// a share of [size]: far enough that the word stands on it alone, and under
  /// [_gap], so it stays off the name.
  static const _plate = Offset(0.44, 0.42);

  /// "You" beside the name, a share of [size], never under the label floor.
  static const _youShare = 0.75;

  /// The size the sigil is decoded at, whatever size it is drawn at: the
  /// largest a tag draws it, so a table has one picture a player
  /// (`ArtAhead`).
  static const sigilArt = 40.0;

  /// How far the hourglass of a tag of [size] reaches past its top and its
  /// end.
  static double hangOf(double size) => size * _hang;

  static double heightOf(double size) => (size * _tall).ceilToDouble();

  static double _youSize(double size) =>
      math.max(ReadingFloor.caption, size * _youShare);

  /// The styles its words are measured in ([widthOf]): the name, "Left",
  /// "You".
  static List<TextStyle> stylesOf(Skin skin) {
    final type = skin.typography;
    return [type.name, type.bodyStrong, type.tag];
  }

  /// How wide a tag for [name] is, in any state, on [skin].
  static double widthOf(Skin skin, String name, {required double size}) {
    final type = skin.typography;
    final words = _across(name, _at(type.name, size));
    final waiting =
        size * (_start + _gap) +
        _headOf(skin, size) +
        words +
        size * (_clear + _sign - _hang);
    final left =
        size * (_start + _gap + _start) +
        words +
        _across(CommonCopy.left, _at(type.bodyStrong, size));
    return math.max(waiting, left).ceilToDouble() + 1;
  }

  /// The room before the name, a sigil's or "You"'s: the same on every tag.
  static double _headOf(Skin skin, double size) => math.max(
    size * _sigil,
    _across(NightCopy.you, _at(skin.typography.tag, _youSize(size))),
  );

  static TextStyle _at(TextStyle role, double size) =>
      role.copyWith(fontSize: size);

  static double _across(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// What is said after the name: that it is yours, and where its player is.
  String? get _spoken {
    final said = [
      if (you) NightCopy.you,
      if (state == TagState.pending) SpokenCopy.stillToGo,
      if (state == TagState.gone) CommonCopy.left,
    ];
    return said.isEmpty ? null : said.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final paper = context.dress.isPaper;
    final gone = state == TagState.gone;
    final pending = state == TagState.pending;
    final ink = !paper
        ? context.ground.text
        : gone
        ? skin.night.text
        : PaperPiece.inkOf(context, PaperPart.scrap);
    final duration = Motion.within(context, Motion.settle);
    final content = SizedBox(
      width: widthOf(skin, name, size: size),
      height: heightOf(size),
      child: Padding(
        padding: EdgeInsets.only(left: size * _start),
        child: Row(
          spacing: size * _gap,
          children: [
            if (!gone)
              SizedBox(
                width: _headOf(skin, size),
                child: you ? _youOf(skin, ink) : _sigilOf(context, ink),
              ),
            _line(name, skin.typography.name.copyWith(color: ink)),
            if (gone)
              _line(
                CommonCopy.left,
                skin.typography.bodyStrong.copyWith(color: ink),
              ),
          ],
        ),
      ),
    );
    return Semantics(
      label: name,
      value: _spoken,
      excludeSemantics: true,
      // [size] already has the phone's text size in it.
      child: MediaQuery.withNoTextScaling(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (paper)
              PaperPiece(
                // Torn off in one frame: bone never fades through grey.
                key: ValueKey(gone),
                part: PaperPart.scrap,
                id: name,
                level: true,
                torn: gone,
                fill: switch (state) {
                  TagState.gone => skin.parts.gonePaper,
                  TagState.done => skin.parts.donePaper,
                  TagState.plain || TagState.pending => null,
                },
                flat: state == TagState.done || gone,
                lifted: pending,
                duration: duration,
                child: content,
              )
            else
              content,
            Positioned(
              top: -hangOf(size),
              right: -hangOf(size),
              child: AnimatedOpacity(
                opacity: pending ? 1 : 0,
                duration: duration,
                curve: Motion.curve,
                child: WaitingMark(size: size * _sign),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _line(String words, TextStyle style) =>
      Text(words, maxLines: 1, softWrap: false, style: _at(style, size));

  /// "You" on its plate, which runs a little into the gaps either side.
  Widget _youOf(Skin skin, Color ink) => OverflowBox(
    maxWidth: _headOf(skin, size) + 2 * size * _plate.dx,
    fit: OverflowBoxFit.deferToChild,
    child: YouTag(
      bleed: _plate * size,
      ink: ink,
      compact: true,
      style: _at(skin.typography.tag, _youSize(size)),
    ),
  );

  /// The sigil in its colours, or, once they are done, printed in the paper's
  /// ink.
  Widget _sigilOf(BuildContext context, Color ink) {
    final token = this.token;
    if (token == null) return const SizedBox.shrink();
    final art = ClipOval(child: ArtPicture(context.skin.art.token(token)));
    return Center(
      child: SizedBox.square(
        dimension: size * _sigil,
        child: FittedBox(
          child: SizedBox.square(
            dimension: sigilArt,
            child: state == TagState.done
                ? ColorFiltered(colorFilter: YouSeal.printed(ink), child: art)
                : art,
          ),
        ),
      ),
    );
  }
}
