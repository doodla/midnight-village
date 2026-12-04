import 'package:flutter/widgets.dart';

import '../../../../design_system/feel/card_flight.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/dawn_sky.dart';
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
/// screens it goes between, and what the screen it brings draws ([ready]),
/// decoded ahead.
class TableChange {
  const TableChange(
    this.change, {
    required this.from,
    required this.to,
    this.ready,
  });

  final PhaseChange change;
  final Set<AppScreen> from;
  final Set<AppScreen> to;
  final ReadyArt? ready;

  bool between(AppScreen? from, AppScreen? to) =>
      this.from.contains(from) && this.to.contains(to);
}

/// Every change of screen of a game, declared once ([PhaseChange]); a change
/// not here is [PhaseChange.crossfade].
abstract final class TableChanges {
  /// The deal (02 or 03 to the night): the night comes down.
  static const deal = PhaseChange('deal', scene: SceneKind.dusk, beats: []);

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
  /// the dawn's stage (`DawnSky`). Its button becomes the talk's at once,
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
      Beat.leave(length: Motion.groundFade, parts: [ScreenPart.ground]),
      Beat.land(
        at: Motion.groundIn,
        length: Motion.groundArrives,
        parts: [ScreenPart.ground],
      ),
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

  static Widget _dawnSky(BuildContext context, Animation<double> clock) =>
      DawnSky(clock: clock);

  static const all = <TableChange>[
    TableChange(
      deal,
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
      PhaseChange.crossfade,
      from: {AppScreen.talk},
      to: {AppScreen.vote},
      ready: _voteSigils,
    ),
  ];

  /// The day the dawn brings: its stage, the talk, then the vote's sigils,
  /// all decoded under the night (a talk may be short).
  static List<(ArtImage, Size)> _day(
    GameMe me,
    Skin skin,
    WerewolfPortrait wolf,
  ) => [
    ...DawnSky.art(skin),
    ...ArtAhead.talk(me, skin, wolf),
    ...ArtAhead.voteSigils(me, skin),
  ];

  static List<(ArtImage, Size)> _voteSigils(
    GameMe me,
    Skin skin,
    WerewolfPortrait wolf,
  ) => ArtAhead.voteSigils(me, skin);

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

  static PhaseChange between(AppScreen? from, AppScreen? to) {
    for (final entry in all) {
      if (entry.between(from, to)) return entry.change;
    }
    return PhaseChange.crossfade;
  }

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
