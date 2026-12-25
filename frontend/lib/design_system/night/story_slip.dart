import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../copy/win_text.dart';
import '../layout/set_words.dart';
import '../layout/space.dart';
import '../models/role.dart';
import '../primitives/art_picture.dart';
import '../primitives/paper_piece.dart';
import '../primitives/screen_frame.dart';
import '../primitives/swap_arrows.dart';
import '../primitives/you_seal.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import '../skin/skin_type.dart';
import '../skin/werewolf_portrait.dart';
import 'night_story.dart';

/// The paper under a night's picture (08's My night, held): what happened,
/// where the cards do not say it; how you win now, by the last card you know
/// you have; and, under a rule, whether your card may have moved since. As wide
/// as its room, its words from the left.
class StorySlip extends StatelessWidget {
  const StorySlip({
    super.key,
    required this.story,
    required this.said,
    this.unplayed = true,
    this.since = true,
    this.tight = false,
    this.whole = true,
    this.slide,
  });

  final NightStory story;

  /// The story's sentence, in the form there is room for.
  final StoryLine said;

  /// Says [NightStory.unplayed], where the story has it.
  final bool unplayed;

  /// Says whether the card may have moved ([WinText.since]).
  final bool since;

  /// Its gaps at their least.
  final bool tight;

  /// Its room is as tall as its words; else they slide in it, and fade into
  /// the paper at its foot while there is more.
  final bool whole;

  /// Slides them there.
  final ScrollController? slide;

  static const padding = EdgeInsets.fromLTRB(
    Space.lg,
    Space.md,
    Space.lg,
    Space.md,
  );

  /// The marks before a row (a Werewolf's face, the swap's arrows) stand in
  /// one column, so the words after them line up.
  static const _mark = 36.0;
  static const _markGap = Space.md;

  static const _tightPadding = EdgeInsets.fromLTRB(
    Space.lg,
    Space.sm,
    Space.lg,
    Space.sm,
  );

  /// The gaps down it: after what happened, after the heading, between the
  /// two cases, and either side of the rule.
  static ({double said, double heading, double cases, double rule}) _gaps(
    bool tight,
  ) => tight
      ? (said: Space.hairline, heading: 0, cases: Space.xxs, rule: Space.xs)
      : (
          said: Space.sm,
          heading: Space.xxs,
          cases: Space.sm,
          rule: Space.smPlus,
        );
  static const _rule = 1.0;

  /// The height it takes [width] wide, its words set at [scaler].
  static double heightOf(
    BuildContext context,
    NightStory story,
    double width,
    TextScaler scaler, {
    required StoryLine said,
    bool unplayed = true,
    bool since = true,
    bool tight = false,
  }) {
    final words = _SlipWords(
      context,
      story,
      said,
      unplayed ? story.unplayed : null,
      context.ground.text,
    );
    final gaps = _gaps(tight);
    final padding = tight ? _tightPadding : StorySlip.padding;
    final room = width - padding.horizontal;
    double tall(InlineSpan span, double room) => SetWords(
      span,
      scaler: scaler,
      direction: TextDirection.ltr,
    ).sizeIn(math.max(1, room)).height.ceilToDouble();
    var height = padding.vertical + tall(words.heading, room) + gaps.heading;
    if (!story.shown) height += tall(words.said, room) + gaps.said;
    for (final (i, c) in story.wins.cases.indexed) {
      if (i > 0) height += gaps.cases;
      height += c.werewolves == null
          ? tall(words.of(c), room)
          : math.max(
              _faceHeight(context),
              tall(words.of(c), room - _mark - _markGap),
            );
    }
    if (since) {
      height +=
          2 * gaps.rule +
          _rule +
          (story.wins.mayHaveMoved
              ? math.max(
                  SwapArrows.besideWords.height,
                  tall(words.since, room - _mark - _markGap),
                )
              : tall(words.since, room));
    }
    return height;
  }

  static double _faceHeight(BuildContext context) =>
      _mark / context.roleArt(RoleId.werewolf).pixels.aspectRatio;

