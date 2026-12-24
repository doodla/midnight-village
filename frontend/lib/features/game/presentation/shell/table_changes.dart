import 'package:flutter/widgets.dart';

import '../../../../design_system/feel/card_flight.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/sky_stage.dart';
import '../../../../design_system/skin/art_set.dart';
import '../../../../design_system/skin/skin.dart';
import '../../../../design_system/skin/werewolf_portrait.dart';
import '../../domain/game_me.dart';
import '../../domain/screen_table.dart';
import 'art_ahead.dart';

typedef ReadyArt =
    List<(ArtImage, Size)> Function(
      GameMe me,
      Skin skin,
      WerewolfPortrait wolf,
    );

/// One change of screen the table's shell plays: its declaration, the
/// screens it goes between, whether only to the screen itself and not its
/// waiting frame ([shown]), and what the screen it brings draws ([ready]),
/// decoded ahead.
class TableChange {
  const TableChange(
    this.change, {
    required this.from,
    required this.to,
    this.shown = false,
    this.ready,
  });

  final PhaseChange change;
  final Set<AppScreen> from;
  final Set<AppScreen> to;
  final bool shown;
  final ReadyArt? ready;

  bool between(AppScreen? from, AppScreen? to, {bool held = false}) =>
      this.from.contains(from) && this.to.contains(to) && !(shown && held);
}

/// Every change of screen of a game, declared once ([PhaseChange]); a change
/// not here is [PhaseChange.crossfade].
abstract final class TableChanges {
  /// The deal (02 or 03 to the card, or to the night board): night falls.
  /// The table's parts tip flat on their hinges, top down, as its felt fades
  /// from over the nightfall's stage (`SkyStage`). Its button becomes the
  /// card's at once, as at the dawn. In front of the resting moon the card
  /// stands as one piece, face down, then the screen's other parts from the
  /// bottom up, the header last; its felt comes in once they are up.
  static const nightfall = PhaseChange(
    'nightfall',
    lasts: Motion.nightfall,
    sky: _nightSky,
    beats: _nightBeats,
  );

  /// The deal straight to the night board: the same nightfall, but nothing
  /// stands where the moon rests, so it goes on to the board's own moon
  /// under its header (`MoonHome.ground`).
  static const nightfallOnBoard = PhaseChange(
    'nightfall',
    lasts: Motion.nightfall,
    sky: _nightSkyOnBoard,
    beats: _nightBeats,
  );

  /// The deal while the card's (or the board's) data is late: the same
  /// nightfall onto 04's waiting frame, its village and its moon, where
  /// the moon goes on to become that moon (`MoonHome.backdrop`). The frame
  /// stands when the card would, its title as the header, with no
  /// overshoot, its own moon led by the stage's (`SceneLead`) under its
  /// clouds. Data landing before the frame's board is up comes in place,
  /// the card standing with it; after, the card lands on it ([cardLands]).
  static const nightfallOnWait = PhaseChange(
    'nightfall',
    lasts: Motion.nightfall,
    sky: _nightSkyOnWait,
    beats: [
      ..._folds,
      _groundIn,
      _cardStands,
      Beat.land(
        at: Motion.nightStand,
        length: Motion.boardStand,
        parts: [Marked(upward: true, within: Motion.standWithin)],
        move: PartMove.fold,
        curve: Motion.climb,
      ),
      _headerStands,
    ],
  );

  static const _nightBeats = [
    ..._folds,
    _groundIn,
    _cardStands,
    Beat.land(
      at: Motion.nightParts,
      length: Motion.cardStand,
      parts: [Marked(upward: true, within: Motion.standWithin)],
      move: PartMove.fold,
      curve: Motion.stand,
    ),
    _headerStands,
  ];

  static const _cardStands = Beat.land(
    at: Motion.nightStand,
    length: Motion.boardStand,
    parts: [ScreenPart.board],
    move: PartMove.fold,
    curve: Motion.climb,
  );

