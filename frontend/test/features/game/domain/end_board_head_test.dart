import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/features/game/domain/end_board.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';

import '../../../helpers/end_board_plans.dart';
import '../../../helpers/end_board_rules.dart';
import '../../../helpers/outcome_samples.dart';

// The head of the settled board (docs/specs/frontend/end-board.md, section
// 3a): what the night did to the viewer's own card, laid out beside the
// lantern and over the cards.

EndBoardPlan planFor(
  String sample,
  String name, {
  double scale = 1,
  Size screen = endPhone,
}) {
  final results = recordedResults(sample);
  final id = GameOutcome.fromJson(
    results,
  ).seats.firstWhere((s) => s.name == name).id;
  return endPlan(results, viewer: id, scale: scale, screen: screen);
}

/// The slips in short: who did it (nobody: they are one of the two), then the
/// two that changed.
List<String> slipsOf(EndBoardPlan plan) => [
  for (final (:words, rect: _) in plan.head!.slips)
    '${words.role!.displayName} ${words.doer ?? '-'}: '
        '${words.ends.map((e) => e.words).join(' <> ')}',
];

void main() {
  test('a slip for each move, in order; the doer is named once', () {
    expect(slipsOf(planFor('results', 'Ben')), [
      'Robber -: Ben <> Dev',
      'Troublemaker Dev: Ana <> Ben',
    ]);
    expect(slipsOf(planFor('results_ten_moved', 'Rosalind Fairweather')), [
      'Robber -: Annabelle Whitlock <> Rosalind Fairweather',
      'Troublemaker Christopher: Rosalind Fairweather <> Maximiliano',
      'Drunk -: Rosalind Fairweather <> Middle card',
    ]);
  });

  test('a doer who shares a name with one of the two is still named', () {
    final results = offContractResults(
      'results_five',
      offContract: true,
      edit: (r) =>
          (r['players'] as List).cast<Map<String, dynamic>>().firstWhere(
            (p) => p['display_name'] == 'Dev',
          )['display_name'] = 'Ben',
    );
    expect(slipsOf(endPlan(results)), [
      'Robber -: Ben <> Ana',
      'Troublemaker Ben: Ana <> Ben',
    ]);
  });

  test('the cards held stand over the slips, first to last', () {
    final plan = planFor('results_five', 'Ana');
    expect(plan.head!.chain!.fit.shown.map((r) => r.displayName), [
      'Seer',
      'Robber',
      'Seer',
    ]);
    expect(
      plan.head!.chain!.rect.bottom,
      lessThan(plan.head!.slips.first.rect.top),
    );
  });

  test('four cards held: every one where they fit; at the largest text the '
      'first and the last only', () {
    final whole = planFor(
      'results_ten_moved',
      'Rosalind Fairweather',
      screen: endOwner,
    );
    expect(whole.head!.chain!.fit.shown, hasLength(4));
    final big = planFor(
      'results_ten_moved',
      'Rosalind Fairweather',
      scale: 1.6,
    );
    expect(big.head!.chain!.fit.shown.map((r) => r.displayName), [
      'Drunk',
      'Tanner',
    ]);
    expect(big.head!.slips, hasLength(3));
  });

  test('a card that never moved: one quiet slip, no cards', () {
    for (final (sample, name) in [
      ('results_five', 'Dev'),
      ('results_five', 'Esme'),
      ('results_doppelganger_troublemaker', 'Ana'),
      ('results_ten_none_moved', 'Rosalind Fairweather'),
    ]) {
      final head = planFor(sample, name).head!;
      expect(head.moved, isFalse, reason: name);
      expect(head.chain, isNull, reason: name);
      expect(head.slips.single.words.ends, isEmpty, reason: name);
    }
  });

  test('the head shows your dealt card, so your own card hangs without it; '
      'the others keep theirs', () {
    final plan = planFor('results', 'Ben');
    EndCard card(String name) => plan.cards.firstWhere((c) => c.name == name);
    expect(card('Ben').dealt, isNull);
    expect(card('Ana').dealt, isNotNull);
    expect(card('Dev').dealt, isNotNull);
  });

  test('a moved card opens the board on its head; a still one opens on the '
      'hanged as before', () {
    for (final scale in [1.0, 1.6]) {
      final moved = planFor(
        'results_ten_moved',
        'Rosalind Fairweather',
        scale: scale,
        screen: endShort,
      );
      expect(moved.scrolls, isTrue);
      expect(moved.initialScroll, 0);
    }
    final still = planFor('results_ten_moved', 'Jo', screen: endShort);
    expect(still.head!.moved, isFalse);
    expect(still.initialScroll, greaterThan(0));
  });

  test('results with no night, or a phone that holds no card: no head', () {
    final bare = offContractResults(
      'results_five',
      offContract: true,
      edit: (r) => r['night_timeline'] = null,
    );
    expect(endPlan(bare).head, isNull);
    expect(endPlan(recordedResults('results_five'), viewer: -1).head, isNull);
  });

  test('it covers nothing, for every player of every recorded table', () {
    for (final MapEntry(key: name, value: results) in {
      ...endSamples,
      ...endWorstSix(),
      for (final copied in ['drunk', 'robber', 'troublemaker'])
        copied: recordedResults('results_doppelganger_$copied'),
    }.entries) {
      for (final seat in GameOutcome.fromJson(results).seats) {
        for (final screen in endScreens) {
          for (final scale in [1.0, 1.3, 1.6]) {
            final plan = endPlan(
              results,
              viewer: seat.id,
              screen: screen,
              scale: scale,
            );
            final where = '$name, ${seat.name}, $screen at $scale';
            expect(plan.head, isNotNull, reason: where);
            expect(coverFaults(plan), isEmpty, reason: where);
            expectOpensByTheRule(plan, name: where);
          }
        }
      }
    }
  });
}
