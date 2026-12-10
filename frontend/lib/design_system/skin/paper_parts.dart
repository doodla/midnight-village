import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/painting.dart';

import 'ground.dart';
import 'skin_tilt.dart';

/// The paper parts' sizes, angles and edges.
///
/// The parts a dressed screen is made of (pins, banners, the plaque, torn
/// cards), so no part and no screen carries a number of its own. Only a screen dressed up draws them (`Dress.paper`).
@immutable
class PaperParts {
  const PaperParts({
    this.pinSize = 9,
    this.pinCardSize = 11,
    this.pinInkAlpha = 0.8,
    this.pinShadow = const Color(0x73000000),
    this.pinDrop = const Offset(3.5, 2.5),
    this.deckleDepth = 2.4,
    this.deckleStep = 6,
    this.pinnedDepth = 3.2,
    this.pinnedStep = 8,
    this.bannerAngle = -0.012,
    this.bannerDepth = 4.5,
    this.bannerStep = 13,
    this.clockCandle = 28,
    this.plaqueDepth = 3.4,
    this.plaqueStep = 7,
    this.markScale = 1.4,
    this.backingBleed = const Offset(8, 7),
    this.backingAlpha = 0.9,
    this.fanAngle = 0.12,
    this.fanScale = 1.1,
    this.tokenInset = 0.055,
    this.discDepth = 1.3,
    this.discStep = 5,
    this.waxDepth = 2.2,
    this.waxStep = 6,
    this.lockedWell = 0.9,
    this.lockedDark = 0.72,
    this.lockedLift = 0.35,
    this.lockedShadow = 0.5,
    this.villageTag = const Color(0xFF203660),
    this.tannerTag = const Color(0xFF523714),
    this.werewolfTag = const Color(0xFF6E1D18),
    this.onTeamTag = const Color(0xFFE9E2D0),
    this.againStamp = const Color(0xFF24492F),
    this.goneStamp = const Color(0xFF4B2B57),
    this.doneWax = const Color(0xFF2A7A42),
    this.doneRelief = 2.2,
    this.sealSquash = 0.8,
    this.gonePaper = const Color(0xFF9D978A),
    this.cardRim = const Color(0xFF080A1A),
    this.outSaturation = 0.15,
    this.holdBand = 0.07,
    this.holdBandLeast = 3,
    this.holdBandGap = 2,
    this.holdDrop = 2,
    this.holdArcAlpha = 0.5,
    this.lanternCast = const Offset(0.07, 0.09),
    this.lanternHalo = 1.25,
    this.lanternHaloAlpha = 0.34,
    this.sealSize = 30,
    this.sealHang = 12,
    this.boardShade = const Color(0xFF000000),
    this.lanternGlowAlpha = 0.5,
    this.foldShade = 0.18,
    this.flapLight = 0.12,
    this.nightSky = const [
      Color(0xFF12152A),
      Color(0xFF14172F),
      Color(0xFF171934),
      Color(0xFF1B1D3D),
      Color(0xFF202146),
      Color(0xFF24244B),
    ],
    this.dawnSky = const [
      Color(0xFF70606A),
      Color(0xFFB2A5A4),
      Color(0xFFD2C3BA),
      Color(0xFFDDCEC3),
      Color(0xFFD8CAC0),
      Color(0xFFC8B9B3),
    ],
    this.sunGlow = const Color(0x66F2C27A),
    this.sunGlowReach = 1.5,
    this.sunShadow = const Color(0x552A2030),
    this.sunCast = const Offset(0.025, 0.035),
    this.squarePortraitFew = 84,
    this.squarePortraitMany = 64,
    this.squarePortraitLeast = 48,
    this.squarePortraitStep = 2,
    this.squareSpareAbove = 0.4,
    this.squareButtonWidest = 264,
    this.squareLeastBody = 380,
    this.squareLeastBoard = 260,
    this.lookLeastCard = 385,
    this.railFace = 28,
    this.railRim = 2.5,
    this.railMoon = 16,
    this.railMoonBite = 0.82,
    this.railMoonBiteAt = const Offset(0.42, -0.26),
    this.railSun = 20,
    this.railRays = 10,
    this.railRayShare = 0.38,
    this.railThread = 1.3,
    this.railThreadAlpha = 0.5,
    this.railHalo = 2,
    this.railSunPaper = const Color(0xFFE8C98A),
    this.storySlipWidest = 360,
    this.storySceneShare = 1.4,
    this.storyLookSag = 8,
    this.linkWidth = 4,
    this.linkHead = 16,
    this.linkDot = 5.6,
    this.linkDash = 12,
    this.linkGap = 7,
    this.winnerPaper = const Color(0xFFF4E8CB),
    this.loserPaper = const Color(0xFFC9C0AA),
    this.nightPaper = const Color(0xFFCFD2E2),
    this.werewolfWonPaper = const Color(0xFF9A2C25),
    this.werewolfLostPaper = const Color(0xFF7B231E),
    this.boardFelt = const Color(0xFF20234A),
    this.boardFeltNight = const Color(0xFF191B3A),
    this.poolColor = const Color(0xFFFFB860),
    this.poolAlpha = 0.25,
    this.poolPull = 0.25,
    this.vignetteLantern = 0.6,
    this.vignetteEdge = 0.32,
    this.loserKeep = 0.55,
    this.loserDark = 0.78,
    this.duskTint = const [
      Color(0xD12C2460),
      Color(0x80965C8C),
      Color(0x73E88C70),
      Color(0x80FABE82),
      Color(0x80FCD6A5),
    ],
    this.duskStops = const [0, 0.1, 0.2, 0.34, 1],
    this.duskReach = 300,
    this.nightMoonWidth = 40,
    this.nightMoonAt = const Offset(72, 4),
    this.nightFeltReach = 1.6,
    this.title = TitleParts.standard,
  });

