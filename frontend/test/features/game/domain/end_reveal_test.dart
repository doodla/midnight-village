import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/features/game/domain/end_board_cards.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';
import 'package:midnight_village/features/game/domain/end_reveal.dart';

import '../../../helpers/end_board_plans.dart';
import '../../../helpers/outcome_samples.dart';

// The reveal's timeline (docs/specs/frontend/end-board.md, section 8): on every
// recorded results body and the widened ten-player tables, at three phone
// sizes and three text sizes (`everyEndPlan`), and beat by beat on the
// samples that each show one case: one hanged, nobody, a tie, the Hunter's
// second death, the Tanner, three players and ten.

int ms(Duration d) => d.inMilliseconds;

EndReveal revealFor(String sample, {Size screen = endPhone}) =>
    revealOf(endPlan(endSamples[sample]!, screen: screen));

Duration allUpOf(EndReveal r) =>
    r.all(RevealBeat.turn).map((s) => s.end).reduce((a, b) => a > b ? a : b);

void main() {
  group('on a low window', () {
    for (final (screen, foot) in endLow) {
      for (final MapEntry(key: name, value: results) in {
        ...endSamples,
        ...endThreeDead(),
      }.entries) {
        for (final scale in [1.0, 1.3]) {
          test('$name at $screen, text $scale: each card up is whole over '
              '"Play again", HANGED under it, no name smaller', () {
            final plan = endPlan(
              results,
              screen: screen,
              foot: foot,
              scale: scale,
            );
            final deep = screen.height - endPlayUp - plan.boardTop;
            final r = revealOf(plan, playAt: deep);
            if (r.dead.isEmpty) return;
            // Three long names on the lowest window share it in two rows, a
            // little smaller: still over the 14 their 16 may shrink to.
            final least = r.dead.length == 3 && name.endsWith('long')
                ? (scale == 1 ? 0.94 : 0.84)
                : 0.999;
            final room = Rect.fromLTRB(
              0,
              r.scroll - EndMetrics.bannerBelow,
              plan.boardWidth,
              r.scroll + deep,
            );
            for (var wave = 0; wave < r.big[r.dead.first]!.length; wave++) {
              final up = <int, Rect>{};
              for (final id in r.dead) {
                final at = r.big[id]!;
                final from = r.big[r.dead.first]!.length - at.length;
                if (wave < from) continue;
                final card = EndMetrics.leaned(at[wave - from], r.bigTurn[id]!);
                expect(
                  room.expandToInclude(card),
                  room,
                  reason: '${plan.card(id).name} at $card leaves $room',
                );
                for (final MapEntry(key: other, value: there) in up.entries) {
                  expect(there.overlaps(card), isFalse, reason: '$id, $other');
                }
                up[id] = card;
                expect(
                  at[wave - from].width,
                  greaterThanOrEqualTo(r.twin.size.width * least),
                  reason: '${plan.card(id).name}: its name is smaller',
                );
              }
              for (final MapEntry(key: id, value: stamp) in r.stamps.entries) {
                final card = r.big[id]![wave];
                final share = card.width / r.big[id]!.first.width;
                final hangs = EndMetrics.leaned(
                  (stamp.hangs.topLeft * share + card.topLeft) &
                      stamp.hangs.size * share,
                  r.bigTurn[id]!,
                );
                expect(room.expandToInclude(hangs), room, reason: 'HANGED');
                expect(stamp.hangs.top, greaterThan(card.height / share * .97));
                for (final other in up.entries) {
                  if (other.key == id) continue;
                  expect(
                    hangs.deflate(3).overlaps(other.value),
                    isFalse,
                    reason: 'HANGED on the next card',
                  );
                }
              }
            }
            if (r.dead.length == 1 && scale == 1) {
              expect(r.big.values.single.single.height, greaterThan(145));
            }
          });
        }
      }
    }
  });

  group('on every board', () {
    for (final (name, plan) in everyEndPlan()) {
      test(name, () {
        final r = revealOf(plan);
        // Every death, the Hunter's picks too: each gets its own beat.
        final hanged = [
          for (final c in plan.cards)
            if (c.hanged && !c.pickedByHunter) c,
          for (final c in plan.cards)
            if (c.hanged && c.pickedByHunter) c,
        ];
        expect(r.dead, [for (final c in hanged) c.id]);
        // Every card turns exactly once, and the reveal ends when its last
        // beat does.
        for (final c in plan.cards) {
          expect(
            r.all(RevealBeat.turn, card: c.id),
            hasLength(1),
            reason: c.name,
          );
        }
        final last = r.spans.map((s) => s.end).reduce((a, b) => a > b ? a : b);
        expect(r.total, last);
        expect(r.spans.every((s) => s.start >= Duration.zero), isTrue);
        // A knock as each stamp lands (a thud), or one light one as the
        // banner unrolls when nobody hangs; all inside the reveal.
        expect(
          r.knocks,
          hasLength(
            hanged.isEmpty ? 1 : hanged.where((c) => !c.pickedByHunter).length,
          ),
        );
        for (final k in r.knocks) {
          expect(ms(k), inInclusiveRange(0, ms(r.total)));
        }
        expect(r.thud, hanged.isNotEmpty);
        // Short, from the first card's start: all up within two seconds
        // however many the vote hanged, a second more for each Hunter's
        // friend after it, a second and a half for nobody.
        final taken = {for (final s in r.all(RevealBeat.aside)) s.start};
        expect(
          ms(allUpOf(r) - Motion.newsFrom),
          lessThanOrEqualTo(hanged.isEmpty ? 1400 : 1860 + 1000 * taken.length),
        );
        // The seats never move: from the first frame the board stands where
        // the settled board opens, and nothing scrolls.
        expect(r.scroll, plan.scrolls ? plan.initialScroll : 0);
        // One size at the start: every back's portrait as wide as the least,
        // each back inside its card and centred on it, and as tall as every
        // other (a back says nothing of who won or who hangs).
        final least = plan.cards.map((c) => c.portraitWidth).reduce(math.min);
        expect(r.backPortrait, least);
        final heights = {
          for (final c in plan.cards) r.backs[c.id]!.height.toStringAsFixed(3),
        };
        expect(heights, hasLength(1));
        for (final c in plan.cards) {
          final back = r.backs[c.id]!;
          expect((back.center - c.rect.center).distance, lessThan(0.01));
          expect(back.width, lessThanOrEqualTo(c.rect.width + 0.01));
          expect(back.width, greaterThanOrEqualTo(least));
        }
        // The banner unrolls once.
        expect(r.all(RevealBeat.banner), hasLength(1));
        if (hanged.isEmpty) return;

        final view = Rect.fromLTWH(
          0,
          r.scroll,
          plan.boardWidth,
          plan.seenAtTop,
        );
        final top = hanged
            .map((c) => c.leaned.top)
            .reduce((a, b) => a < b ? a : b);
        final bottom = hanged
            .map((c) => c.leaned.bottom)
            .reduce((a, b) => a > b ? a : b);
        final voted = hanged.where((c) => !c.pickedByHunter).toList();
        final home = r.of(RevealBeat.drop, card: hanged.first.id)!;
        for (final c in hanged) {
          expect(
            c.leaned.top,
            greaterThanOrEqualTo(view.top - 0.01),
            reason: c.name,
          );
          if (bottom - top <= view.height) {
            expect(
              c.leaned.bottom,
              lessThanOrEqualTo(view.bottom + 0.01),
              reason: '${c.name} below the lip',
            );
          }
          // Big and whole in the window wherever it stands while it is up,
          // and never smaller than in its slot; every twin of one size, as
          // wide as the widest back of the dead.
          expect((r.up[c.id]!.center - c.rect.center).distance, lessThan(.01));
          expect(r.up[c.id]!.width, closeTo(r.twin.size.width, 0.01));
          expect(r.up[c.id]!.height, closeTo(r.twin.size.height, 0.01));
          expect(
            r.twin.size.width,
            greaterThanOrEqualTo(r.backs[c.id]!.width - 0.01),
          );
          expect(
            r.big[c.id],
            hasLength(1 + r.all(RevealBeat.aside, card: c.id).length),
          );
          for (final big in r.big[c.id]!) {
            expect(big.width, greaterThanOrEqualTo(c.rect.width - 0.01));
            expect(
              view.contains(big.topLeft) && view.contains(big.bottomRight),
              isTrue,
              reason: '${c.name} big at $big leaves the window $view',
            );
          }
          // Up face down, then the turn, then the way home with the others.
          final lift = r.of(RevealBeat.lift, card: c.id)!;
          final turn = r.turnOf(c.id);
          expect(turn.start, greaterThanOrEqualTo(lift.end));
          expect(turn.end, lessThan(home.start));
          expect(r.of(RevealBeat.drop, card: c.id)!.start, home.start);
        }
        // HANGED lands on the back of each card the vote hanged, with a
        // knock, before any card turns; it stays on it until all go home.
        expect(
          {for (final s in r.all(RevealBeat.stamp)) s.card},
          {for (final c in voted) c.id},
        );
        expect(r.knocks, [for (final s in r.all(RevealBeat.stamp)) s.end]);
        for (final c in voted) {
          final stamp = r.of(RevealBeat.stamp, card: c.id)!;
          expect(
            stamp.start,
            greaterThanOrEqualTo(r.of(RevealBeat.lift, card: c.id)!.end),
          );
          for (final c in plan.cards) {
            expect(r.turnOf(c.id).start, greaterThanOrEqualTo(stamp.end));
          }
          expect(r.of(RevealBeat.unstamp, card: c.id)!.start, home.start);
        }
        // Whoever a Hunter took comes up once that Hunter is face up.
        for (final p in plan.picks.where(
          (p) => hanged.any((c) => c.id == p.pickId && c.pickedByHunter),
        )) {
          final lift = r.of(RevealBeat.lift, card: p.pickId)!;
          expect(lift.start, greaterThan(r.turnOf(p.hunterId).end));
          final tie = r.of(RevealBeat.tie, card: p.pickId)!;
          expect((tie.start, tie.end), (lift.start, lift.end));
        }
        // The rest turn while the dead go home, never before.
        for (final c in plan.cards.where((c) => !hanged.contains(c))) {
          expect(r.turnOf(c.id).start, greaterThan(home.start));
        }
      });
    }
  });

  group('what gives a role or a team away waits for the faces', () {
    for (final (name, plan) in everyEndPlan()) {
      test(name, () {
        final r = revealOf(plan);
        final faceUp = {for (final c in plan.cards) c.id: r.turnOf(c.id).end};
        final all = faceUp.values.reduce((a, b) => a > b ? a : b);
        final deaths = [for (final id in r.dead) faceUp[id]!];
        // The winners' sizes, the lantern's pool on them, the dealt cards
        // and the tags.
        for (final kind in [
          RevealBeat.grow,
          RevealBeat.pool,
          RevealBeat.tags,
        ]) {
          expect(
            r.of(kind)!.start,
            greaterThanOrEqualTo(all),
            reason: kind.name,
          );
        }
        // The banner says who won, which the dead decide.
        for (final up in deaths) {
          expect(r.of(RevealBeat.banner)!.start, greaterThanOrEqualTo(up));
        }
        // The ribbon and the Hunter's slip hang on a card that is face up.
        for (final kind in [RevealBeat.ribbon, RevealBeat.pick]) {
          for (final s in r.all(kind)) {
            expect(s.start, greaterThanOrEqualTo(faceUp[s.card]!));
          }
        }
        // Up and face down, one card is as another: which way it is turned
        // and how wide it is say only its place.
        final voted = {
          for (final id in r.dead)
            if (r.of(RevealBeat.stamp, card: id) != null)
              r.big[id]!.first.width.toStringAsFixed(2),
        };
        expect(voted.length, lessThanOrEqualTo(1));
        // The still pictures hold to it too.
        for (final still in r.stills) {
          expect(still.stands, lessThanOrEqualTo(r.total));
          for (final c in plan.cards) {
            final turn = r.turnOf(c.id);
            if (turn.at(still.stands) > 0) {
              expect(
                still.from,
                greaterThanOrEqualTo(turn.start),
                reason: '${c.name} at ${ms(still.from)}',
              );
              expect(turn.at(still.stands), 1, reason: 'half turned');
            }
          }
        }
      });
    }
  });

  test('one hanged: up face down, HANGED and the knock, the turn, the banner, '
      'home, the rows', () {
    final r = revealFor('results_moved_dead_card');
    String beats(RevealBeat kind) => r.all(kind).join('; ');
    expect(beats(RevealBeat.hold), 'hold 0+300');
    expect(beats(RevealBeat.lift), matches(r'^lift #\d+ 300\+260$'));
    expect(beats(RevealBeat.stamp), matches(r'^stamp #\d+ 610\+90$'));
    expect(r.turnOf(r.dead.single).toString(), endsWith('700+260'));
    expect(beats(RevealBeat.banner), 'banner 960+340');
    expect(beats(RevealBeat.drop), matches(r'^drop #\d+ 1500\+260$'));
    expect(r.knocks.map(ms), [700]);
    expect(r.thud, isTrue);
    final rows = {
      for (final s in r.all(RevealBeat.turn))
        if (s.row != null) s.row!: ms(s.start),
    };
    final starts = rows.values.toList();
    expect(starts.first, 1560);
    for (var i = 1; i < starts.length; i++) {
      expect(starts[i] - starts[i - 1], ms(Motion.othersRow));
    }
    expect(ms(r.of(RevealBeat.middle)!.start), starts.last);
    expect(ms(r.of(RevealBeat.tags)!.start), starts.last + ms(Motion.settle));
    expect(r.stills.map((s) => (ms(s.from), ms(s.stands))), [
      (0, 0),
      (700, 700),
      (960, 1300),
      (ms(allUpOf(r)), ms(r.total)),
    ]);
  });

  test('nobody hanged: the banner first with the light knock, then every card '
      'turns, the Werewolves last', () {
    final plan = endPlan(endSamples['results_nobody_dies']!);
    final r = revealOf(plan);
    for (final kind in [
      RevealBeat.dim,
      RevealBeat.lift,
      RevealBeat.stamp,
      RevealBeat.drop,
      RevealBeat.ribbon,
    ]) {
      expect(r.all(kind), isEmpty, reason: kind.name);
    }
    expect(r.big, isEmpty);
    expect(r.thud, isFalse);
    final banner = r.of(RevealBeat.banner)!;
    expect(banner.start, Motion.newsFrom);
    expect(r.knocks, [banner.start]);
    final wolves = [
      for (final c in plan.cards)
        if (c.face == RoleId.werewolf) c.id,
    ];
    expect(wolves, isNotEmpty);
    for (final c in plan.cards) {
      expect(r.turnOf(c.id).start, greaterThan(banner.end));
      if (wolves.contains(c.id)) continue;
      for (final wolf in wolves) {
        expect(r.turnOf(c.id).start, lessThan(r.turnOf(wolf).start));
      }
    }
    expect(r.stills, hasLength(3));
  });

  test('two hanged: up together side by side, the second a short stagger '
      'behind, home at the time one goes home', () {
    final plan = endPlan(endSamples['results_tie']!);
    final r = revealOf(plan);
    final [a, b] = r.dead;
    RevealSpan of(RevealBeat kind, int id) => r.of(kind, card: id)!;
    for (final kind in [RevealBeat.lift, RevealBeat.stamp]) {
      expect(of(kind, b).start - of(kind, a).start, Motion.press);
    }
    expect(r.knocks, hasLength(2));
    expect(r.big[a]!.single.overlaps(r.big[b]!.single), isFalse);
    expect(r.big[a]!.single.width, closeTo(r.big[b]!.single.width, 0.01));
    expect(r.bigTurn[a]! * r.bigTurn[b]!, lessThan(0));
    final one = revealFor('results_moved_dead_card');
    expect(
      r.of(RevealBeat.drop)!.start,
      one.of(RevealBeat.drop)!.start,
      reason: 'the same total time as one',
    );
  });

  test('the Hunter: alone first, then he moves over and the friend he took '
      'comes up beside him without HANGED, the twine between them', () {
    final plan = endPlan(endSamples['results']!);
    final p = plan.picks.single;
    final r = revealOf(plan);
    expect(r.dead, [p.hunterId, p.pickId]);
    expect(r.knocks, hasLength(1));
    expect(r.of(RevealBeat.stamp, card: p.pickId), isNull);
    final aside = r.of(RevealBeat.aside, card: p.hunterId)!;
    final lift = r.of(RevealBeat.lift, card: p.pickId)!;
    expect(ms(aside.start), 1350);
    expect(ms(lift.start), 1440);
    expect(ms(lift.end - r.knocks.single), 1000);
    expect(r.big[p.hunterId], hasLength(2));
    expect(r.bigAt(p.hunterId, aside.start), r.big[p.hunterId]!.first);
    expect(r.bigAt(p.hunterId, aside.end), r.big[p.hunterId]!.last);
    expect(r.big[p.hunterId]!.last.overlaps(r.big[p.pickId]!.single), isFalse);
    expect(ms(r.of(RevealBeat.tie, card: p.pickId)!.start), 1440);
    expect(
      r.of(RevealBeat.unstamp, card: p.hunterId)!.start,
      r.of(RevealBeat.drop, card: p.hunterId)!.start,
    );
    final pick = r.of(RevealBeat.pick, card: p.pickId)!;
    expect(pick.start, r.of(RevealBeat.drop, card: p.pickId)!.end);
    expect(pick.end, lessThanOrEqualTo(r.total));
  });

  test('a chain of Hunters: each friend taken comes up after the Hunter who '
      'took them is face up', () {
    // No recorded game has it: the friend the Hunter took holds a Hunter too
    // and took Dev.
    final plan = endPlan(
      offContractResults(
        'results_hunter_chain',
        offContract: true,
        edit: (results) {
          final players = (results['players'] as List)
              .cast<Map<String, dynamic>>();
          Map<String, dynamic> named(String n) =>
              players.firstWhere((p) => p['display_name'] == n);
          final dev = named('Dev')['player_id'];
          named('Cleo')
            ..['original_role'] = 'Hunter'
            ..['final_role'] = 'Hunter'
            ..['vote_target_id'] = dev;
          named('Dev')
            ..['is_eliminated'] = true
            ..['elimination_reason'] = 'hunter_chain';
          (results['eliminated_players'] as List).add({
            'player_id': dev,
            'display_name': 'Dev',
            'role': 'Villager',
            'elimination_reason': 'hunter_chain',
          });
        },
      ),
    );
    final r = revealOf(plan);
    expect(
      [for (final id in r.dead) plan.card(id).name],
      ['Fin', 'Cleo', 'Dev'],
    );
    expect(r.knocks, hasLength(1));
    for (var i = 1; i < r.dead.length; i++) {
      expect(
        r.of(RevealBeat.lift, card: r.dead[i])!.start,
        greaterThan(r.turnOf(r.dead[i - 1]).end),
      );
    }
    expect(r.big[r.dead.first], hasLength(3));
    expect(r.of(RevealBeat.banner)!.start, r.turnOf(r.dead.last).end);
  });

  test('the Tanner hanged alone: one lift and the thud', () {
    final r = revealFor('results_tanner_alone');
    expect(r.all(RevealBeat.lift), hasLength(1));
    expect(r.thud, isTrue);
  });

  test('three players: the backs have one portrait size, the hanged comes up '
      'big', () {
    final plan = endPlan(endSamples['results_three_players']!);
    final r = revealOf(plan);
    for (final c in plan.cards) {
      expect(
        r.backs[c.id]!.height,
        lessThanOrEqualTo(c.rect.height),
        reason: c.name,
      );
    }
    for (final s in r.all(RevealBeat.lift)) {
      final c = plan.card(s.card!);
      expect(r.big[c.id]!.first.width / c.rect.width, greaterThan(1.5));
    }
  });

  test('ten players on a short phone: the board stands where it opens from '
      'the first frame, and the rows close up', () {
    final plan = endPlan(endSamples['doppelganger_10_long']!, screen: endShort);
    expect(plan.scrolls, isTrue);
    final r = revealOf(plan);
    expect(r.scroll, plan.initialScroll);
    expect(
      r.all(RevealBeat.turn).map((s) => s.row).toSet().length,
      greaterThanOrEqualTo(4),
    );
  });

  test('RevealSpan.at runs 0 to 1 over its length', () {
    const s = RevealSpan(
      RevealBeat.hold,
      Duration(milliseconds: 100),
      Duration(milliseconds: 200),
    );
    expect(s.at(Duration.zero), 0);
    expect(s.at(const Duration(milliseconds: 200)), 0.5);
    expect(s.at(const Duration(seconds: 1)), 1);
    expect(outcomeOf(recordedResults('results')).seats, isNotEmpty);
  });

  test('EndReveal.at is 1 for a beat that is not there', () {
    final r = revealFor('results_nobody_dies');
    expect(r.at(RevealBeat.lift, Duration.zero), 1);
    expect(r.anyHanged, isFalse);
    final EndCard any = endPlan(endSamples['results_nobody_dies']!).cards.first;
    expect(r.turnOf(any.id).kind, RevealBeat.turn);
    expect(r.isUp(any.id, Duration.zero), isFalse);
  });
}
