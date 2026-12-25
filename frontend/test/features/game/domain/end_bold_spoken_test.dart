import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/features/game/domain/end_board_cards.dart';
import 'package:midnight_village/features/game/domain/end_bold_result.dart';
import 'package:midnight_village/features/game/domain/end_bold_spoken.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/domain/outcome_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_cards.dart';

import '../../../helpers/end_board_plans.dart';

// The painted board says of each friend what today's board says.
void main() {
  for (final MapEntry(key: name, value: results) in endSamples.entries) {
    test('$name: every card is said as on today\'s board', () {
      final outcome = GameOutcome.fromJson(results);
      final viewer = outcome.seats.first.id;
      final marks = EndMarks(
        again: {outcome.seats.last.id},
        left: {outcome.seats[1].id},
      );
      final plan = endPlan(results, viewer: viewer);
      final said = BoldResult(outcome, viewer);
      final today = {
        for (final card in plan.cards) card.id: spokenCard(card, plan, marks),
      };
      for (final (i, s) in said.seats.indexed) {
        final now = spokenBold(said, i, marks);
        // Today's board shows a vote only on the hanged, this one all of them.
        final voters = [
          for (final v in endSeatsOf(outcome))
            if (v.votedFor == s.seat.id) v.seat.name,
        ];
        expect(now, startsWith(today[s.seat.id]!));
        final more = now.substring(today[s.seat.id]!.length);
        if (more.isEmpty) continue;
        expect(more, ' ${EndCopy.votes.fill({'names': voters.join(', ')})}');
      }
      expect(spokenNoOne(said), today[EndCard.noOneId]);
    });
  }
}