  /// The standard parts (the dressed skin's).
  static const standard = PaperParts();

  /// A pin through paper: its size on a scrap or a banner, and on a pinned
  /// card; how dark its ink is; its own hard shadow and how far it drops
  /// (sideways per unit of the screen's light lean, and down).
  final double pinSize;
  final double pinCardSize;
  final double pinInkAlpha;
  final Color pinShadow;
  final Offset pinDrop;

  /// A torn edge: how far it steps in and the length of one nibble, for a
  /// card, a card pinned up, and a banner (a rougher tear).
  final double deckleDepth;
  final double deckleStep;
  final double pinnedDepth;
  final double pinnedStep;
  final double bannerAngle;
  final double bannerDepth;
  final double bannerStep;

  /// The clock banner's candle, flame to foot: between the number's cap
  /// height and its line, as tall as its width (the wax's) still fits in the
  /// banner's right padding inside the torn edge. Art: the same at every
  /// text size.
  final double clockCandle;

  /// The plaque (the primary button's amber paper): its torn edge.
  final double plaqueDepth;
  final double plaqueStep;

  /// The done mark's size, of the label's.
  final double markScale;

  /// A backing behind words over the village (`TextBacking`): how far it
  /// reaches past them (sideways, up and down) and how solid it is.
  final Offset backingBleed;
  final double backingAlpha;

  /// A fan of cards: how far the outermost is turned (radians) and how much
  /// larger each card is drawn.
  final double fanAngle;
  final double fanScale;

  /// How much of a token's printed rim a dressed token leaves outside its
  /// paper disc, of the picture's width.
  final double tokenInset;

  /// A cut disc's rim: how far it steps in and the length of one nibble.
  final double discDepth;
  final double discStep;

  /// A drop of wax's edge (a count): rounder and more uneven than a cut disc.
  final double waxDepth;
  final double waxStep;

  /// An unlit progress dot: the ground's ink laid half-way into the ground,
  /// so it keeps 3:1 against it.
  Color pipUnlit(Ground ground) => Color.lerp(ground.ground, ground.text, 0.5)!;