  @override
  Widget build(BuildContext context) {
    final ink = PaperPiece.inkOf(context, PaperPart.scrap);
    final words = _SlipWords(
      context,
      story,
      said,
      unplayed ? story.unplayed : null,
      ink,
    );
    final gaps = _gaps(tight);
    final scaler = MediaQuery.textScalerOf(context);
    // Laid out exactly as [heightOf] measures it: no inherited style.
    Widget text(InlineSpan span) => RichText(text: span, textScaler: scaler);
    Widget row(Widget mark, InlineSpan span) => Row(
      children: [
        SizedBox(
          width: _mark,
          child: Center(child: mark),
        ),
        const SizedBox(width: _markGap),
        Expanded(child: text(span)),
      ],
    );
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!story.shown) ...[text(words.said), SizedBox(height: gaps.said)],
        text(words.heading),
        SizedBox(height: gaps.heading),
        for (final (i, c) in story.wins.cases.indexed) ...[
          if (i > 0) SizedBox(height: gaps.cases),
          if (c.werewolves case final there?)
            row(
              SizedBox(
                height: _faceHeight(context),
                child: _WerewolfMark(there: there, ink: ink),
              ),
              words.of(c),
            )
          else
            text(words.of(c)),
        ],
        if (since) ...[
          SizedBox(height: gaps.rule),
          SizedBox(
            width: double.infinity,
            height: _rule,
            child: ColoredBox(color: context.skin.paper.hairline),
          ),
          SizedBox(height: gaps.rule),
          if (story.wins.mayHaveMoved)
            row(
              CustomPaint(
                painter: SwapArrows(ink),
                size: SwapArrows.besideWords,
              ),
              words.since,
            )
          else
            text(words.since),
        ],
      ],
    );
    return PaperPiece(
      part: PaperPart.scrap,
      id: ('story', story.line.text),
      // As wide as its room: a tilt would put its corners outside.
      level: true,
      child: Padding(
        padding: tight ? _tightPadding : padding,
        child: whole
            ? column
            : FadingScroll(
                controller: slide,
                fadeTo: PaperPiece.fillOf(context, PaperPart.scrap),
                child: column,
              ),
      ),
    );
  }
}

/// The slip's words in their type, one place for the measure and the paper.
class _SlipWords {
  _SlipWords(
    BuildContext context,
    this.story,
    this._said,
    this._unplayed,
    this.ink,
  ) : type = context.skin.typography;

  final NightStory story;
  final StoryLine _said;
  final String? _unplayed;
  final Color ink;
  final SkinType type;

  TextStyle get _plain => type.bodyLarge.copyWith(color: ink);
  TextStyle get _strong => type.bodyStrong.copyWith(color: ink);

  InlineSpan get said => TextSpan(
    style: _strong,
    children: [
      for (final part in _said.parts)
        TextSpan(
          text: part.text,
          style: part.name ? type.name.copyWith(color: ink) : null,
        ),
      if (_unplayed case final line?) TextSpan(text: ' $line'),
    ],
  );

  InlineSpan get heading => TextSpan(
    text: story.wins.heading,
    style: type.heading.copyWith(color: ink),
  );

  InlineSpan of(WinCase c) => TextSpan(
    style: _plain,
    children: [
      if (c.when case final if_?) TextSpan(text: '$if_\n', style: _strong),
      TextSpan(text: c.then),
    ],
  );

  InlineSpan get since => TextSpan(text: story.wins.since, style: _plain);
}

/// A player is a Werewolf: his face; none is: the same, grey, struck through.
class _WerewolfMark extends StatelessWidget {
  const _WerewolfMark({required this.there, required this.ink});

  final bool there;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final radius = BorderRadius.circular(skin.shape.radiusTiny);
    final face = ClipRRect(
      borderRadius: radius,
      child: ArtPicture(context.roleArt(RoleId.werewolf)),
    );
    if (there) return face;
    return CustomPaint(
      foregroundPainter: _Strike(ink, skin.paper.paper),
      child: ColorFiltered(colorFilter: YouSeal.grey, child: face),
    );
  }
}

class _Strike extends CustomPainter {
  const _Strike(this.ink, this.edge);

  final Color ink;
  final Color edge;

  static const _wide = 3.5;
  static const _edge = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    const in_ = 5.0;
    final from = Offset(in_, size.height - in_);
    final to = Offset(size.width - in_, in_);
    for (final (color, width) in [(edge, _wide + 2 * _edge), (ink, _wide)]) {
      canvas.drawLine(
        from,
        to,
        Paint()
          ..color = color
          ..strokeWidth = width,
      );
    }
  }

  @override
  bool shouldRepaint(_Strike old) => old.ink != ink || old.edge != edge;
}
