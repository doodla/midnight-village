import 'package:flutter/widgets.dart';

/// Spacing: the gaps and margins of the mocks, the same in every skin (a skin
/// may change art, colours, type and shape, never where things sit; design
/// brief section 2). Read it as `Space.md`, with no skin in reach.
///
/// The mocks' odd gaps snap to the nearest step: 5 to [xs], 7 to [sm], 22 and
/// 26 to [xl], 30 to [screenBottom].
abstract final class Space {
  /// Between a label and the value under it (a pace tile).
  static const hairline = 2.0;
  static const xxs = 4.0;
  static const xs = 6.0;
  static const sm = 8.0;
  static const smPlus = 10.0;
  static const md = 12.0;
  static const mdPlus = 14.0;
  static const lg = 16.0;
  static const lgPlus = 18.0;
  static const xl = 24.0;
  static const xxl = 32.0;

  /// Left and right margin of a screen.
  static const gutter = 24.0;

  /// Above the first thing on a screen with no top picture or band.
  static const screenTop = 40.0;

  /// Below the pinned actions.
  static const screenBottom = 28.0;
}

/// The reading floor (first-time play spec, copy rule 7, as the owner's type
/// choice of 23 November 2026 set it): the smallest a player's words are drawn
/// at text scale 1.0, after any shrinking to fit. The screen gallery holds
/// every player screen to it.
abstract final class ReadingFloor {
  /// Anything a player reads to act or to know who is who: body, buttons and
  /// names.
  static const act = 14.0;

  /// Small labels: captions, tags, badges.
  static const caption = 12.0;
}

/// Fixed sizes of things that are not text, the same in every skin.
abstract final class Sizes {
  /// A QR code's side: never under [qrScannable] (a phone held across the
  /// table still reads it), at most [qrLargest].
  static const qrScannable = 160.0;
  static const qrLargest = 220.0;

  /// The scanner's window (01b), at most this wide and always square.
  static const viewfinderLargest = 320.0;

  /// The least room for 02's code beside its QR code; with less, they stack.
  static const joinCodeBeside = 100.0;

  /// 02's setup panel: the least width its chip, talk, sound switch and Edit
  /// share one line in, at normal text; narrower, the talk has its own line.
  static const setupLine = 210.0;

  /// Players at a table still about getting the others in (02 large).
  static const nearlyEmptyTable = 2;

  /// From this many at the table, 02's rows go two to a line where each
  /// half is at least [playerColumn] wide.
  static const twoUpPlayers = 5;
  static const playerColumn = 150.0;

  /// A role card in the deck builder's grid, width over height: the
  /// portrait and its name under it (S03).
  static const roleGridCell = 0.66;

  /// The smallest a control is to touch, both ways (the reading floor's 44:
  /// a stepper's glyphs).
  static const touch = 44.0;

  /// What a finger takes, both ways (the sweep's 48: a grid card's minus).
  static const finger = 48.0;

  /// A glyph inside a round control, as a share of its disc (the grid card's
  /// minus, a stepper's minus and plus).
  static const glyphInDisc = 0.6;

  /// A seat at a table set for a number, drawn as a circle: taken, filled;
  /// empty, its outline (02, 03).
  static const seat = 18.0;

  /// The least a deck strip's thumbnail shrinks to, as a share of its size,
  /// before the strip takes a second line (02).
  static const thumbLeast = 0.6;

  /// A card's slot in 03's count, the players' and the centre's.
  static const deckSlot = Size(12, 16);

  /// The one lantern of a wait (`HangingLantern`): its body's width, and
  /// the cord it hangs on below the edge it comes from.
  static const hangLantern = 30.0;
  static const hangCord = 28.0;

  /// The least a hanging lantern is, and the width of the screen's own
  /// (`ScreenLantern`): one of the family, not a speck.
  static const hangLanternLeast = 18.0;

  /// How far the eye is from the screen, for a part of it turning on its
  /// hinge (`PartedScreen`): its far edge is drawn smaller.
  static const eye = 800.0;
}

/// How long things take to move: the same in every skin.
abstract final class Motion {
  /// A button going down or coming back up.
  static const press = Duration(milliseconds: 90);

  /// Small state changes: a pick, a ring, a count.
  static const quick = Duration(milliseconds: 160);

  /// A part of the screen arriving or leaving.
  static const settle = Duration(milliseconds: 260);

  /// A card carried from one screen to its place on the next (04's card to
  /// "You" on the night board, `CardFlight`), on [curve].
  static const carry = Duration(milliseconds: 450);

  /// A card turning over.
  static const reveal = Duration(milliseconds: 400);

  /// Between one row and the next arriving in a list that lands (the
  /// count's votes, the night's lines on 11).
  static const stagger = Duration(milliseconds: 150);