  static const _headerStands = Beat.land(
    at: Motion.nightHeader,
    length: Motion.cardStand,
    parts: [ScreenPart.header],
    move: PartMove.fold,
    curve: Motion.stand,
  );

  /// 04's data landing on its waiting frame once the nightfall has stood
  /// it: the village stays; the wait's title and lantern fold away, top
  /// down, as the card stands in its place from the frame the data lands
  /// on, then the foot and the header as at the nightfall, the ground last.
  static const cardLands = PhaseChange(
    'card_lands',
    beats: [
      Beat.leave(
        length: Motion.fold,
        parts: [ScreenPart.header, ScreenPart.board],
        stagger: Motion.foldStagger,
        move: PartMove.fold,
        curve: Motion.fall,
      ),
      Beat.land(length: Duration.zero, parts: [ScreenPart.body]),
      Beat.land(
        length: Motion.cardStand,
        parts: [ScreenPart.board],
        move: PartMove.fold,
        curve: Motion.stand,
      ),
      Beat.land(
        at: Motion.landParts,
        length: Motion.cardStand,
        parts: [Marked(upward: true, within: Motion.standWithin)],
        move: PartMove.fold,
        curve: Motion.stand,
      ),
      Beat.land(
        at: Motion.landHeader,
        length: Motion.cardStand,
        parts: [ScreenPart.header],
        move: PartMove.fold,
        curve: Motion.stand,
      ),
      Beat.land(
        at: Motion.landGround,
        length: Motion.groundArrives,
        parts: [ScreenPart.ground],
      ),
    ],
  );

  /// 04 to the night board: the board fades in over 04 while 04's card, face
  /// down, is carried to "You".
  static const nightFalls = PhaseChange(
    'night_falls',
    beats: [
      Beat.land(length: Motion.settle),
      Beat.carry(length: Motion.carry),
    ],
    carries: [Carry(CardFlightTag.own, CardFlightTag.own)],
  );

  /// The night (04 or the board) to the talk: the day breaks. The night's
  /// parts tip flat on their hinges, top down, as its felt fades from over
  /// the dawn's stage (`SkyStage`). Its button becomes the talk's at once,
  /// one outline going to the talk's as the talk's paper fades in over it,
  /// its words gone before the talk's come. In front of the resting sun the
  /// talk's board stands as one piece, then its cards on it from the bottom
  /// up, the header last; its felt comes in once they are up.
  /// The talk's data late, its waiting frame stands instead and the talk
  /// comes in place.
  static const dawn = PhaseChange(
    'dawn',
    lasts: Motion.dawn,
    sky: _dawnSky,
    beats: [
      ..._folds,
      _groundIn,
      Beat.land(
        at: Motion.dawnStand,
        length: Motion.boardStand,
        parts: [ScreenPart.board],
        move: PartMove.fold,
        curve: Motion.climb,
      ),
      Beat.land(
        at: Motion.dawnCards,
        length: Motion.cardStand,
        parts: [Marked(upward: true, within: Motion.standWithin)],
        move: PartMove.fold,
        curve: Motion.stand,
      ),
      Beat.land(
        at: Motion.dawnHeader,
        length: Motion.cardStand,
        parts: [ScreenPart.header],
        move: PartMove.fold,
        curve: Motion.stand,
      ),
    ],
  );

