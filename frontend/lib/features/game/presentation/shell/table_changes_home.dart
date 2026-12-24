part of 'table_changes.dart';

/// The end board to the table: the board's parts fall flat as at every
/// change of the sky, its button the table's at once, over the table's own
/// evening. The friends' windows on the hill, dark since the nightfall, light
/// again; the table stands in front of them, bottom up, the hill's houses
/// going as its own stand, and its ground comes in last.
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
      curve: Motion.stand,
    ),
    Beat.land(
      at: Motion.homeGround,
      length: Motion.groundArrives,
      parts: [ScreenPart.ground],
    ),
  ],
);

Widget _eveningSky(BuildContext context, Animation<double> clock) => SkyStage(
  clock: clock,
  turn: SkyTurn.evening,
  homes: VillageScope.homesOf(context),
);
