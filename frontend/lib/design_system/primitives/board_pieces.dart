import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../models/role.dart';
import '../skin/dress.dart';
import '../skin/elevation.dart';
import '../skin/end_art.dart';
import '../skin/werewolf_portrait.dart';
import '../skin/skin.dart';
import 'art_picture.dart';
import 'deckle.dart';
import 'fit_line.dart';
import 'hanging_lantern.dart';
import 'one_light.dart';
import 'paper_light.dart';
import 'torn_paper.dart';
import 'retained_art.dart';

export 'board_card_back.dart';
export 'board_light.dart';

// The end board's own pieces beside the parts of piece 1: a player's card on
// the board, the small card tucked behind it, the three cards in the middle,
// the lantern's pool and the vignette, and the cobbles with their torn lip.
// Sizes are the caller's (the layout is `features/game/domain/end_board.dart`);
// every colour, alpha and shadow is the skin's (`PaperParts`) or the one
// light's (`OneLight`).

/// Whether the board's two upward shadows are the stepped paper shadow in place
/// of a blurred one. Only `/speed?trial=1` sets it.
var steppedBoardShadows = false;

List<BoxShadow> _castUp(double rise, Color ink, {required double blur}) => [
  if (steppedBoardShadows)
    for (final step in PaperShadow.of(Offset(0, rise), ink))
      BoxShadow(color: step.color, offset: -step.offset)
  else
    BoxShadow(color: ink, blurRadius: blur, offset: Offset(0, -rise)),
];

/// Which paper a board card is cut from.
enum BoardPaper {
  winner,
  loser,
  werewolfWon,
  werewolfLost,
  night,

  /// A Werewolf-team card of the deck in play (08): the darker red, so its
  /// bone words keep 7:1, its portrait in full colour.
  werewolfDeck,

  /// No one's piece on the end board: night-blue, its words the night's.
  noOne;

  /// A card of [role] at night: the Werewolf team's red, the night's
  /// otherwise.
  static BoardPaper atNight(RoleId role) =>
      role.team == TeamId.werewolf ? werewolfWon : night;
}

/// A player's card pinned on the board: the name (when there is one), the
/// portrait in a 4:3 window showing the whole face with headroom, the role on
/// a tab of paper glued over the portrait's foot and the card's own. A card far
/// from the light is a little darker, unless it stands [inLight]; one that is
/// [raised] (hanged) casts a bigger shadow. Plain, it is the words alone.
class BoardCard extends RetainedArt {
  const BoardCard({
    super.key,
    this.name,
    required this.role,
    required this.strip,
    required this.paper,
    required this.size,
    required this.portraitWidth,
    required this.rect,
    this.angle = 0,
    this.raised = false,
    this.inLight = false,
    this.stripHeight = defaultStripHeight,
    this.headerHeight = defaultHeaderHeight,
    this.semantics,
    this.picture,
    this.window,
    this.decodeAt,
  });

  /// The portrait decoded for this box whatever its size (a held face's
  /// cards: the one decoded ahead of the reveal); null: as drawn.
  final Size? decodeAt;

  /// Drawn in the portrait's window instead of [role]'s art (No one's rope).
  final Widget? picture;

  /// The portrait's window where it is wider than 4:3 (under a long name);
  /// null: [portraitWidth] at 4:3.
  final Size? window;

  /// The player's name; null on a card nobody held (the middle).
  final String? name;

  /// The portrait shown.
  final RoleId role;

  /// The role on the strip.
  final String strip;
  final BoardPaper paper;

  /// The card's size, and its portrait's width (the window is 4:3).
  final Size size;
  final double portraitWidth;

  /// Where the card lies on the board, in the board's coordinates.
  final Rect rect;

  /// Tilted this much, in radians, about its centre.
  final double angle;
  final bool raised;

  /// Not darkened by its distance from the light.
  final bool inLight;

  /// How tall the strip across the portrait's foot and the name's header are.
  final double stripHeight;
  final double headerHeight;

  /// What a screen reader says for the whole card.
  final String? semantics;

  static const defaultHeaderHeight = 22.0;
  static const defaultStripHeight = 17.0;
  static const inset = 4.0;

