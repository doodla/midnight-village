import 'package:flutter/foundation.dart';

import '../../../design_system/models/role.dart';
import 'end_story.dart';
import 'night_timeline.dart';

// What happened to one player's own card (docs/specs/frontend/end-board.md,
// section 3a): the steps of the night that moved the card in front of them,
// in order. Read off the replay's own steps, never from the first and the
// last role: a card can move away and come back. Pure.

/// One step that moved the card: who did it and the two places that changed
/// cards, in the order the step names them.
@immutable
class MyMove {
  const MyMove({
    required this.role,
    required this.doer,
    required this.first,
    required this.second,
    required this.held,
  });

  /// The role that acted, as the step's line says it ([StoryStep.role]).
  final RoleId role;

  final int doer;
  final CardPlace first;
  final CardPlace second;

  /// The card it left before the player.
  final StoryFace held;
}

/// The card dealt to a player and every step that moved what lay before them.
@immutable
class MyCard {
  const MyCard({required this.dealt, required this.moves, required this.last});

  final StoryFace dealt;
  final List<MyMove> moves;

  /// What lay before them once the night was over, as the board draws it: a
  /// Doppelganger's card that stayed shows the role she copied.
  final StoryFace last;
}

/// Null for someone who was dealt no card in this game.
MyCard? myCardOf(EndStory story, int playerId) {
  final dealt = story.dealt.players[playerId];
  if (dealt == null) return null;
  final me = PlayerPlace(playerId);
  return MyCard(
    dealt: dealt,
    last: story.last.players[playerId]!,
    moves: [
      for (final step in story.steps)
        if (step.kind.moves)
          for (final t in step.threads)
            if (t.from == me || t.to == me)
              MyMove(
                role: step.role,
                doer: step.actors.first,
                first: t.from,
                second: t.to,
                held: step.after.players[playerId]!,
              ),
    ],
  );
}