  /// The vote opening (the talk to the vote): the day goes on. The talk's
  /// parts tip flat as at the dawn, over the same stage, and the sun steps a
  /// short way on (`SkyStage`). In front of it the vote's board stands as
  /// one piece, then its rows from the bottom up, the header last; its
  /// ground comes in once they are up. The vote's data late, its waiting
  /// frame stands instead and the vote stands on it when it comes
  /// ([boardLands]). The vote made ahead, [voteStands] is played.
  static const voteOpens = PhaseChange(
    'vote_opens',
    standing: voteStands,
    lasts: Motion.voteOpens,
    sky: _afternoonSky,
    beats: [
      ..._folds,
      Beat.land(
        at: Motion.voteGround,
        length: Motion.groundArrives,
        parts: [ScreenPart.ground],
      ),
      Beat.land(
        at: Motion.voteStand,
        length: Motion.boardStand,
        parts: [ScreenPart.board],
        move: PartMove.fold,
        curve: Motion.climb,
      ),
      Beat.land(
        at: Motion.voteRows,
        length: Motion.cardStand,
        parts: [Marked(upward: true, within: Motion.standWithin)],
        move: PartMove.fold,
        curve: Motion.stand,
      ),
      Beat.land(
        at: Motion.voteHeader,
        length: Motion.cardStand,
        parts: [ScreenPart.header],
        move: PartMove.fold,
        curve: Motion.stand,
      ),
    ],
  );

  /// [voteOpens] with the board, the cobbles and the light standing: what
  /// the talk has on the board folds flat from the bottom up and the vote's
  /// rows stand up behind it, one wave; the banner turns over, and the
  /// button becomes the vote's as it does. No sky: the board covers it.
  static const voteStands = PhaseChange(
    'vote_opens',
    lasts: Motion.ballotOpens,
    stands: [ScreenPart.ground, ScreenPart.body, ScreenPart.board],
    beats: [
      Beat.leave(
        length: Motion.fold,
        parts: [Marked(upward: true, within: Motion.ballotWithin)],
        move: PartMove.fold,
        curve: Motion.fall,
      ),
      Beat.land(
        at: Motion.ballotStand,
        length: Motion.cardStand,
        parts: [Marked(upward: true, within: Motion.ballotWithin)],
        move: PartMove.fold,
        curve: Motion.stand,
      ),
      Beat.leave(
        length: Motion.fold,
        parts: [ScreenPart.header],
        move: PartMove.fold,
        curve: Motion.fall,
      ),
      Beat.land(
        at: Motion.fold,
        length: Motion.cardStand,
        parts: [ScreenPart.header],
        move: PartMove.fold,
        curve: Motion.stand,
      ),
      Beat.leave(
        at: Motion.ballotButton,
        length: Motion.fold,
        parts: [ScreenPart.foot],
        move: PartMove.fold,
        curve: Motion.fall,
        reshape: true,
      ),
      Beat.land(
        at: Motion.ballotButton,
        length: Motion.reshape,
        parts: [ScreenPart.foot],
        curve: Motion.turnOfSky,
        reshape: true,
      ),
      Beat.leave(
        at: Motion.ballotButton,
        length: Motion.wordsTurn,
        parts: [ScreenPart.words],
      ),
      Beat.land(
        at: Motion.ballotWords,
        length: Motion.wordsTurn,
        parts: [ScreenPart.words],
      ),
    ],
  );

  /// The vote ending (the vote to the end board): dusk. The vote's parts tip
  /// flat; the sun sets behind the roofs and the sky reddens (`SkyStage`). The
  /// end board stands as one piece in front of the village, which goes as one
  /// to the band over it; then the
  /// board's header (its roof and furled banner); its ground comes in last,
  /// as the village comes to rest. The board's reveal starts once the board
  /// is up. The results late, the board's waiting frame stands instead and
  /// the board stands on it when they come ([boardLands]).
  static const voteEnds = PhaseChange(
    'vote_ends',
    lasts: Motion.voteEnds,
    sky: _duskSky,
    beats: [
      ..._folds,
      Beat.land(
        at: Motion.endGround,
        length: Motion.endGroundFor,
        parts: [ScreenPart.ground],
      ),
      Beat.land(
        at: Motion.endStand,
        length: Motion.boardStand,
        parts: [ScreenPart.board],
        move: PartMove.fold,
        curve: Motion.climb,
      ),
      Beat.land(
        at: Motion.endHeader,
        length: Motion.cardStand,
        parts: [ScreenPart.header],
        move: PartMove.fold,
        curve: Motion.stand,
      ),
    ],
  );

