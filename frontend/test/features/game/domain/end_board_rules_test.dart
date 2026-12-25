import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/features/game/domain/end_board_cards.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';
import 'package:midnight_village/features/game/domain/end_board_open.dart';

import '../../../helpers/end_board_plans.dart';
import '../../../helpers/end_board_rules.dart';
import '../../../helpers/outcome_samples.dart';

// The end board's layout rules added for its fixing pass
// (docs/specs/frontend/end-board.md, section 3): the hanged in view when the
// board opens, the tags' columns and heights, a small group grown and centred,
// a pick for every Hunter.

/// A card as the opening rule reads one: upright, from [top] to [bottom], with
/// [votes] tags in a strand under it. No recorded game stands so.
EndCard _card(
  int id,
  double top,
  double bottom, {
  bool hanged = false,
  bool pick = false,
  int votes = 0,
  double tag = 24,
}) {
  final rect = Rect.fromLTRB(0, top, 90, bottom);
  return EndCard(
    id: id,
    name: 'Player $id',
    token: null,
    row: 0,
    look: EndCardLook.values.first,
    face: RoleId.villager,
    strip: RoleId.villager,
    dealt: null,
    won: false,
    hanged: hanged,
    pickedByHunter: pick,
    you: false,
    lit: false,
    rect: rect,
    portraitWidth: 60,
    nameWidth: 60,
    angle: 0,
    column: rect,
    tags: [
      for (var i = 0; i < votes; i++)
        EndTag(
          voterId: i,
          name: 'Voter $i',
          token: null,
          rect: Rect.fromLTWH(0, bottom + tag * i, 80, tag),
        ),
    ],
    pin: null,
    dealtRect: null,
    ribbonRect: null,
    sealRect: null,
    header: 20,
    stripHeight: 14,
  );
}