  /// A beat held before the moment a screen is about (the count's cards
  /// turning). A tap skips it; nothing waits on it.
  static const beat = Duration(milliseconds: 1200);

  /// A larger arrival on the end board: the night's story opening, and the
  /// reveal's banner coming down.
  static const scene = Duration(milliseconds: 500);

  /// The dawn (the night to the talk): the moon sets, the sky turns to day,
  /// the sun rises and rests behind the talk's board. It never waits for the
  /// talk's data, and a touch ends it.
  static const dawn = Duration(milliseconds: _dawn);
  static const _dawn = 2200;

  /// The dawn's sky, each a stretch of [dawn]: the moon sets in clear sky
  /// once the night has folded; the sky turns to day as it goes; the sun
  /// rises alone over the roofs and rests where the talk's board will stand
  /// over it, gone once it is covered ([sunCovered]). The discs ease in and
  /// out along their arcs ([arc]).
  static const moonSets = Interval(350 / _dawn, 900 / _dawn, curve: arc);
  static const dayBreaks = Interval(
    850 / _dawn,
    1200 / _dawn,
    curve: turnOfSky,
  );
  static const sunRises = Interval(950 / _dawn, 1650 / _dawn, curve: arc);
  static const sunCovered = (_boardFrom + _boardFor) / _dawn;
  static const arc = Curves.easeInOutSine;

  /// The nightfall (the deal to the card): the table's evening ebbs to
  /// night, the moon rises and rests behind the card. It never waits for the
  /// card's data, and a touch ends it.
  static const nightfall = Duration(milliseconds: _nightfall);
  static const _nightfall = 2200;

  /// The friends' windows on the hill, one after another in seat order: going
  /// dark over [windowsDark] of the [nightfall], alight again over
  /// [windowsLight] of the [dawn], in the dark, before
  /// [dayBreaks]; each turning for [windowTurns].
  static const windowsDark = Interval(250 / _nightfall, 1250 / _nightfall);
  static const windowsLight = Interval(300 / _dawn, 750 / _dawn);
  static const windowTurns = Duration(milliseconds: 120);

  /// The friends' houses, dark by now, going out as 04's waiting frame stands
  /// up with its own village, so two villages never stand at once: a stretch
  /// of the [nightfall] from [nightStand].
  static const housesGo = Interval(
    _nightFrom / _nightfall,
    (_nightFrom + 120) / _nightfall,
  );

  /// The nightfall's sky, each a stretch of [nightfall]: the table's last
  /// light drains down behind the roofs ([lightEbbs]) as the sky deepens to
  /// night, its top first ([nightComes]); the moon rises alone from behind
  /// the roofs once the table has folded, slow out of them and easing into
  /// its rest where the card will stand over it ([moonRises]), gone once it
  /// is covered ([moonCovered]). With nothing standing over its rest (the
  /// night board, 04's waiting frame) it goes straight on from there to the
  /// screen's own moon ([moonHome]).
  static const lightEbbs = Interval(
    200 / _nightfall,
    1500 / _nightfall,
    curve: Curves.easeInSine,
  );
  static const nightComes = Interval(
    250 / _nightfall,
    1300 / _nightfall,
    curve: turnOfSky,
  );
  static const moonRises = Interval(
    250 / _nightfall,
    _moonRests / _nightfall,
    curve: Curves.ease,
  );
  static const _moonRests = 1480;
  static const moonHome = Interval(
    _moonRests / _nightfall,
    1750 / _nightfall,
    curve: arc,
  );
  static const moonCovered = (_nightFrom + _boardFor) / _nightfall;

  /// The card stands from here as one piece over [boardStand], in front of
  /// the resting moon; the screen's other parts stand from [nightParts], its
  /// header from [nightHeader]; each over [cardStand].
  static const nightStand = Duration(milliseconds: _nightFrom);
  static const _nightFrom = 1500;
  static const nightParts = Duration(milliseconds: _nightParts);
  static const _nightParts = 1750;
  static const nightHeader = Duration(milliseconds: _nightHeader);
  static const _nightHeader = 1900;

  /// A held screen's data landing on its waiting frame (04, 09, 10): its
  /// card or board stands from the frame it lands on, as the wait folds
  /// away; then the nightfall's own stand from its start: the other parts
  /// from [landParts], the header from [landHeader], the ground last from
  /// [landGround].
  static const landParts = Duration(milliseconds: _nightParts - _nightFrom);
  static const landHeader = Duration(milliseconds: _nightHeader - _nightFrom);
  static const landGround = Duration(milliseconds: _groundIn - _nightFrom);

  /// The vote opening (the talk to the vote): the day goes on, the sun steps
  /// a short way along its arc and rests where the vote's board stands over
  /// it. A touch ends it.
  static const voteOpens = Duration(milliseconds: _voteOpens);
  static const _voteOpens = 2000;