  /// A locked piece (a button that cannot act yet) is the QUIETEST form of
  /// button, never the brightest: dark indigo paper, [lockedWell] of the way
  /// from the ground to the ground's panel (so it stands off the ground by
  /// 1.25:1 and lies lower than a chip), no amber and no bone, its words the
  /// ground's own text (4.5:1 or more), barely lifted: its lift is
  /// [lockedLift] of a scrap's and it casts [lockedShadow] of a scrap's ink.
  /// `paper_rules_test.dart` ("locked") holds it lower than every live button
  /// form in luminance and in shadow.
  final double lockedWell;

  /// On a light ground: how far the paper is laid from the ground toward its
  /// ink, so a locked piece is still the darkest button there.
  final double lockedDark;
  final double lockedLift;
  final double lockedShadow;

  /// A team's tag, the same on every surface and ground (a tag is paper of
  /// its own colour, never the ground's): the Village's slate blue, the
  /// Tanner's umber, the Werewolf team's red; words in [onTeamTag].
  final Color villageTag;
  final Color tannerTag;
  final Color werewolfTag;
  final Color onTeamTag;

  /// The inks of the end board's two stamps on a card, each its own and
  /// neither a team's: a deep green for "Go again" (and the Play again it
  /// was marked with), a plum for "Left the game" (grey would read as dead);
  /// their words in the paper's bone.
  final Color againStamp;
  final Color goneStamp;

  /// The wax a player's tag is sealed with once they are done with a stage
  /// (04, 08, 09): a green of [againStamp]'s family, lighter and fuller, so
  /// done reads as good and stands off the board, never red (red says
  /// something is wrong). The mean of the wax, its shading kept (`WaxSeal`)
  /// and deepened by [doneRelief] so its rim catches the light and the
  /// sigil pressed in the middle reads in bone (about 5:1).
  final Color doneWax;
  final double doneRelief;

  /// How far a name tag squashes as it folds into its seal (`NameTag`): its
  /// height at the fold's middle, as a share of its own.
  final double sealSquash;

  /// The paper of a player who left while the table waited (a name tag, a
  /// vote slip): bone gone to ash, its edge torn, the name kept in the
  /// paper's ink (6:1 on it). Torn and grey is gone; a seal is done.
  final Color gonePaper;

  /// The paper a face-down card's navy layer lies on: a darker indigo, never
  /// red (red is the Werewolf team's, on its tag, rows and markers, and
  /// nowhere else; `paper_red_test.dart`).
  final Color cardRim;

  /// The hold disc's amber arc: its band's share of the disc (at least
  /// [holdBandLeast] px), the gap between band and disc, and the ink of its
  /// shadow (the drop is two px a unit of the light's lean, and two down).
  final double holdBand;
  final double holdBandLeast;
  final double holdBandGap;
  final double holdDrop;
  final double holdArcAlpha;

  /// The paper lantern's shadow (of its width, sideways and down), the glow
  /// round it (its radius in widths) and how bright that is at most.
  final Offset lanternCast;
  final double lanternHalo;
  final double lanternHaloAlpha;

  /// A card OUT of the deck keeps this share of its colour (a colour matrix).
  final double outSaturation;

  /// A colour filter that keeps [keep] of every colour (1 all, 0 grey).
  ColorFilter desaturate(double keep) {
    final inv = 1 - keep;
    final r = 0.2126 * inv, g = 0.7152 * inv, b = 0.0722 * inv;
    return ColorFilter.matrix([
      r + keep, g, b, 0, 0, //
      r, g + keep, b, 0, 0, //
      r, g, b + keep, 0, 0, //
      0, 0, 0, 1, 0,
    ]);
  }

  /// The wax seal a picked chip wears: its size, and how far it hangs over the
  /// chip's corner.
  final double sealSize;
  final double sealHang;

  /// The black a piece far from the light is darkened with (the end board's
  /// `OneLight.dimFilter`), and the lantern's glow at its centre.
  final Color boardShade;
  final double lanternGlowAlpha;

  /// 08's sealed note: the fold's shade under its flap (toward the paper's
  /// ink) and the flap a hair lighter (toward the ground's light), as shares.
  final double foldShade;
  final double flapLight;

