import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/features/game/domain/end_board.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/domain/outcome_view.dart';

import '../../../helpers/end_board_plans.dart';
import '../../../helpers/end_board_rules.dart';
import '../../../helpers/end_tables.dart';
import '../../../helpers/outcome_samples.dart';

// Where the Werewolves who got away stand (docs/specs/frontend/end-board.md,
// section 3, rules 1, 2 and 9): at a table of seven or more where someone
// hanged, last of the living, and whole as the board opens wherever the
// hanged and their votes leave the room. On drawn tables of 3 to 10
// (`end_tables.dart`), on three phones.

const _phones = [Size(360, 780), Size(411, 891), Size(390, 844)];

bool _wolf(EndCard c) => !c.noOne && !c.hanged && c.face == RoleId.werewolf;

List<EndCard> _living(EndBoardPlan plan) => [
  for (final c in plan.cards)
    if (!c.noOne && !c.hanged) c,
];

/// A fault the order could make. Drawn tables also reach three that it does not
/// touch: a ribbon over its own name on a narrow grown card, a dealt card over
/// its own stamp, a Hunter's slip with no clear place.
bool _ofOrder(String fault) =>
    !fault.endsWith('ribbon covers its name') &&
    !fault.endsWith('dealt card covers its stamp') &&
    !fault.startsWith("the Hunter's slip");

/// The living in the order before the Werewolves were put last: the winners,
/// then the losers, by seat.
List<int> _winnersFirst(Map<String, dynamic> results) {
  final seats = endSeatsOf(GameOutcome.fromJson(results));
  return [
    for (final won in [true, false])
      for (final s in seats)
        if (!s.died && s.won == won) s.seat.id,
  ];
}

void main() {
  for (var n = 3; n <= 10; n++) {
    for (final longNames in [false, true]) {
      test('$n players${longNames ? ', long names' : ''}: the living '
          'Werewolves stand last where the table scrolls, one order on every '
          'phone, and the board opens by the rule', () {
        for (final end in TableEnd.values) {
          for (var seed = 0; seed < 6; seed++) {
            final results = tableOf(
              n,
              seed: seed,
              end: end,
              longNames: longNames,
            );
            final orders = <List<int>>{};
            for (final phone in _phones) {
              final plan = endPlan(
                results,
                viewer: seed % n + 1,
                screen: phone,
              );
              final name = '$n, ${end.name}, seed $seed, on $phone';
              final living = _living(plan);
              final ids = [for (final c in living) c.id];
              orders.add(ids);
              if (n > EndMetrics.fitsUpTo && end != TableEnd.nobody) {
                final first = living.indexWhere(_wolf);
                expect(first, isNonNegative, reason: name);
                expect(living.skip(first).every(_wolf), isTrue, reason: name);
                expect(
                  [
                    for (final id in _winnersFirst(results))
                      if (!_wolf(living.firstWhere((c) => c.id == id))) id,
                  ],
                  ids.take(first),
                  reason: '$name: the others keep their order',
                );
              } else {
                expect(ids, _winnersFirst(results), reason: name);
              }
              expect(coverFaults(plan).where(_ofOrder), isEmpty, reason: name);
              expectOpensByTheRule(plan, name: name);
              expect(votesOutOfSight(plan), isEmpty, reason: name);
            }
            expect({for (final o in orders) o.join(' ')}, hasLength(1));
          }
        }
      });
    }
  }

  test('where names fit two to a row, a Werewolf shares the row of the dead '
      'only beside a hanged card, never on a row under the votes', () {
    for (var n = 7; n <= 10; n++) {
      for (final end in TableEnd.values) {
        if (end == TableEnd.nobody) continue;
        for (var seed = 0; seed < 6; seed++) {
          final plan = endPlan(tableOf(n, seed: seed, end: end));
          final lowest = plan.cards
              .where((c) => c.hanged)
              .map((c) => c.row)
              .reduce((a, b) => a > b ? a : b);
          for (final c in plan.cards.where(_wolf)) {
            final beside = plan.cards.any((d) => d.hanged && d.row == c.row);
            expect(
              c.row < lowest || beside,
              isTrue,
              reason: '$n, ${end.name}, seed $seed: ${c.name}',
            );
          }
        }
      }
    }
  });

  test('what the card plays at the end counts, not what was dealt: a '
      'Doppelganger who copied a Werewolf and a Drunk who took one stand '
      'last', () {
    final plan = endPlan(
      offContractResults(
        'results_doppelganger',
        offContract: true,
        edit: (results) {
          final steps = (results['night_timeline'] as Map)['steps'] as List;
          (steps.first as Map)['copied_role'] = 'Werewolf';
        },
      ),
    );
    final living = _living(plan);
    expect(living.where(_wolf).map((c) => c.name), ['Ana', 'Gus']);
    expect(living.skip(living.length - 2).map((c) => c.name), ['Ana', 'Gus']);
    expect(living[living.length - 2].strip, RoleId.doppelganger);
  });
}
