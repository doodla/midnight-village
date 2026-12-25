import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/domain/end_board_cards.dart';
import 'package:midnight_village/features/game/domain/end_bold_result.dart';
import 'package:midnight_village/features/game/domain/end_bold_spoken.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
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
        expect(spokenBold(said, i, marks), today[s.seat.id]);
      }
      expect(spokenNoOne(said), today[EndCard.noOneId]);
    });
  }
}