  /// The sky of a turn of it (`SkyStage`), top to bottom, the same number
  /// of colours at night and at day: each moves from one to the other, at
  /// the dawn the bottom's first, at the nightfall the top's.
  final List<Color> nightSky;
  final List<Color> dawnSky;

  /// The climbing sun's warm glow at its centre, painted out to this many
  /// times its disc; and its paper shadow, cast by this share of its box.
  final Color sunGlow;
  final double sunGlowReach;
  final Color sunShadow;
  final Offset sunCast;

  /// 08's deck portraits: the widest, with six roles or fewer and with more;
  /// the least that still reads as a face (below it the cards become
  /// name-only, before the board scrolls); and the step they shrink by.
  final double squarePortraitFew;
  final double squarePortraitMany;
  final double squarePortraitLeast;
  final double squarePortraitStep;

  /// 08's spare height: the share above the deck (the rest is below it,
  /// over the players' tags).
  final double squareSpareAbove;

  /// 08's one button's widest, on the cobbles, and the least height a
  /// board with no cobbles of its own (08's and 09's wait) is given before
  /// the band and body scroll together.
  final double squareButtonWidest;
  final double squareLeastBody;

  /// 08's and 09's board over its cobbles (`ScreenFrame.foot`, never
  /// scrolled) at the least: where the band leaves it less, the band and
  /// board scroll together rather than squeeze the deck or the vote's rows
  /// away: [squareLeastBody] with the cobbles' height taken off.
  final double squareLeastBoard;

  /// 04's card on the narrowest phone (360 wide) at the least its held
  /// face sets every role's words at the reading floor: where the tags
  /// at full under it would leave less, they are drawn small
  /// (`TagShelf.leastLook`). The card is never scrolled; past that it
  /// gives way.
  final double lookLeastCard;

  /// 08's night order (`NightRail`): a role's disc at its widest (it only
  /// shrinks, never grows with the text), the paper rim round its face, the
  /// moon (the bite cut out of its disc: its radius and where its centre is,
  /// of the moon's radius) and the sun (its rays, and their share of its
  /// radius), the thread through them and how much of it shows, the room
  /// between "your" disc and its outline, and the sun's paper (dawn, never
  /// the amber).
  final double railFace;
  final double railRim;
  final double railMoon;
  final double railMoonBite;
  final Offset railMoonBiteAt;
  final double railSun;
  final int railRays;
  final double railRayShare;
  final double railThread;
  final double railThreadAlpha;
  final double railHalo;
  final Color railSunPaper;

  /// 08's picture story: the slip's sentence is set at most this wide, the
  /// sleeping village is this many portrait widths tall, and a look across
  /// a row sags this far.
  final double storySlipWidest;
  final double storySceneShare;
  final double storyLookSag;

  /// The end board's "What happened" links (`CardLink`), read at arm's
  /// length across a whole board: the thread's width, a head's length and
  /// width, a dot's radius, and a look's dash and gap.
  final double linkWidth;
  final double linkHead;
  final double linkDot;
  final double linkDash;
  final double linkGap;

  /// The end board's card papers: a winner lit, a loser dull, the Werewolf
  /// team's red (won, lost) and the cool paper of the replayed night. Ink on
  /// the red ones is [onTeamTag].
  final Color winnerPaper;
  final Color loserPaper;
  final Color nightPaper;
  final Color werewolfWonPaper;
  final Color werewolfLostPaper;

  /// The felt the cards are pinned to, by day and by the replayed night.
  final Color boardFelt;
  final Color boardFeltNight;

  /// The lantern's warm pool on the living winners: its colour, its strength,
  /// and how far it is pulled toward the lantern; the two darkenings (round
  /// the lantern, at the edges).
  final Color poolColor;
  final double poolAlpha;
  final double poolPull;
  final double vignetteLantern;
  final double vignetteEdge;

  /// The end board's sky at dawn: the dusk laid over the sky plate (under
  /// the gallows and the roofs), top to bottom, at [duskStops] of
  /// [duskReach] points; so the banner is the bright thing in the sky.
  final List<Color> duskTint;
  final List<double> duskStops;
  final double duskReach;