void main() {
  group('the board opens on the hanged, and on you when both fit; opened '
      'down the board, the eave cuts a card', () {
    for (final (name, plan) in everyEndPlan()) {
      test(name, () => expectOpensByTheRule(plan, name: name));
    }
  });

  test('where the votes on the hanged do not fit, the foot cuts the first '
      'tag: some of it shows', () {
    expect({
      for (final (name, plan) in everyEndPlan())
        if (votesOutOfSight(plan) case final gone when gone.isNotEmpty)
          name: gone,
    }, isEmpty);
  });

  test('nobody hanged and a name cut at the top: down to the nearest scroll '
      'that cuts none, but never past a name the top shows', () {
    // Two names stand over a third, whose foot is [under] the window's edge
    // at the top.
    double opened(double under) {
      final cards = [_card(1, 20, 110), _card(2, 20, 110), _card(3, 130, 220)];
      final seen = cards[2].nameSet.bottom - under;
      return openingOf(cards, null, seen + EndMetrics.lip, 240);
    }

    final first = _card(1, 20, 110);
    final most = first.nameSet.top;
    expect(most, greaterThan(first.nameRect.top));
    expect(opened(most - 0.5), closeTo(most - 0.5, 0.01));
    expect(opened(most + 0.5), 0);
  });

  group('where no card can be cut at the eave', () {
    // The window shows 146 over the foot's lip.
    const view = 160.0;

    test('every vote on the vote\'s dead comes before the Hunter\'s pick with '
        'the votes cut', () {
      final cards = [
        _card(1, 0, 60),
        _card(2, 100, 140, hanged: true, pick: true),
        _card(3, 150, 200, hanged: true, votes: 2),
      ];
      // At 68 both cards would stand whole over a third of the first tag.
      final at = openingOf(cards, null, view, 400);
      // The votes ask for 108, where the eave cuts the pick's name: they stand
      // on the lip instead, and the name shows.
      expect(248 + EndMetrics.clear - (view - EndMetrics.lip), 108);
      expect(at, 248 - (view - EndMetrics.lip));
      expect(at, lessThanOrEqualTo(cards[1].nameSet.top));
    });

    test('the pick\'s card stays whole where the votes cannot be', () {
      final cards = [
        _card(1, 0, 60),
        _card(2, 100, 140, hanged: true, pick: true),
        _card(3, 150, 200, hanged: true, votes: 5),
      ];
      final at = openingOf(cards, null, view, 500);
      // The first vote whole and a third of the second, no more; the second
      // whole would cost the pick's card.
      final second = cards[2].tags[1].rect;
      expect(
        at,
        closeTo(second.top + second.height * EndMetrics.tagShows - 146, 0.001),
      );
      expect(at, lessThanOrEqualTo(cards[1].leaned.top));
      expect(
        cards[2].tags[1].rect.bottom - 146,
        greaterThan(cards[1].leaned.top),
      );
    });

    test('the hanged card is whole over a third of its first tag, with no '
        'air left for either', () {
      final cards = [
        _card(1, 0, 60),
        _card(2, 150, 280, hanged: true, votes: 2),
      ];
      final at = openingOf(cards, null, view, 500);
      expect(at, 280 + 24 * EndMetrics.tagShows - 146);
      expect(at, lessThanOrEqualTo(cards[1].leaned.top));
    });

    test('the hanged card is whole though not even a cut tag fits', () {
      final cards = [
        _card(1, 0, 60),
        _card(2, 150, 282, hanged: true, votes: 2, tag: 48),
      ];
      final at = openingOf(cards, null, view, 500);
      expect(at, 282 + EndMetrics.clear - 146);
      expect(
        282 + 48 * EndMetrics.tagShows - 146,
        greaterThan(cards[1].leaned.top),
      );
    });
  });

  // Six or fewer fit one screen as far as the hard rule lets them: a board
  // that scrolls stands at the tightest fit step that covers nothing, and
  // opens by the rule. The hardest six-player boards (a Hunter hanged by five,
  // a three-and-three tie, long names) are cases of that rule, not of a fit.
  group('six or fewer that scroll gave up nothing they could give', () {
    final boards = {
      for (final e in endSamples.entries)
        if ((e.value['players'] as List).length <= EndMetrics.fitsUpTo)
          e.key: e.value,
      ...endWorstSix(),
    };
    for (final MapEntry(key: name, value: results) in boards.entries) {
      final ids = [
        for (final p in results['players'] as List)
          (p as Map)['player_id'] as int,
      ];
      for (final screen in [endPhone, endBig, endShort]) {
        for (final scale in [1.0, 1.3, 1.6]) {
          final where =
              '$name on ${screen.width.toInt()}x${screen.height.toInt()} '
              'at $scale';
          test(where, () {
            for (final viewer in ids) {
              final plan = endPlan(
                results,
                viewer: viewer,
                screen: screen,
                scale: scale,
              );
              final who = '$where for $viewer';
              expectGaveUpNothing(plan, name: who);
              expectOpensByTheRule(plan, name: who);
              expect(coverFaults(plan), isEmpty, reason: who);
              // Cards never shrink for it.
              for (final c in plan.cards) {
                expect(
                  c.portraitWidth,
                  greaterThanOrEqualTo(
                    c.won
                        ? EndMetrics.winnerPortrait
                        : EndMetrics.loserPortrait,
                  ),
                );
              }
            }
          });
        }
      }
    }
  });

  group('the tags', () {
    test('past three, a strand hangs in columns where they fit', () {
      // Ben, hanged, has five tags; Esme beside him has none: his strand
      // takes the row, in columns, under the lower of the two cards.
      final plan = endPlan(recordedResults('results_moved_dead_card'));
      final ben = plan.cards.firstWhere((c) => c.name == 'Ben');
      expect(ben.tags.length, 5);
      expect(ben.tags.map((t) => t.column).toSet().length, greaterThan(1));
      final esme = plan.cards.firstWhere((c) => c.name == 'Esme');
      for (final t in ben.tags) {
        expect(t.rect.overlaps(esme.leaned), isFalse);
      }
    });

    test('a tag is as tall as its name at the text size, at least 26', () {
      final one = endPlan(recordedResults('results'));
      final big = endPlan(recordedResults('results'), scale: 1.6);
      final t1 = one.cards.expand((c) => c.tags).first.rect.height;
      final t16 = big.cards.expand((c) => c.tags).first.rect.height;
      expect(t1, closeTo(EndMetrics.tagLeast, 0.001));
      expect(t16, greaterThan(t1));
    });
  });

  group('four players or fewer', () {
    test('each row grows as far as its own room lets it; the group stands '
        'centred', () {
      final plan = endPlan(recordedResults('results_three_players'));
      // The first row stops at the lantern; the row below has the width.
      final below = plan.cards.where((c) => c.row > 0);
      for (final c in below) {
        expect(
          c.portraitWidth,
          closeTo(
            (c.won ? EndMetrics.winnerPortrait : EndMetrics.loserPortrait) *
                EndMetrics.mostGrowth,
            0.01,
          ),
          reason: c.name,
        );
      }
      final top = plan.cards.map((c) => c.reach.top).reduce(math.min);
      final bottom = plan.cards.map((c) => c.reach.bottom).reduce(math.max);
      // As much air above the group as below it, give or take what hangs.
      expect(
        (top - (plan.boardHeight - bottom)).abs(),
        lessThan(EndMetrics.gapDealt + EndMetrics.insetTop),
      );
    });
  });

  group('the Hunter', () {
    test('every Hunter the vote took who took someone has a pick', () {
      for (final entry in endSamples.entries) {
        final plan = endPlan(entry.value);
        final chosen = plan.cards.where((c) => c.pickedByHunter).length;
        expect(plan.picks.length, chosen, reason: entry.key);
      }
    });
  });
}
