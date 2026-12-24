import 'package:flutter/widgets.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/models/role.dart';
import '../../../../design_system/primitives/board_pieces.dart';
import '../../../../design_system/primitives/coiled_rope.dart';
import '../../../../design_system/primitives/death_mark.dart';
import '../../../../design_system/primitives/one_light.dart';
import '../../../../design_system/primitives/paper_pin.dart';
import '../../../../design_system/primitives/twine.dart';
import '../../../../design_system/primitives/vote_tag.dart';
import '../../../../design_system/primitives/you_seal.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/end_board.dart';
import '../../domain/end_board_metrics.dart';
import '../../domain/end_reveal.dart';
import '../../domain/game_outcome.dart' show EndMarks;
import 'end_reveal.dart';

// The pieces of a card on the settled board, each at the place the plan gave
// it, in the board's coordinates shifted by [origin] (the board's frame in the
// scrolling content). Nothing here decides a size or a place.

BoardPaper paperOf(EndCardLook look) => switch (look) {
  EndCardLook.winner => BoardPaper.winner,
  EndCardLook.loser => BoardPaper.loser,
  EndCardLook.werewolfWon => BoardPaper.werewolfWon,
  EndCardLook.werewolfLost => BoardPaper.werewolfLost,
};

/// The paper of [look]'s side at its full colour, as a winner's: a hanged
/// card's, won or lost.
BoardPaper fullPaperOf(EndCardLook look) => paperOf(switch (look) {
  EndCardLook.loser => EndCardLook.winner,
  EndCardLook.werewolfLost => EndCardLook.werewolfWon,
  _ => look,
});

/// Who wants another game and who has left, for the cards under it
/// ([EndCardView]): the marks change as they come, the plan never does.
class EndMarksScope extends InheritedWidget {
  const EndMarksScope({super.key, required this.marks, required super.child});

  final EndMarks marks;

  static EndMarks of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EndMarksScope>()?.marks ??
      EndMarks.none;

  @override
  bool updateShouldNotify(EndMarksScope old) => old.marks != marks;
}

/// What a screen reader says for a card: the name (and that it is you, or the
/// Hunter's pick), the role (and the dealt one), won, hanged, the votes; and
/// whether its player has left or wants another game ([marks]).
String spokenCard(EndCard c, EndBoardPlan plan, [EndMarks? marks]) {
  if (c.noOne) {
    return [
      EndCopy.cardName.fill({'name': c.name}),
      EndCopy.votes.fill({
        'names': c.tags.map((t) => t.name).join(EndCopy.listComma),
      }),
    ].join(' ');
  }
  final hunter = plan.picks.where((p) => p.pickId == c.id).firstOrNull;
  final words = [
    if (c.you)
      EndCopy.cardYou.fill({'name': c.name})
    else if (hunter != null)
      EndCopy.cardPicked.fill({'name': c.name, 'hunter': hunter.hunterName})
    else
      EndCopy.cardName.fill({'name': c.name}),
    if (c.dealt != null)
      EndCopy.wasRole.fill({
        'now': c.strip.displayName,
        'dealt': c.dealt!.displayName,
      })
    else
      EndCopy.cardRole.fill({'role': c.strip.displayName}),
    if (c.hanged) EndCopy.hangedWord else if (c.won) EndCopy.wonWord,
    if (marks?.gone(c.id) ?? false)
      EndCopy.leftWord
    else if (marks?.marked(c.id) ?? false)
      EndCopy.againWord,
    if (c.tags.isNotEmpty)
      EndCopy.votes.fill({
        'names': c.tags.map((t) => t.name).join(EndCopy.listComma),
      }),
  ];
  return words.join(' ');
}

/// The twine of every strand: from the pin at the card's foot to the hole of
/// the lowest tag at the left, one length, sagging, with a paper shadow away
/// from the light; and a short level one across to each tag that shares a line.
class StrandTwines extends StatelessWidget {
  const StrandTwines({super.key, required this.plan, required this.origin});

  final EndBoardPlan plan;
  final Offset origin;

  @override
  Widget build(BuildContext context) {
    final driver = EndRevealScope.maybeOf(context);
    return Stack(
      children: [
        for (final c in plan.cards)
          if (c.pin != null)
            for (final (to, route) in routesOf(c))
              Positioned.fill(
                child: _drawn(
                  driver,
                  c,
                  to,
                  LitAt(
                    rect: c.reach,
                    child: Transform.translate(
                      offset: origin,
                      child: Twine(route: route),
                    ),
                  ),
                ),
              ),
      ],
    );
  }

  /// In the reveal, the twine runs down from the pin as its tags arrive.
  Widget _drawn(EndRevealDriver? driver, EndCard c, Rect to, Widget twine) {
    if (driver == null) return twine;
    return revealDrawnDown(
      driver,
      top: origin.dy + c.pin!.top,
      bottom: origin.dy + to.bottom + EndMetrics.tagGap,
      child: twine,
    );
  }

