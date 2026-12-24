import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/features/game/domain/end_board.dart';
import 'package:midnight_village/features/game/domain/end_board_marks.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';

import '../../../helpers/end_board_plans.dart';
import '../../../helpers/end_board_rules.dart';
import '../../../helpers/outcome_samples.dart';

// The end board's layout (docs/specs/frontend/end-board.md, section 3), on
// every recorded results body and on the table sizes no recording has (the
// recordings widened, as `widened` does), at text sizes 1, 1.3 and 1.6. The
// measure is a plain stand-in for the serif (a name 8.4 a letter, a role 6.8 a
// letter, times the text size): the invariants hold whatever the letters
// measure, and the screen sweep (`end_board_pages.dart`) checks the drawn board on the real
// fonts.

/// Every two phones of a table, each with the board it draws.
Iterable<(EndBoardPlan, EndBoardPlan)> _pairs(
  Map<String, dynamic> results,
  List<int> ids,
) sync* {
  final plans = [for (final id in ids) endPlan(results, viewer: id)];
  for (final (i, a) in plans.indexed) {
    for (final b in plans.skip(i + 1)) {
      yield (a, b);
    }
  }
}

void main() {
  group('no card overlaps another, the lantern or the board\'s edge', () {
    for (final (name, plan) in everyEndPlan()) {
      test(name, () {
        final inner = Rect.fromLTWH(0, 0, plan.boardWidth, plan.boardHeight);
        final lantern = plan.lantern.deflate(8);
        for (final card in plan.cards) {
          expect(
            inner.contains(card.leaned.topLeft) &&
                inner.contains(card.leaned.bottomRight),
            isTrue,
            reason: '${card.name} leaves the board: ${card.leaned} in $inner',
          );
          // Everything pinned to it too (the tags, the ribbon, the seal).
          final reach = card.reach;
          expect(reach.left, greaterThanOrEqualTo(0), reason: card.name);
          expect(reach.top, greaterThanOrEqualTo(0), reason: card.name);
          expect(
            reach.right,
            lessThanOrEqualTo(plan.boardWidth),
            reason: card.name,
          );
          expect(
            reach.bottom,
            lessThanOrEqualTo(plan.boardHeight),
            reason: card.name,
          );
          expect(
            card.leaned.overlaps(lantern),
            isFalse,
            reason: '${card.name} under the lantern',
          );
          for (final part in [card.dealtRect, card.ribbonRect, card.sealRect]) {
            if (part != null) {
              expect(
                part.overlaps(lantern),
                isFalse,
                reason: '${card.name}\'s mark under the lantern',
              );
            }
          }
        }
        for (final a in plan.cards) {
          for (final b in plan.cards) {
            if (a.id >= b.id) continue;
            expect(
              a.leaned.overlaps(b.leaned),
              isFalse,
              reason: '${a.name} and ${b.name} overlap',
            );
          }
        }
      });
    }
  });

  group('what hangs on a card covers no other card, name or tag', () {
    for (final (name, plan) in everyEndPlan()) {
      test(name, () => expect(coverFaults(plan), isEmpty));
    }
  });

  group('the order and the rows', () {
    test('living winners, living losers, then the dead: the vote\'s, then '
        'the Hunter\'s pick', () {
      // results: Ana, Ben, Dev win and live; Cleo loses and lives; Fin (the
      // Hunter) is hanged and takes Esme.
      final plan = endPlan(recordedResults('results'));
      expect(
        [for (final c in plan.cards) c.name],
        ['Ana', 'Ben', 'Dev', 'Cleo', 'Fin', 'Esme'],
      );
      // Ben held the Troublemaker in the night (robbed from Dev, swapped on
      // to Ana): his card is as wide as that role too, so What happened can
      // turn it in place, and it is too wide beside the lantern: it changes
      // places with the next row's narrower card, Cleo (rule 3).
      expect(plan.rows, [
        [0, 3],
        [2, 1],
        [4, 5],
      ]);
      expect(plan.cards[4].hanged && plan.cards[5].hanged, isTrue);
      expect(plan.cards[5].pickedByHunter, isTrue);
      expect(plan.cards[4].pickedByHunter, isFalse);
    });

    test('a single living card joins the dead in the last row, the dead on '
        'the left', () {
      // results_werewolves_win: Fin is hanged; five live; the last living
      // card (a loser) stands beside Fin.
      final plan = endPlan(recordedResults('results_werewolves_win'));
      final last = plan.rows.last;
      expect(last.length, 2);
      expect(plan.cards[last[0]].hanged, isTrue);
      expect(plan.cards[last[1]].hanged, isFalse);
    });

    test('a tie: every hanged card is in the dead rows, each with its own '
        'strand', () {
      final plan = endPlan(recordedResults('results_tie'));
      final hanged = plan.cards.where((c) => c.hanged).toList();
      expect([for (final c in hanged) c.name], ['Cleo', 'Dev']);
      expect(hanged.every((c) => c.ribbonRect != null), isTrue);
      expect(hanged.every((c) => c.tags.isNotEmpty), isTrue);
      expect(
        plan.cards.where((c) => !c.hanged).every((c) => c.tags.isEmpty),
        isTrue,
      );
    });

    test('nobody hanged: no ribbon, and every card carries the one tag of '
        'whoever voted for it', () {
      final plan = endPlan(recordedResults('results_nobody_dies'));
      expect(plan.nobodyHanged, isTrue);
      expect(plan.cards.any((c) => c.hanged || c.ribbonRect != null), isFalse);
      expect(plan.cards.every((c) => c.tags.length == 1), isTrue);
      // Ana voted for Ben: Ben's tag is Ana's.
      expect(
        plan.cards.firstWhere((c) => c.name == 'Ben').tags.single.name,
        'Ana',
      );
    });

    test('no one wins the count: nobody hanged, the No one piece takes the '
        'hanged card\'s place with its four tags, no ribbon', () {
      // results_no_one_wins: Ana, Ben, Cleo and Dev voted for no one; Esme
      // for Dev, Fin for Cleo.
      final plan = endPlan(recordedResults('results_no_one_wins'));
      expect(plan.nobodyHanged, isTrue);
      final noOne = plan.cards.singleWhere((c) => c.noOne);
      expect(noOne.name, 'No one');
      expect(noOne.hanged, isFalse);
      expect(noOne.ribbonRect, isNull);
      expect(noOne.sealRect, isNull);
      expect(noOne.tags.map((t) => t.name).toSet(), {
        'Ana',
        'Ben',
        'Cleo',
        'Dev',
      });
      expect(plan.cards.last.noOne, isTrue, reason: 'in the dead\'s place');
      expect(plan.rows.last.first, plan.cards.length - 1, reason: 'left');
      // A vote for no one is no tag on any player.
      final tags = [
        for (final c in plan.cards)
          if (!c.noOne) ...c.tags.map((t) => t.name),
      ];
      expect(tags..sort(), ['Esme', 'Fin']);
    });

    test('no one tied with the top player: the player is hanged, the No one '
        'piece is placed last with its tags', () {
      // results_no_one_ties: Dev is hanged by Cleo and Esme; Ana and Dev
      // voted for no one; Ben for Esme, Fin for Ana.
      final plan = endPlan(recordedResults('results_no_one_ties'));
      expect(plan.nobodyHanged, isFalse);
      expect(plan.cards.where((c) => c.hanged).map((c) => c.name), ['Dev']);
      expect(plan.cards.last.noOne, isTrue);
      expect(plan.cards.last.ribbonRect, isNull);
      expect(plan.cards.last.tags.map((t) => t.name).toSet(), {'Ana', 'Dev'});
    });

    test('nobody voted for no one: no No one piece', () {
      for (final name in ['results', 'results_tie', 'results_nobody_dies']) {
        final plan = endPlan(recordedResults(name));
        expect(plan.cards.any((c) => c.noOne), isFalse, reason: name);
      }
    });

    test('a player who did not vote has no tag', () {
      final plan = endPlan(recordedResults('results_doppelganger'));
      // Dev, Esme, Fin, Gus and Hana did not vote: only Ana and Ben did.
      final tags = [for (final c in plan.cards) ...c.tags];
      expect(tags.map((t) => t.name).toSet(), {'Ana', 'Ben'});
      expect(plan.card(9).tags.length, 2);
    });

    test('the Hunter: the pick dies too, the slip hangs between them', () {
      final plan = endPlan(recordedResults('results'));
      final pick = plan.picks.single;
      expect(plan.card(pick.hunterId).name, 'Fin');
      expect(plan.card(pick.pickId).name, 'Esme');
      expect(pick.hunterName, 'Fin');
      expect(pick.slip.width, greaterThan(EndMetrics.slipRoom));
      // The pick's card carries no tags (it was not hanged by the vote).
      expect(plan.card(pick.pickId).tags, isEmpty);
      expect(plan.card(pick.hunterId).tags, isNotEmpty);
    });

    test('no Hunter, no slip', () {
      for (final name in [
        'results_tie',
        'results_three_players',
        'results_tanner_alone',
      ]) {
        expect(endPlan(recordedResults(name)).picks, isEmpty, reason: name);
      }
    });

    test('the dealt card shows only when the role changed', () {
      final results = recordedResults('results');
      int idOf(String name) =>
          (results['players'] as List).cast<Map>().firstWhere(
                (p) => p['display_name'] == name,
              )['player_id']
              as int;
      final plan = endPlan(results, viewer: idOf('Cleo'));
      // Ana was dealt the Seer and ends the Troublemaker; Cleo never moved.
      expect(plan.cards.firstWhere((c) => c.name == 'Ana').dealt, isNotNull);
      expect(plan.cards.firstWhere((c) => c.name == 'Cleo').dealt, isNull);
      // On Ana's own phone the head shows it, and says so once.
      final hers = endPlan(results, viewer: idOf('Ana'));
      expect(hers.cards.firstWhere((c) => c.name == 'Ana').dealt, isNull);
      expect(hers.head!.chain!.fit.shown.first, RoleId.seer);
    });

    test('a Doppelganger\'s face is the role she copied; the strip says '
        'Doppelganger', () {
      final plan = endPlan(recordedResults('results_doppelganger'));
      final ana = plan.cards.firstWhere((c) => c.name == 'Ana');
      expect(ana.face.displayName, 'Seer');
      expect(ana.strip.displayName, 'Doppelganger');
      expect(ana.dealt, isNull);
    });

    test('winners are larger than losers, and the Tanner who wins is a '
        'winner', () {
      final plan = endPlan(recordedResults('results_tanner_alone'));
      final dev = plan.cards.firstWhere((c) => c.name == 'Dev');
      final ana = plan.cards.firstWhere((c) => c.name == 'Ana');
      expect(dev.won, isTrue);
      expect(dev.portraitWidth, greaterThan(ana.portraitWidth));
      expect(dev.hanged, isTrue);
      expect(dev.lit, isFalse, reason: 'the pool lights the living only');
    });

    test('red paper is the Werewolf team\'s, won or lost', () {
      final plan = endPlan(recordedResults('results_werewolves_win'));
      expect(
        {for (final c in plan.cards) c.name: c.look}['Cleo'],
        EndCardLook.werewolfWon,
      );
      final lost = endPlan(recordedResults('results'));
      expect(
        lost.cards.firstWhere((c) => c.name == 'Cleo').look,
        EndCardLook.werewolfLost,
      );
    });

    test('the centre cards are the three nobody held', () {
      final plan = endPlan(recordedResults('results'));
      expect(
        [for (final r in plan.centre) r.displayName],
        ['Villager', 'Insomniac', 'Villager'],
      );
    });
  });

  group('sizes', () {
    test('winners 90, losers 64 at six and more; never smaller', () {
      for (final entry in endSamples.entries) {
        final n = (entry.value['players'] as List).length;
        if (n <= EndMetrics.growsUpTo) continue;
        final plan = endPlan(entry.value);
        expect(plan.growth, 1, reason: entry.key);
        for (final c in plan.cards) {
          expect(
            c.portraitWidth,
            c.won ? EndMetrics.winnerPortrait : EndMetrics.loserPortrait,
            reason: '${entry.key} ${c.name}',
          );
        }
      }
    });

    test('five or fewer: the cards grow, up to 1.3, while they fit', () {
      for (final name in ['results_three_players', 'results_five']) {
        // The last seat, whose card stayed: the cards have their room.
        final plan = endPlan(
          recordedResults(name),
          viewer: GameOutcome.fromJson(recordedResults(name)).seats.last.id,
          screen: endBig,
        );
        expect(plan.head!.moved, isFalse, reason: name);
        expect(plan.growth, greaterThan(1), reason: name);
        expect(plan.growth, lessThanOrEqualTo(EndMetrics.mostGrowth));
        expect(plan.scrolls, isFalse);
        for (final c in plan.cards) {
          final base = c.won
              ? EndMetrics.winnerPortrait
              : EndMetrics.loserPortrait;
          expect(c.portraitWidth / base, inInclusiveRange(1, plan.growth));
        }
      }
      // The rows that say how a card moved take that room: the cards grow into
      // what is left, on a phone tall enough, and are never smaller.
      final ana = recordedResults('results_five');
      expect(endPlan(ana).head!.moved, isTrue);
      expect(endPlan(ana, screen: endOwner).growth, greaterThan(1));
      for (final c in endPlan(ana, screen: endBig).cards) {
        expect(
          c.portraitWidth,
          greaterThanOrEqualTo(
            c.won ? EndMetrics.winnerPortrait : EndMetrics.loserPortrait,
          ),
        );
      }
      // On the short phone three players still grow as far as they fit.
      final short = endPlan(
        recordedResults('results_three_players'),
        screen: endShort,
      );
      expect(short.growth, greaterThanOrEqualTo(1));
    });

    test('7 or more scroll; 6 fit one screen at 390x844, and at 360x780 '
        'unless a hanged winner carries a strand or one has four tags', () {
      for (final n in [7, 8, 9, 10]) {
        final plan = endPlan(endTable(n < 8 ? 8 : n));
        expect(plan.scrolls, isTrue, reason: '$n');
      }
      for (final name in [
        'results',
        'results_tie',
        'results_nobody_dies',
        'results_werewolves_win',
        'results_tanner_alone',
        'results_moved_dead_card',
        'results_hunter_chain',
      ]) {
        final n = (recordedResults(name)['players'] as List).length;
        final plan = endPlan(recordedResults(name));
        final hangedWinner = plan.cards.any(
          (c) => c.hanged && c.won && c.tags.isNotEmpty,
        );
        // Spec section 3: six fit, except the rare table with a strand of four tags
        // and a dealt card in every row.
        final longest = plan.cards
            .map((c) => c.tags.length)
            .fold(0, (a, b) => a > b ? a : b);
        if (n == 6 && longest <= 3) {
          expect(
            endPlan(recordedResults(name), screen: endBig).scrolls,
            isFalse,
            reason: '$name at 390x844',
          );
        }
        if (n == 6 && longest <= 3 && !hangedWinner) {
          expect(plan.scrolls, isFalse, reason: name);
        }
      }
      final seven = widened(recordedResults('results'), add: 1);
      expect(endPlan(seven).scrolls, isTrue);
      expect(
        endPlan(widened(recordedResults('results'), add: 4)).scrolls,
        isTrue,
      );
    });

    test('when it scrolls and opens at the top, a card is cut by the bottom '
        'edge, unless that would push the hanged and their tags under it', () {
      for (final entry in endSamples.entries) {
        for (final screen in [endPhone, endBig, endShort]) {
          final plan = endPlan(entry.value, screen: screen);
          if (!plan.scrolls || plan.initialScroll > 0) continue;
          final edge = plan.seenAtTop;
          bool straddles(Rect r) => r.top < edge - 8 && r.bottom > edge + 4;
          final cut = plan.cards.any(
            (c) => straddles(c.rect) || c.tags.any((t) => straddles(t.rect)),
          );
          final hangedUnder = plan.cards.any(
            (c) =>
                c.hanged &&
                (c.rect.bottom > edge ||
                    c.tags.any((t) => t.rect.bottom > edge)),
          );
          expect(
            cut || hangedUnder,
            isTrue,
            reason: '${entry.key} on $screen: nothing cut',
          );
        }
      }
    });

    test('a board that scrolls and opens down it keeps no empty band between '
        'two rows (no air added for an edge it never opens at)', () {
      for (final (name, plan) in everyEndPlan()) {
        if (!plan.scrolls || plan.initialScroll == 0) continue;
        expect(
          _widestBand(plan),
          lessThanOrEqualTo(EndMetrics.gap + EndMetrics.mostSpare),
          reason: name,
        );
      }
    });

    test('the board is as tall as its window when it fits, taller when it '
        'scrolls', () {
      for (final (name, plan) in everyEndPlan()) {
        if (plan.scrolls) {
          expect(plan.boardHeight, greaterThan(plan.viewHeight), reason: name);
        } else {
          expect(plan.boardHeight, plan.viewHeight, reason: name);
        }
      }
    });

    test('a taller banner pushes the board down; the cards do not shrink', () {
      final two = endPlan(recordedResults('results'));
      final three = endPlan(recordedResults('results'), bannerHeight: 158);
      expect(three.boardTop, two.boardTop + 30);
      expect(three.viewHeight, two.viewHeight - 30);
      expect(three.cards.first.portraitWidth, two.cards.first.portraitWidth);
    });

    test('a short phone has less sky above the banner', () {
      expect(
        EndMetrics.bannerTopFor(640),
        lessThan(EndMetrics.bannerTopFor(780)),
      );
      expect(EndMetrics.bannerTopFor(780), EndMetrics.bannerTopTall);
      expect(EndMetrics.bannerTopFor(900), EndMetrics.bannerTopTall);
    });

    test('a tilted card\'s box is its corners turned, not a flat margin', () {
      const rect = Rect.fromLTWH(0, 0, 160, 100);
      final lean = EndMetrics.leanOf(rect.size, 3 * 3.14159265 / 180);
      // A wide card at 3 degrees leans out further down than across.
      expect(
        lean.height,
        closeTo((160 * 0.0523 + 100 * 0.9986 - 100) / 2, 0.05),
      );
      expect(lean.width, greaterThan(0));
      expect(EndMetrics.leaned(rect, 0), rect);
    });
  });

  group('long names', () {
    test('a 20-character name is whole, and alone in its row', () {
      final plan = endPlan(endTable(10, longNames: true));
      final long = plan.cards.firstWhere((c) => c.name.length == 20);
      expect(long.name, 'Rosalind Fairweather');
      // A name that does not fit a slot has a row of its own.
      final nameWidth =
          endMeasure(EndText.name, long.name) + EndMetrics.nameRoom;
      final slot = (plan.boardWidth - 2 * EndMetrics.insetX) / 2;
      if (nameWidth + 2 * EndMetrics.clear > slot) {
        expect(
          plan.rows.firstWhere((r) => r.contains(plan.cards.indexOf(long))),
          hasLength(1),
        );
      }
      expect(long.rect.width, greaterThanOrEqualTo(nameWidth - 0.01));
    });

    test('a one-word name of 20 letters, ten players, nobody leaves the '
        'board', () {
      final results = endTable(10);
      (results['players'] as List)
              .cast<Map<String, dynamic>>()[3]['display_name'] =
          'Wolfgangamadeusmozart';
      final plan = endPlan(results);
      final long = plan.cards.firstWhere((c) => c.name.length > 20);
      expect(
        plan.rows.firstWhere((r) => r.contains(plan.cards.indexOf(long))),
        hasLength(1),
      );
      expect(long.leaned.right, lessThanOrEqualTo(plan.boardWidth));
    });
  });

  group('the same on every phone', () {
    test('the tilt comes from the id: the same card leans the same way for '
        'every viewer and every screen', () {
      final results = recordedResults('results');
      final a = endPlan(results, viewer: 1);
      final b = endPlan(results, viewer: 6, screen: endBig);
      for (final c in a.cards) {
        expect(b.card(c.id).angle, c.angle);
      }
      expect(
        a.cards.any((c) => c.angle > 0) && a.cards.any((c) => c.angle < 0),
        isTrue,
      );
      for (final c in a.cards) {
        final limit = (c.hanged ? 3.0 : 2.0) * 3.1416 / 180 + 1e-6;
        expect(c.angle.abs(), lessThanOrEqualTo(limit));
      }
    });

    test(
      'who is looking moves no card, on phones whose heads are as tall: only '
      'the seal, the banner and the head\'s words differ',
      () {
        for (final entry in endSamples.entries) {
          final ids = [
            for (final p in entry.value['players'] as List)
              (p as Map)['player_id'] as int,
          ];
          for (final (first, last) in _pairs(entry.value, ids)) {
            if (first.head!.bottom != last.head!.bottom) continue;
            if (first.fit != last.fit) {
              // A fit step one phone's seal would spoil (the Hunter's slip has
              // nowhere clean beside it) is not taken on that phone: the hard
              // rule never bends. Nothing else differs.
              final (loose, tight) =
                  EndFit.levels.indexOf(first.fit) <
                      EndFit.levels.indexOf(last.fit)
                  ? (first, last)
                  : (last, first);
              final spoilt = loose.refused.firstWhere(
                (p) => p.fit == tight.fit,
              );
              expect(
                coverFaults(spoilt).any((f) => f.contains('seal')),
                isTrue,
                reason: '${entry.key}: the phones differ in fit, not by a seal',
              );
              continue;
            }
            expect(first.rows, last.rows, reason: entry.key);
            for (final c in first.cards) {
              expect(last.card(c.id).rect, c.rect, reason: entry.key);
              expect(
                [for (final t in last.card(c.id).tags) t.rect],
                [for (final t in c.tags) t.rect],
              );
            }
            for (final plan in [first, last]) {
              expect(
                plan.cards.where((c) => c.sealRect != null).single.id,
                plan.cards.where((c) => c.you).single.id,
              );
            }
          }
        }
      },
    );

    test('a head that tells of moves only pushes the board down: every phone '
        'has the same rows, and the same places across while the cards are as '
        'big', () {
      var pushed = 0;
      for (final entry in endSamples.entries) {
        final ids = [
          for (final p in entry.value['players'] as List)
            (p as Map)['player_id'] as int,
        ];
        for (final (a, b) in _pairs(entry.value, ids)) {
          expect(a.rows, b.rows, reason: entry.key);
          if (a.head!.bottom == b.head!.bottom) continue;
          if (a.fit != b.fit || a.growth != b.growth) continue;
          final (high, low) = a.head!.bottom < b.head!.bottom ? (a, b) : (b, a);
          for (final c in high.cards) {
            final other = low.card(c.id).rect;
            expect(other.left, closeTo(c.rect.left, 0.01), reason: entry.key);
            expect(other.width, closeTo(c.rect.width, 0.01), reason: entry.key);
            expect(
              other.height,
              closeTo(c.rect.height, 0.01),
              reason: entry.key,
            );
            expect(other.top, greaterThan(c.rect.top), reason: entry.key);
          }
          pushed++;
        }
      }
      expect(pushed, greaterThan(20));
    });

    test('the same results, the same plan', () {
      final a = endPlan(recordedResults('results_tie'));
      final b = endPlan(recordedResults('results_tie'));
      expect(
        [for (final c in a.cards) c.rect],
        [for (final c in b.cards) c.rect],
      );
    });
  });

  group('the stamp and the crook', () {
    for (final (name, plan) in everyEndPlan()) {
      test('just under the name, centred unless the seal is in the way, '
          'no smaller than the floor, clear of the name, strip, seal, '
          'ribbon: $name', () {
        for (final card in plan.cards.where((c) => !c.noOne)) {
          final word = card.wordRect!;
          expect(
            word.top,
            greaterThanOrEqualTo(card.rect.top + card.header),
            reason: '${card.name}: $word on ${card.rect}',
          );
          expect(
            word.top,
            lessThan(card.portrait.bottom),
            reason: '${card.name}: $word on ${card.rect}',
          );
          if (card.sealRect == null) {
            expect(
              word.center.dx,
              closeTo(card.rect.center.dx, 0.01),
              reason: card.name,
            );
          }
          expect(word.overlaps(card.nameText), isFalse, reason: card.name);
          expect(word.overlaps(card.stripUpright), isFalse, reason: card.name);
          for (final part in [
            card.sealRect,
            card.ribbonDrawn,
            card.dealtRect,
          ]) {
            if (part != null) {
              expect(
                card.wordDrawn!.overlaps(part),
                isFalse,
                reason: card.name,
              );
            }
          }
          expect(card.crook.abs(), lessThanOrEqualTo(5 * math.pi / 180 + 1e-9));
          if (card.crook != 0 && card.angle != 0) {
            expect(card.crook.sign, card.angle.sign, reason: card.name);
          }
        }
      });
    }

    test(
      'a mark set brings the viewer\'s own card whole into view, from '
      'either end of a board that scrolls, and moves nothing it need not',
      () {
        var scrolling = 0;
        for (final (name, plan) in everyEndPlan()) {
          final you = plan.cards.firstWhere((c) => c.you).reach;
          final most = plan.boardHeight - plan.viewHeight;
          if (!plan.scrolls) {
            expect(youInView(plan, 0), 0, reason: name);
            continue;
          }
          scrolling++;
          for (final from in [0.0, most]) {
            final at = youInView(plan, from);
            expect(at, inInclusiveRange(0, most), reason: name);
            final seen = Rect.fromLTRB(
              0,
              at + EndMetrics.roof,
              plan.screen.width,
              at + plan.viewHeight - EndMetrics.lip,
            ).inflate(0.5);
            // Under the eave at the board's very top, or the lip at its end,
            // as the board was laid out: no scroll shows more.
            final reachable =
                you.top - EndMetrics.roof >= 0 &&
                you.bottom + EndMetrics.lip - plan.viewHeight <= most;
            if (reachable && you.height <= seen.height - 1) {
              expect(
                seen.top <= you.top && seen.bottom >= you.bottom,
                isTrue,
                reason: '$name from $from: $you in $seen',
              );
            }
          }
          final still = youInView(plan, youInView(plan, 0));
          expect(still, youInView(plan, 0), reason: name);
        }
        expect(scrolling, greaterThan(0));
      },
    );
  });

  group('the foot', () {
    test('the host has What happened, Leave, Play again; a guest has Leave, '
        'their mark and who starts the next game', () {
      final host = endPlan(recordedResults('results'), host: true);
      expect(host.foot.host, isTrue);
      expect(host.foot.whatHappened, isTrue);
      final guest = endPlan(recordedResults('results'), host: false);
      expect(guest.foot.host, isFalse);
      expect(guest.foot.hostName, 'Ana');
    });
  });
}

/// The most open air between two rows of [plan]: from the lowest thing the
/// upper row holds (a card, a tag) to the highest the lower row holds up (a
/// card, its dealt card, its ribbon).
double _widestBand(EndBoardPlan plan) {
  var most = 0.0;
  for (var r = 0; r + 1 < plan.rows.length; r++) {
    final above = [for (final i in plan.rows[r]) plan.cards[i]];
    final below = [for (final i in plan.rows[r + 1]) plan.cards[i]];
    final bottom = [
      for (final a in above) ...[
        a.lies.bottom,
        for (final t in a.tags) t.rect.bottom,
      ],
    ].fold(0.0, math.max);
    final top = [
      for (final b in below) ...[
        b.lies.top,
        if (b.dealtRect case final d?) d.top,
        if (b.ribbonDrawn case final d?) d.top,
      ],
    ].fold(double.infinity, math.min);
    most = math.max(most, top - bottom);
  }
  return most;
}