  /// The vote's sun, a stretch of [voteOpens], gone once the board covers it
  /// ([voteSunCovered]). The board stands from [voteStand] over [boardStand],
  /// its rows from [voteRows], its header from [voteHeader]; each over
  /// [cardStand]. Its ground comes in from [voteGround].
  static const sunSteps = Interval(
    150 / _voteOpens,
    1450 / _voteOpens,
    curve: arc,
  );
  static const voteStand = Duration(milliseconds: _voteFrom);
  static const _voteFrom = 1250;
  static const voteRows = Duration(milliseconds: 1500);
  static const voteHeader = Duration(milliseconds: 1650);
  static const voteSunCovered = (_voteFrom + _boardFor) / _voteOpens;
  static const voteGround = Duration(milliseconds: 1830);

  /// The vote ending (the vote to the end board): the sun sets behind the
  /// roofs and the sky reddens to dusk; then the village draws back into the
  /// band over the end board as it stands. A touch ends it.
  static const voteEnds = Duration(milliseconds: _voteEnds);
  static const _voteEnds = 2000;

  /// The vote's end, each a stretch of [voteEnds]: the sun sets ([sunSets]),
  /// the sky reddens ([duskComes]) and the birds come ([birdsCome]); the
  /// village goes to its place over the board ([duskHome]). Once it is home
  /// the end board's own band takes over, drawn the same, and the gallows,
  /// which only the band has, fade in on the skyline ([gallowsStand]). The
  /// board stands from [endStand] over [boardStand], its header from
  /// [endHeader] over [cardStand]; its ground comes in from [endGround] to
  /// the end, slow enough that a waiting frame, all ground under the band,
  /// darkens without a step.
  static const sunSets = Interval(
    250 / _voteEnds,
    1100 / _voteEnds,
    curve: Curves.easeInSine,
  );
  static const duskComes = Interval(
    250 / _voteEnds,
    1400 / _voteEnds,
    curve: turnOfSky,
  );
  static const birdsCome = Interval(
    600 / _voteEnds,
    1300 / _voteEnds,
    curve: turnOfSky,
  );
  static const duskHome = Interval(
    1200 / _voteEnds,
    _homeAt / _voteEnds,
    curve: arc,
  );
  static const _homeAt = 1800;
  static const gallowsStand = Interval(_homeAt / _voteEnds, 1);
  static const endStand = Duration(milliseconds: 1250);
  static const endHeader = Duration(milliseconds: 1650);
  static const endGround = Duration(milliseconds: _endGround);
  static const _endGround = 1600;
  static const endGroundFor = Duration(milliseconds: _voteEnds - _endGround);

  /// Play again (the end board to the table): the friends' windows light on
  /// the hill in the table's evening, one after another ([windowsHome],
  /// each in [windowComesHome]), as the board goes flat; the table's button
  /// stands up once the last one is all but flat ([homeFoot]); the table stands up in front of them ([homeStand], each
  /// part over [homeStands]) as its ground comes in, and both rest at the end;
  /// the hill's houses go behind them ([homesGo]). A touch ends it.
  static const playAgain = Duration(milliseconds: _playAgain);
  static const _playAgain = 600;
  static const windowsHome = Interval(165 / _playAgain, 310 / _playAgain);
  static const windowComesHome = Duration(milliseconds: 60);
  static const homesGo = Interval(400 / _playAgain, 480 / _playAgain);
  static const homeFoot = Duration(milliseconds: 180);
  static const homeFootFor = Duration(milliseconds: 60);
  static const _homeStand = 360;
  static const homeStand = Duration(milliseconds: _homeStand);
  static const homeWithin = Duration(milliseconds: 40);
  static const homeStands = Duration(milliseconds: 200);
  static const homeGroundFor = Duration(milliseconds: _playAgain - _homeStand);

  /// A part of a screen folding down flat where it stands ([fall]), each
  /// [foldStagger] after the one above it; or standing up where it will
  /// sit ([stand]), the parts that stand together within [standWithin].
  static const fold = Duration(milliseconds: 200);
  static const foldStagger = Duration(milliseconds: 30);
  static const standWithin = Duration(milliseconds: 100);

  /// A part both screens have (the foot) goes from the leaving one's outline
  /// to the arriving one's in this long, on [climb], the arriving one fading
  /// in over it: the two are seen as one. Its words go in [wordsTurn] and
  /// the new ones come in as long after.
  static const reshape = Duration(milliseconds: 100);
  static const wordsTurn = Duration(milliseconds: 40);

  /// How long a new screen's foot takes no press (`FootGuard`): a hand on its
  /// way to the last screen's button needs this long to see it has gone.
  /// Nothing waits for it.
  static const footWakes = Duration(milliseconds: 500);

