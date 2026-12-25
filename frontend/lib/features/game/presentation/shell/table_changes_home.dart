part of 'table_changes.dart';

/// The end board to the table: the board's parts fall flat together,
/// its foot with the words on it, over the table's own
/// evening; the table's button stands up as that foot goes flat. Then the
/// friends' windows on the hill, dark since the nightfall, light again; the
/// table stands in front of them, bottom up, as its ground comes in over the
/// hill: both rest together.
const _home = PhaseChange(
  'play_again',
  lasts: Motion.playAgain,
  sky: _eveningSky,
  beats: [
    Beat.leave(length: Motion.groundFade, parts: [ScreenPart.ground]),
    Beat.leave(
      length: Motion.fold,
      parts: [ScreenPart.foot],
      move: PartMove.fold,
      curve: Motion.fall,
    ),
    Beat.leave(
      length: Motion.fold,
      parts: [Marked()],
      move: PartMove.fold,
      curve: Motion.fall,
    ),
    Beat.land(
      at: Motion.homeFoot,
      length: Motion.homeFootFor,
      parts: [ScreenPart.foot],
      move: PartMove.fold,
      curve: Motion.curve,
    ),
    Beat.land(
      at: Motion.homeStand,
      length: Motion.homeStands,
      parts: [Marked(upward: true, within: Motion.homeWithin)],
      move: PartMove.fold,
      // Never past its place: words stand near the edge.
      curve: Motion.curve,
    ),
    Beat.land(
      at: Motion.homeStand,
      length: Motion.homeGroundFor,
      parts: [ScreenPart.ground],
    ),
  ],
);

Widget _eveningSky(BuildContext context, Animation<double> clock) => SkyStage(
  clock: clock,
  turn: SkyTurn.evening,
  homes: VillageScope.homesOf(context),
);