  /// Each length of [c]'s twine, with the tag it runs to.
  @visibleForTesting
  static List<(Rect, TwineRoute)> routesOf(EndCard c) {
    Offset hole(Rect tag) => Offset(tag.left + VoteTag.holeAt, tag.center.dy);
    final from = c.pin!.center;
    final first = [
      for (final t in c.tags)
        if (t.column == 0) t.rect,
    ].reduce((a, b) => b.top > a.top ? b : a);
    final to = hole(first);
    return [
      (
        first,
        TwineRoute(
          from,
          Rect.fromPoints(from, to).center + EndMetrics.twineSag,
          to,
        ),
      ),
      for (final t in c.tags)
        for (final left in c.tags)
          if (left.column == t.column - 1 && left.rect.top == t.rect.top)
            (
              t.rect,
              TwineRoute(
                left.rect.center,
                Rect.fromPoints(left.rect.center, hole(t.rect)).center,
                hole(t.rect),
              ),
            ),
    ];
  }
}

/// The Hunter's twine between the two cards: bone, as every twine that is not
/// a Werewolf's (the Hunter is the village's).
class HunterTwine extends StatelessWidget {
  const HunterTwine({
    super.key,
    required this.plan,
    required this.pick,
    required this.origin,
  });

  final EndBoardPlan plan;
  final EndPick pick;
  final Offset origin;

  @override
  Widget build(BuildContext context) {
    final twine = LitAt(
      rect: pick.slip,
      child: Transform.translate(
        offset: origin,
        child: Twine(route: pickRoute(plan, pick)),
      ),
    );
    final driver = EndRevealScope.maybeOf(context);
    return Positioned.fill(
      child: driver == null
          ? twine
          // Brought by the cards ([RevealTie]): it lies here as they land.
          : revealPaint(
              driver,
              opacity: () =>
                  driver.at(RevealBeat.drop, card: pick.pickId) < 1 ? 0 : 1,
              child: twine,
            ),
    );
  }
}

/// One card: the small dealt card behind it, the card, then the ribbon and
/// the "you" seal over it, all tilted about the card's own centre.
class EndCardView extends StatelessWidget {
  const EndCardView({
    super.key,
    required this.card,
    required this.plan,
    required this.origin,
  });

  final EndCard card;
  final EndBoardPlan plan;
  final Offset origin;

  /// The card's face, as the settled board shows it: a hanged card in full
  /// colour and in the light, won or lost. [up] is the reveal, for its twin
  /// held up in front of the board ([EndReveal.twin]), in the light at
  /// [litAt]: its portrait bright, as a winner's is, and as wide as the paper
  /// lets it, untilted (the twin turns it). With [marks], a card whose player
  /// has left hangs crooked ([EndCard.leftAngle]), and the card says so, and
  /// that they want another game.
  static Widget faceOf(
    EndCard c,
    EndBoardPlan plan, {
    EndReveal? up,
    Rect? litAt,
    EndMarks? marks,
  }) => c.noOne
      ? BoardCard(
          name: c.name,
          role: c.face,
          strip: '',
          paper: BoardPaper.noOne,
          size: c.rect.size,
          portraitWidth: c.portraitWidth,
          rect: litAt ?? c.rect,
          angle: c.angle,
          headerHeight: c.header,
          stripHeight: c.stripHeight,
          semantics: spokenCard(c, plan),
          picture: Center(
            child: CoiledRope(
              size:
                  EndMetrics.portraitHeight(c.portraitWidth) * EndMetrics.rope,
            ),
          ),
        )
      : up != null
      ? BoardCard(
          name: c.name,
          role: c.face,
          strip: c.strip.displayName,
          paper: fullPaperOf(c.look),
          size: up.twin.size,
          portraitWidth: up.twin.size.width - 2 * BoardCard.inset,
          window: Size(
            up.twin.size.width - 2 * BoardCard.inset,
            up.twin.portrait,
          ),
          decodeAt: decodedBig(up, up.twin.size.width - 2 * BoardCard.inset),
          rect: litAt ?? c.rect,
          raised: true,
          inLight: true,
          headerHeight: c.header,
          stripHeight: c.stripHeight,
          semantics: spokenCard(c, plan),
        )
      : BoardCard(
          name: c.name,
          role: c.face,
          strip: c.strip.displayName,
          paper: c.hanged ? fullPaperOf(c.look) : paperOf(c.look),
          size: c.rect.size,
          portraitWidth: c.portraitWidth,
          rect: litAt ?? c.rect,
          angle: (marks?.gone(c.id) ?? false) ? c.leftAngle : c.angle,
          raised: c.hanged,
          inLight: c.hanged,
          headerHeight: c.header,
          stripHeight: c.stripHeight,
          semantics: spokenCard(c, plan, marks),
        );

