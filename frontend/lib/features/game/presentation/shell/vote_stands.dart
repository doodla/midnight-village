import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import 'table_changes.dart';

/// [TableChanges.voteOpens] with the board, the cobbles and the light standing: what
/// the talk has on the board folds flat from the bottom up and the vote's
/// rows stand up behind it, one wave; the banner turns over, and the
/// button becomes the vote's as it does. No sky: the board covers it.
const voteStands = PhaseChange(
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