  /// The room beside the name in its header.
  static const namePad = 10.0;

  /// The tab is as wide as its words and this each side, its foot this far
  /// above the card's.
  static const stripPad = 5.0;
  static const stripUp = 1.0;

  /// Where the portrait is cut from its picture: the face and the air above
  /// it (the picture's own focus is lower, for a taller window).
  static const portraitFocus = Alignment(0, -0.56);

  Color _fill(BuildContext context) {
    final parts = context.skin.parts;
    return switch (paper) {
      BoardPaper.winner => parts.winnerPaper,
      BoardPaper.loser => parts.loserPaper,
      BoardPaper.werewolfWon => parts.werewolfWonPaper,
      BoardPaper.werewolfLost ||
      BoardPaper.werewolfDeck => parts.werewolfLostPaper,
      BoardPaper.night => parts.nightPaper,
      BoardPaper.noOne => context.skin.night.panel,
    };
  }

  bool get _red =>
      paper == BoardPaper.werewolfWon ||
      paper == BoardPaper.werewolfLost ||
      paper == BoardPaper.werewolfDeck;

  @override
  bool sameDrawing(BoardCard previous) =>
      previous.decodeAt == decodeAt &&
      identical(previous.picture, picture) &&
      previous.window == window &&
      previous.name == name &&
      previous.role == role &&
      previous.strip == strip &&
      previous.paper == paper &&
      previous.size == size &&
      previous.portraitWidth == portraitWidth &&
      previous.rect == rect &&
      previous.angle == angle &&
      previous.raised == raised &&
      previous.inLight == inLight &&
      previous.stripHeight == stripHeight &&
      previous.headerHeight == headerHeight &&
      previous.semantics == semantics;

  @override
  Widget draw(BuildContext context) {
    final skin = context.skin;
    final parts = skin.parts;
    final type = skin.typography;
    final ink = _red
        ? parts.onTeamTag
        : paper == BoardPaper.noOne
        ? skin.night.text
        : skin.paper.text;
    final plain = !context.dress.isPaper;
    if (plain) {
      return Semantics(
        label: semantics ?? name ?? strip,
        excludeSemantics: true,
        child: Text(
          name ?? strip,
          style: type.name.copyWith(color: context.ground.text),
        ),
      );
    }
    final light = OneLight.maybeOf(context);
    final elevation = raised
        ? context.ground.elevation.selected
        : context.ground.elevation.card;
    final lean = light?.leanFor(rect) ?? PaperLight.of(context);
    final shadows = light == null
        ? elevation.boxShadowsLeaning(lean)
        : paperShadows(light, rect, elevation);
    final loser = paper == BoardPaper.loser || paper == BoardPaper.werewolfLost;
    final cut = window ?? Size(portraitWidth, portraitWidth * 3 / 4);
    final art = context.roleArt(role);
    Widget portrait =
        picture ??
        ArtPicture(
          art,
          // Each of the Werewolf's portraits has its face at its own height.
          focus: role == RoleId.werewolf
              ? art.focusRound(WerewolfPortraitScope.of(context).face, cut)
              : portraitFocus,
          decodeAt: decodeAt,
        );
    if (loser) {
      portrait = ColorFiltered(
        colorFilter: ColorFilter.mode(
          parts.boardShade.withValues(alpha: 1 - parts.loserDark),
          BlendMode.srcATop,
        ),
        child: ColorFiltered(
          colorFilter: parts.desaturate(parts.loserKeep),
          child: portrait,
        ),
      );
    }
    final fill = _fill(context);
    // No portrait (a name-only card): the words stand on the paper itself.
    final nameOnly = portraitWidth <= 0;
    final opening = SizedBox.fromSize(
      size: cut,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(skin.shape.radiusTiny),
        child: portrait,
      ),
    );
    // The tab lies over the portrait's foot, as wide as its words (a role
    // wider than the portrait still reads whole: the card is as wide as it).
    final stripBar = Positioned(
      left: 0,
      right: 0,
      bottom: stripUp,
      height: stripHeight,
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: fill,
            boxShadow: nameOnly
                ? null
                : _castUp(1, parts.boardShade.withValues(alpha: 0.35), blur: 2),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: stripPad),
            child: Center(
              widthFactor: 1,
              child: FitLine(strip, style: type.tag.copyWith(color: ink)),
            ),
          ),
        ),
      ),
    );
    final body = DecoratedBox(
      decoration: ShapeDecoration(
        color: fill,
        shadows: shadows,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(skin.shape.radiusTiny),
        ),
      ),
      child: SizedBox.fromSize(
        size: size,
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            Column(
              children: [
                if (name != null)
                  SizedBox(
                    height: headerHeight,
                    width: size.width,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: namePad),
                      child: FitLine(
                        name!,
                        style: type.name.copyWith(color: ink),
                      ),
                    ),
                  )
                else
                  const SizedBox(height: inset),
                if (!nameOnly) opening,
              ],
            ),
            if (strip.isNotEmpty) stripBar,
          ],
        ),
      ),
    );
    final lit = light == null || inLight
        ? body
        : ColorFiltered(
            colorFilter: light.dimFilter(rect, parts.boardShade),
            child: body,
          );
    return Semantics(
      label: semantics ?? name ?? strip,
      excludeSemantics: true,
      child: angle == 0 ? lit : Transform.rotate(angle: angle, child: lit),
    );
  }
}