  /// The talk's board stands from here as one piece over [boardStand], in
  /// front of the resting sun; its cards stand on it from [dawnCards], its
  /// header from [dawnHeader]; each over [cardStand].
  static const dawnStand = Duration(milliseconds: _boardFrom);
  static const boardStand = Duration(milliseconds: _boardFor);
  static const _boardFrom = 1500;
  static const _boardFor = 350;
  static const dawnCards = Duration(milliseconds: 1750);
  static const dawnHeader = Duration(milliseconds: 1900);
  static const cardStand = Duration(milliseconds: 250);

  /// A screen's ground (all it does not mark as parts) fading while its
  /// parts tip; the arriving one's comes in from [groundIn], once its board
  /// and header are upright, over [groundArrives], ending with the dawn or
  /// the nightfall.
  static const groundFade = Duration(milliseconds: 220);
  static const groundIn = Duration(milliseconds: _groundIn);
  static const _groundIn = 2030;
  static const groundArrives = Duration(milliseconds: 170);

  /// A wait's lantern (`Waiting`) comes down after this: an answer that
  /// arrives sooner shows no lantern at all, so a quick load never flashes
  /// one. It delays the lantern only, never what is loading.
  static const signAfter = Duration(milliseconds: 300);

  /// One swing of a lit lantern there and back (`HangingLantern`), while
  /// something is on its way.
  static const swing = Duration(milliseconds: 1700);

  /// The one curl of smoke from a lantern that goes out, rising once.
  static const smoke = Duration(milliseconds: 1300);

  /// One breath of the light inside a pressed button while its tap is on
  /// its way (`BusyGlow`).
  static const breath = Duration(milliseconds: 1200);

  /// The night's sheep over its gap (`CountingSheep`), each a stretch of
  /// [sheepJump]: down in its legs ([sheepGathers]), through the air
  /// ([sheepOver]) and the give as it lands ([sheepLands]). For [sheepNear]
  /// after it a tap on the sheep is the sheep's; nothing waits for either.
  static const sheepJump = Duration(milliseconds: 640);
  static const sheepGathers = Interval(0, 0.2, curve: curve);
  static const sheepOver = Interval(0.2, 0.7);
  static const sheepLands = Interval(0.7, 1);
  static const sheepNear = Duration(seconds: 1);

  static const curve = Curves.easeOutCubic;

  /// A stamp coming down: a short move that overshoots its rest by under a
  /// tenth and settles (the vote's seal; a press coming back up, `Pressable`).
  /// Used over [quick]; nothing else bounces but a part standing up
  /// ([stand]).
  static const land = Curves.easeOutBack;

  /// A part of a screen folding down flat: slow to tip, then gone ([fold]).
  static const fall = Curves.easeInCubic;

  /// A part of a screen standing up: a little taller than it is and back,
  /// under a twentieth.
  static const stand = StandBack(1.1);

  /// A paper piece landing where it sits at the dawn or the nightfall (the
  /// board or the card, the foot's outline), quick then easing; and the
  /// sky's turn, its colours moving evenly, never in one frame's jump.
  static const climb = Curves.easeOutCubic;
  static const turnOfSky = Curves.easeInOutSine;

  /// One round of something that idles (`Ambient`): a lantern's breath, a
  /// window's glow; and the curve that breathes it, slow at both ends.
  static const ambient = Duration(seconds: 4);
  static const breathe = Curves.easeInOutSine;

  /// The village that lies on its side while the phone does, each a stretch
  /// of [ambient]: gone from where it stood ([villageGoes]) it lies on its
  /// side ([villageLies]) and turns up ([villageTurns]), to rest standing for
  /// [restLeast] or more.
  static const villageGoes = Interval(0, 0.06);
  static const villageLies = Interval(0.06, 0.12);
  static const villageTurns = Interval(0.25, 0.55, curve: arc);

  /// How long something that idles rests, still, between one burst and the
  /// next (`Ambient`): a length in this range, the same on every phone. A
  /// screen at rest draws nothing for most of its time.
  static const restLeast = Duration(seconds: 8);
  static const restMost = Duration(seconds: 16);

  /// [duration], or no time at all when the phone asks for reduced motion
  /// (the shell and the scene switcher read it here; a motion that checks
  /// the setting itself is to move to this).
  static Duration within(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}

/// Out to a little past 1 and back: `1 + (c + 1)(t - 1)^3 + c(t - 1)^2`,
/// [overshoot] the `c` (1.70158 is [Curves.easeOutBack]'s; smaller, less).
class StandBack extends Curve {
  const StandBack(this.overshoot);

  final double overshoot;

  @override
  double transformInternal(double t) {
    final s = t - 1;
    return 1 + (overshoot + 1) * s * s * s + overshoot * s * s;
  }
}