  /// The end board's night (What happened): how wide the moon is in the
  /// sky, and how far its cool light reaches across the felt from the top
  /// left (a radial gradient's radius, in shares of the board).
  final double nightMoonWidth;

  /// Where the moon's top left is in the sky: clear of the chimneys and the
  /// lantern, up at the left.
  final Offset nightMoonAt;
  final double nightFeltReach;

  /// A loser's portrait: how much of its colour it keeps, and how dark it is.
  final double loserKeep;
  final double loserDark;

  /// The game's name cut from paper on 01 (`CutTitle`).
  final TitleParts title;
}

/// The cut title's values (`CutTitle`, the game's name on 01): letters cut
/// from bone paper, each set down by hand. The title is art with words for a
/// label, so its size is the skin's [scale] of the hero title role, kept
/// whatever the phone's text size, never a type role of its own.
@immutable
class TitleParts {
  const TitleParts({
    this.scale = 1.5,
    this.track = 0.04,
    this.turn = 1.5 * SkinTilt.degree,
    this.nudge = 1.5,
    this.seed = 23,
    this.lead = 1.22,
    this.edge = 2,
    this.least = 0.3,
    this.shadow = const TitleShadow(),
  });

  static const standard = TitleParts();

  /// The letters' size, of the hero title role's.
  final double scale;

  /// The room between letters, of their size: each is a piece of its own.
  final double track;

  /// The most a letter is turned (radians) and nudged off its baseline.
  final double turn;
  final double nudge;

  /// Where the hand's jitter starts: fixed, so every phone and every frame
  /// draws the same title.
  final int seed;

  /// From one line's top to the next, of the letters' size.
  final double lead;

  /// The cut side's thickness under each letter, at full size.
  final double edge;

  /// The smallest share of its size the title is set at to give way to what
  /// stands under it (a short phone, large text, the keyboard).
  final double least;

  final TitleShadow shadow;

  /// The hand's jitter for letters 0 to [count]: each one's turn (radians)
  /// and its nudge off the baseline, from [seed] by a generator that gives
  /// the same numbers on every platform (whole numbers under 2^53).
  List<(double, double)> jitter(int count) {
    var x = seed % _modulus;
    if (x <= 0) x += _modulus - 1;
    double next() {
      x = (x * 16807) % _modulus;
      return x / _modulus * 2 - 1;
    }

    // A small seed's first numbers lie near one end: let it run in first.
    for (var i = 0; i < _runIn; i++) {
      next();
    }
    return [for (var i = 0; i < count; i++) (next() * turn, next() * nudge)];
  }

  static const _modulus = 2147483647;
  static const _runIn = 4;
}

/// The cut title's shadow (`CutTitle`): stronger than `PaperShadow`, so bone
/// letters read on the dark ground. A contact copy and [castSteps] stepped
/// cast copies of the letters, flat, moved and never grown, leaning
/// down-right by [lean] of their fall (the mock the owner picked).
@immutable
class TitleShadow {
  const TitleShadow({
    this.drop = 4.5,
    this.contactAlpha = 0.8,
    this.contactReach = 0.25,
    this.castSteps = 4,
    this.castAlpha = 0.22,
    this.lean = 0.6,
  });

  /// How far the letters lie above the scene, at their full size.
  final double drop;
  final double contactAlpha;
  final double contactReach;
  final int castSteps;
  final double castAlpha;
  final double lean;

  /// The copies for letters drawn at [scale] of their full size, outermost
  /// first: where each lies and its alpha.
  List<(Offset, double)> copies(double scale) {
    final d = drop * scale;
    final contact = 0.5 * scale + d * contactReach;
    return [
      for (var k = castSteps; k >= 1; k--)
        (Offset(lean * d * k / castSteps, d * k / castSteps), castAlpha),
      (Offset(lean * contact, contact), contactAlpha),
    ];
  }

  /// How far the shadow reaches past the letters, right and down, at [scale].
  Offset reach(double scale) => copies(scale).fold(
    Offset.zero,
    (most, c) => Offset(math.max(most.dx, c.$1.dx), math.max(most.dy, c.$1.dy)),
  );
}