  @override
  Widget build(BuildContext context) {
    final c = card;
    final skin = context.skin;
    final box = c.reach.inflate(2);
    final driver = EndRevealScope.maybeOf(context);
    // In the reveal each piece comes in on its beat; settled, as it is.
    Widget on(RevealBeat beat, Widget piece) =>
        driver == null ? piece : revealFade(driver, beat, piece, card: null);
    Widget pinned(Widget ribbon) {
      if (driver == null) return ribbon;
      final kind = driver.has(RevealBeat.ribbon, card: c.id)
          ? RevealBeat.ribbon
          : RevealBeat.pick;
      return revealPinned(driver, kind, c.id, ribbon);
    }

    final marks = EndMarksScope.of(context);
    final face = faceOf(c, plan, marks: marks);
    final gone = marks.gone(c.id);
    final word = gone
        ? EndCopy.leftTag
        : marks.marked(c.id)
        ? EndCopy.againTag
        : null;
    // The card's own widgets in a box of its reach, placed by the plan.
    Offset local(Rect r) => r.topLeft - box.topLeft;
    return Positioned(
      left: box.left + origin.dx,
      top: box.top + origin.dy,
      width: box.width,
      height: box.height,
      child: _grown(
        driver,
        Stack(
          clipBehavior: Clip.none,
          children: [
            if (c.dealt != null)
              Positioned(
                left: local(c.dealtRect!).dx,
                top: local(c.dealtRect!).dy,
                width: c.dealtRect!.width,
                height: c.dealtRect!.height,
                child: on(
                  RevealBeat.grow,
                  LitAt(
                    rect: c.dealtRect!,
                    child: DealtCard(
                      role: c.dealt!,
                      size: c.dealtRect!.size,
                      rect: c.dealtRect!,
                    ),
                  ),
                ),
              ),
            Positioned(
              left: local(c.rect).dx,
              top: local(c.rect).dy,
              width: c.rect.width,
              height: c.rect.height,
              child: driver == null ? face : revealCardTurn(driver, c, face),
            ),
            if (c.ribbonRect != null)
              Positioned(
                left: local(c.ribbonRect!).dx,
                top: local(c.ribbonRect!).dy,
                width: c.ribbonRect!.width,
                height: c.ribbonRect!.height,
                child: pinned(
                  LitAt(
                    rect: c.ribbonRect!,
                    child: DeathRibbon(width: c.ribbonRect!.width),
                  ),
                ),
              ),
            if (c.sealRect != null)
              Positioned(
                left: local(c.sealRect!).dx,
                top: local(c.sealRect!).dy,
                width: c.sealRect!.width,
                height: c.sealRect!.height,
                child: on(
                  RevealBeat.grow,
                  LitAt(
                    rect: c.sealRect!,
                    child: YouSeal(token: c.token, size: c.sealRect!.width),
                  ),
                ),
              ),
            if (c.wordRect case final at? when word != null)
              Positioned(
                left: local(at).dx,
                top: local(at).dy,
                width: at.width,
                height: at.height,
                child: on(
                  RevealBeat.grow,
                  Transform.rotate(
                    angle: gone ? c.leftAngle : c.angle,
                    origin: c.rect.center - at.center,
                    child: LitAt(
                      rect: at,
                      // Said with the card (spokenCard).
                      child: CardStamp(
                        label: word,
                        ink: gone
                            ? skin.parts.goneStamp
                            : skin.parts.againStamp,
                      ),
                    ),
                  ),
                ),
              ),
            if (c.pin != null)
              Positioned(
                left: local(c.pin!).dx,
                top: local(c.pin!).dy,
                child: on(
                  RevealBeat.tags,
                  LitAt(
                    rect: c.pin!,
                    child: PaperPin(ink: skin.paper.text, size: EndMetrics.pin),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _grown(EndRevealDriver? driver, Widget card) =>
      driver == null ? card : revealCardBox(driver, this.card, card);
}

/// The tags of a card's strand, one under the other.
class EndTagsView extends StatelessWidget {
  const EndTagsView({super.key, required this.card, required this.origin});

  final EndCard card;
  final Offset origin;

  @override
  Widget build(BuildContext context) {
    final driver = EndRevealScope.maybeOf(context);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final t in card.tags)
          Positioned(
            left: t.rect.left + origin.dx,
            top: t.rect.top + origin.dy,
            width: t.rect.width,
            child: _arriving(
              driver,
              t,
              LitAt(
                rect: t.rect,
                child: VoteTag(
                  name: t.name,
                  token: t.token,
                  maxWidth: t.rect.width,
                  height: t.rect.height,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// In the reveal, a tag comes down its twine from the pin and lands.
  Widget _arriving(EndRevealDriver? driver, EndTag t, Widget tag) {
    final pin = card.pin;
    if (driver == null || pin == null) return tag;
    final fall = t.rect.top - pin.center.dy;
    return revealArriving(driver, fall, tag);
  }
}
