part of 'table_changes.dart';

/// The end board to the table: the board's parts fall flat as at every
/// change of the sky, its button the table's at once, over the table's own
/// evening. The friends' windows on the hill, dark since the nightfall, light
/// again; the table stands in front of them, bottom up, as its ground comes in
/// over the hill: both rest together.
const _home = PhaseChange(
  'play_again',
  lasts: Motion.playAgain,
  sky: _eveningSky,
  beats: [
    ...TableChanges._folds,
    Beat.land(
      at: Motion.homeStand,
      length: Motion.cardStand,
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