  /// 09's or 10's data landing on its waiting frame once the frame is up:
  /// the wait folds flat, and from the frame the data lands on the board
  /// stands as one piece, as at the scene into it, then its other parts
  /// from the bottom up, the header after; its ground comes in last, over
  /// the waiting frame's, which stays. No sky: the frame is already there.
  static const boardLands = PhaseChange(
    'board_lands',
    beats: [
      Beat.leave(
        length: Motion.fold,
        parts: [Marked()],
        stagger: Motion.foldStagger,
        move: PartMove.fold,
        curve: Motion.fall,
      ),
      Beat.land(
        length: Motion.boardStand,
        parts: [ScreenPart.board],
        move: PartMove.fold,
        curve: Motion.climb,
      ),
      Beat.land(
        at: Motion.landParts,
        length: Motion.cardStand,
        parts: [Marked(upward: true, within: Motion.standWithin)],
        move: PartMove.fold,
        curve: Motion.stand,
      ),
      Beat.land(
        at: Motion.landHeader,
        length: Motion.cardStand,
        parts: [ScreenPart.header],
        move: PartMove.fold,
        curve: Motion.stand,
      ),
      Beat.land(
        at: Motion.landGround,
        length: Motion.groundArrives,
        parts: [ScreenPart.ground],
      ),
    ],
  );

  /// The arriving screen's ground at the dawn and the nightfalls: in at the
  /// end, once its parts are up.
  static const _groundIn = Beat.land(
    at: Motion.groundIn,
    length: Motion.groundArrives,
    parts: [ScreenPart.ground],
  );

  /// The start of a change in the sky, the same in every one: the leaving
  /// screen's parts fold flat, top down, its ground fades, and its foot
  /// becomes the arriving screen's.
  static const _folds = [
    Beat.leave(length: Motion.groundFade, parts: [ScreenPart.ground]),
    Beat.leave(
      length: Motion.fold,
      parts: [ScreenPart.foot],
      move: PartMove.fold,
      curve: Motion.fall,
      reshape: true,
    ),
    Beat.leave(length: Motion.wordsTurn, parts: [ScreenPart.words]),
    Beat.leave(
      length: Motion.fold,
      parts: [Marked()],
      stagger: Motion.foldStagger,
      move: PartMove.fold,
      curve: Motion.fall,
    ),
    Beat.land(
      length: Motion.reshape,
      parts: [ScreenPart.foot],
      curve: Motion.turnOfSky,
      reshape: true,
    ),
    Beat.land(
      at: Motion.wordsTurn,
      length: Motion.wordsTurn,
      parts: [ScreenPart.words],
    ),
  ];

  static Widget _dawnSky(BuildContext context, Animation<double> clock) =>
      SkyStage(clock: clock, turn: SkyTurn.dawn);

  static Widget _nightSky(BuildContext context, Animation<double> clock) =>
      SkyStage(clock: clock, turn: SkyTurn.nightfall);

  static Widget _afternoonSky(BuildContext context, Animation<double> clock) =>
      SkyStage(clock: clock, turn: SkyTurn.afternoon);

  static Widget _duskSky(BuildContext context, Animation<double> clock) =>
      SkyStage(
        clock: clock,
        turn: SkyTurn.dusk,
        band: SkyHomeScope.maybeOf(context),
      );

  static Widget _nightSkyOnBoard(
    BuildContext context,
    Animation<double> clock,
  ) => SkyStage(clock: clock, turn: SkyTurn.nightfall, home: MoonHome.ground);

  static Widget _nightSkyOnWait(
    BuildContext context,
    Animation<double> clock,
  ) => SkyStage(clock: clock, turn: SkyTurn.nightfall, home: MoonHome.backdrop);