/// The card a player was dealt, small, older, tucked behind their own card's
/// top left corner: a sepia portrait and no words.
class DealtCard extends StatelessWidget {
  const DealtCard({
    super.key,
    required this.role,
    required this.size,
    required this.rect,
  });

  final RoleId role;
  final Size size;
  final Rect rect;

  /// Turned this much.
  static const turn = -13 * math.pi / 180;

  static const _sepia = ColorFilter.matrix(<double>[
    0.393, 0.769, 0.189, 0, 0, //
    0.349, 0.686, 0.168, 0, 0,
    0.272, 0.534, 0.131, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    if (!context.dress.isPaper) return const SizedBox.shrink();
    final skin = context.skin;
    final parts = skin.parts;
    final light = OneLight.maybeOf(context);
    final elevation = context.ground.elevation.card;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Transform.rotate(
          angle: turn,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: parts.loserPaper,
              shadows: light == null
                  ? elevation.boxShadowsLeaning(PaperLight.of(context))
                  : paperShadows(light, rect, elevation),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(skin.shape.radiusTiny),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: SizedBox.fromSize(
                size: Size(size.width - 4, size.height - 4),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(skin.shape.radiusTiny),
                  child: ColorFiltered(
                    colorFilter: _sepia,
                    child: ArtPicture(
                      context.roleArt(role),
                      focus: BoardCard.portraitFocus,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The ground under the board's foot: the cobbles, with a torn lip along the
/// top edge and a soft shadow thrown up onto the board. [height] is the
/// whole of it, lip included. Its top is the edge a lantern on it hangs from
/// ([LanternEdge]).
class BoardFoot extends StatelessWidget {
  const BoardFoot({super.key, required this.height});

  final double height;

  static const lipDepth = 7.0;
  static const lipStep = 16.0;
  static const seed = 41;

  @override
  Widget build(BuildContext context) {
    if (!context.dress.isPaper) {
      return LanternEdge(child: SizedBox(height: height));
    }
    final skin = context.skin;
    final parts = skin.parts;
    const shape = DeckleBorder(
      seed: seed,
      depth: lipDepth,
      step: lipStep,
      torn: true,
    );
    return IgnorePointer(
      child: ExcludeSemantics(
        child: LanternEdge(
          child: SizedBox(
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: TornPaper(
                    shape: shape,
                    color: context.ground.ground,
                    shadows: _castUp(
                      3,
                      parts.boardShade.withValues(alpha: 0.55),
                      blur: 10,
                    ),
                  ),
                ),
                DeckleClip(
                  shape: shape,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ArtPicture(
                        skin.art.end.piece(EndPiece.cobbles),
                        focus: Alignment.topCenter,
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              parts.boardShade.withValues(alpha: 0.45),
                              parts.boardShade.withValues(alpha: 0.2),
                            ],
                          ),
                        ),
                      ),
                    ],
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