  static const all = <TableChange>[
    TableChange(
      nightfall,
      from: {AppScreen.table, AppScreen.deck},
      to: {AppScreen.yourCard},
      shown: true,
    ),
    TableChange(
      nightfallOnBoard,
      from: {AppScreen.table, AppScreen.deck},
      to: {AppScreen.nightBoard},
      shown: true,
    ),
    TableChange(
      nightfallOnWait,
      from: {AppScreen.table, AppScreen.deck},
      to: {AppScreen.yourCard, AppScreen.nightBoard},
    ),
    TableChange(
      nightFalls,
      from: {AppScreen.yourCard},
      to: {AppScreen.nightBoard},
    ),
    TableChange(
      dawn,
      from: {AppScreen.nightBoard},
      to: {AppScreen.talk},
      ready: _day,
    ),
    // 04 decodes first what a secret shows (`secretArt`): nothing more is
    // decoded under it.
    TableChange(dawn, from: {AppScreen.yourCard}, to: {AppScreen.talk}),
    TableChange(
      voteOpens,
      from: {AppScreen.talk},
      to: {AppScreen.vote},
      ready: _vote,
    ),
    // The vote decodes the end board's own pictures (`EndBoardArt.warm`).
    TableChange(
      voteEnds,
      from: {AppScreen.vote},
      to: {AppScreen.end},
      ready: _stage,
    ),
  ];

  /// The day the dawn brings: its stage, the talk, then the vote's sigils,
  /// all decoded under the night (a talk may be short).
  static List<(ArtImage, Size)> _day(
    GameMe me,
    Skin skin,
    WerewolfPortrait wolf,
  ) => [
    ...SkyStage.art(skin),
    ...ArtAhead.talk(me, skin, wolf),
    ...ArtAhead.voteSigils(me, skin),
  ];

  /// The vote the talk brings: its stage and the vote's sigils.
  static List<(ArtImage, Size)> _vote(
    GameMe me,
    Skin skin,
    WerewolfPortrait wolf,
  ) => [...SkyStage.art(skin), ...ArtAhead.voteSigils(me, skin)];

  static List<(ArtImage, Size)> _stage(
    GameMe me,
    Skin skin,
    WerewolfPortrait wolf,
  ) => SkyStage.art(skin);

  /// The declared changes, each once, the crossfade among them.
  static List<PhaseChange> get declared {
    final named = <String, PhaseChange>{
      PhaseChange.crossfade.name: PhaseChange.crossfade,
    };
    for (final entry in all) {
      named.putIfAbsent(entry.change.name, () => entry.change);
    }
    return [...named.values];
  }

  /// The change from [from] to [to], [held] when what arrives is its
  /// waiting frame.
  static PhaseChange between(
    AppScreen? from,
    AppScreen? to, {
    bool held = false,
  }) {
    for (final entry in all) {
      if (entry.between(from, to, held: held)) return entry.change;
    }
    return PhaseChange.crossfade;
  }

  /// The change to play when the data of a held frame lands on [to]. Mid
  /// the change [played]: the night board has no village, so the moon goes
  /// on to its own moon; 04 draws the wait's village, so its moon stays the
  /// one to become. On a frame that is up ([played] null): on 04's the card
  /// lands ([cardLands]), on 09's and 10's the board ([boardLands]); any
  /// other frame takes its data in place.
  static PhaseChange? landed(PhaseChange? played, AppScreen? to) =>
      switch (played) {
        null => switch (to) {
          AppScreen.yourCard => cardLands,
          AppScreen.vote || AppScreen.end => boardLands,
          _ => null,
        },
        _ when played == nightfallOnWait && to == AppScreen.nightBoard =>
          nightfallOnBoard,
        _ => played,
      };

  /// What to decode while [screen] is up, each picture once: what the
  /// changes into it bring (a phone that lands on it mid-game), then what the
  /// changes out of it will.
  static List<(ArtImage, Size)> ready(
    AppScreen screen,
    GameMe me,
    Skin skin,
    WerewolfPortrait wolf,
  ) => {
    for (final entry in all)
      if (entry.to.contains(screen)) ...?entry.ready?.call(me, skin, wolf),
    for (final entry in all)
      if (entry.from.contains(screen)) ...?entry.ready?.call(me, skin, wolf),
  }.toList();
}
