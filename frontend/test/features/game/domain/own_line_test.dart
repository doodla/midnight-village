import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/features/game/domain/end_story.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/domain/my_card.dart';
import 'package:midnight_village/features/game/domain/night_timeline.dart';
import 'package:midnight_village/features/game/domain/own_line.dart';

import '../../../helpers/end_board_plans.dart';
import '../../../helpers/outcome_samples.dart';

// The one line about a player's own card (`ownLineOf`), on every recorded
// game with a night told, for every seat: which form it takes, what it says,
// and that it is one line on every phone and text size.

const _nameLine = 20.0;
const _roleLine = 15.0;

/// The line of the player [name] (or in seat [seat]) of [outcome] on a phone
/// [width] across at text size [scale].
OwnLine lineOf(
  GameOutcome outcome, {
  String? name,
  int seat = 0,
  double width = 360,
  double scale = 1,
  Map<int, String> named = const {},
}) {
  final id = name == null
      ? outcome.seats[seat].id
      : outcome.seats.firstWhere((s) => s.name == name).id;
  final names = {for (final s in outcome.seats) s.id: s.name, ...named};
  return ownLineOf(
    myCardOf(endStoryOf(outcome)!, id)!,
    viewerId: id,
    names: (id) => names[id]!,
    room: width - 16,
    nameLine: _nameLine * scale,
    roleLine: _roleLine * scale,
    least: 1 / scale,
    measure: (kind, text) => endMeasure(kind, text) * scale,
  );
}

final _told = toldResults();

void main() {
  test('stayed, one swap or folded, and both end cards: as the server has '
      'them', () {
    final kinds = <OwnLineKind>{};
    for (final MapEntry(key: name, value: body) in _told.entries) {
      final outcome = outcomeOf(body);
      for (final (i, seat) in outcome.seats.indexed) {
        final served = servedCardsOf(body, seat.id);
        final line = lineOf(outcome, seat: i);
        kinds.add(line.kind);
        final why = '$name, ${seat.name}';
        final n = served.length - 1;
        expect(line.kind, switch (n) {
          0 => OwnLineKind.stayed,
          1 => OwnLineKind.swap,
          _ => OwnLineKind.folded,
        }, reason: why);
        expect(line.count, n > 1 ? '$n swaps' : null, reason: why);
        final cards = outcome.timeline!.cards;
        expect(line.held!.face.strip, cards[served.last]!.role, reason: why);
        if (n == 0) continue;
        expect(line.dealt!.face.strip, cards[served.first]!.role, reason: why);
      }
    }
    expect(kinds, OwnLineKind.values.toSet());
  });

  test('one line, across every phone, at every text size', () {
    for (final MapEntry(key: name, value: body) in _told.entries) {
      final outcome = outcomeOf(body);
      for (var i = 0; i < outcome.seats.length; i++) {
        for (final width in [360.0, 390.0, 412.0]) {
          for (final scale in [1.0, 1.3, 1.6]) {
            final line = lineOf(outcome, seat: i, width: width, scale: scale);
            final why = '$name, seat $i, $width at $scale: ${line.kind}';
            expect(line.width, lessThanOrEqualTo(width - 16), reason: why);
            // As tall as one small card and the paper round it, all three.
            expect(
              line.height,
              line.held!.size.height + 2 * OwnLineMetrics.down,
              reason: why,
            );
            expect(
              line.height,
              lessThanOrEqualTo(48 + _roleLine * (scale - 1)),
              reason: why,
            );
            expect(line.share * scale, greaterThanOrEqualTo(1 - 1e-9));
            // The doer's face goes before your own does.
            if (line.kind == OwnLineKind.swap && line.doerFaced) {
              expect(line.faced, isTrue, reason: why);
            }
          }
        }
      }
    }
  });

  test('who did it: a third player, the other one, or you', () {
    final five = outcomeOf(recordedResults('results'));
    // Dev was robbed by Ben: the other one did it, and is named once.
    final dev = lineOf(five, name: 'Dev');
    expect(dev.doer!.lines, ['Ben']);
    expect(dev.other, isNull);
    // Ana was swapped with Ben by Dev.
    final ana = lineOf(five, name: 'Ana');
    expect(ana.doer!.lines, ['Dev']);
    expect(ana.other!.lines, ['Ben']);
  });

  test('"swapped" stands with whoever else swapped you, and with nobody when '
      'you did', () {
    final seen = <(TimelineAction, RoleId, String)>{};
    for (final MapEntry(key: name, value: body) in _told.entries) {
      final outcome = outcomeOf(body);
      final timeline = outcome.timeline!;
      for (final (i, seat) in outcome.seats.indexed) {
        final line = lineOf(outcome, seat: i);
        if (line.kind != OwnLineKind.swap) continue;
        final why = '$name, ${seat.name}';
        expect(line.swapped, line.doer != null, reason: why);
        // The recording's own word for the step that moved this card.
        final dealt = timeline.dealt.players[seat.id];
        final step = timeline.steps.firstWhere(
          (s) => s.positionsAfter.players[seat.id] != dealt,
        );
        expect(line.doer == null, step.actors.contains(seat.id), reason: why);
        expect(
          line.doer != null && line.other != null,
          step.action == TimelineAction.swapOthers,
          reason: why,
        );
        expect(
          line.other?.lines.join(' ') == EndCopy.middleCard,
          step.action == TimelineAction.swapWithCenter,
          reason: why,
        );
        seen.add((
          step.action,
          line.role!,
          line.doer == null ? 'you' : 'another',
        ));
      }
    }
    expect(seen, {
      for (final role in [RoleId.robber, RoleId.doppelganger])
        for (final by in ['you', 'another'])
          (TimelineAction.swapWithPlayer, role, by),
      for (final role in [RoleId.troublemaker, RoleId.doppelganger])
        (TimelineAction.swapOthers, role, 'another'),
      for (final role in [RoleId.drunk, RoleId.doppelganger])
        (TimelineAction.swapWithCenter, role, 'you'),
    });
  });

  test(
    'long names are whole: the doer\'s face gives way to them, and before your own',
    () {
      final ten = outcomeOf(recordedResults('results_ten_moved'));
      final line = lineOf(ten, name: 'Maximiliano');
      expect(line.kind, OwnLineKind.swap);
      expect(line.doer!.lines.join(' '), 'Christopher');
      expect(line.other!.lines.join(' '), 'Rosalind Fairweather');
      expect(line.other!.lines.length, lessThanOrEqualTo(2));
      expect((line.doerFaced, line.faced), (false, true));
      expect(lineOf(ten, name: 'Annabelle Whitlock').faced, isTrue);
    },
  );

  // 20 letters is the longest name a player may have (`display_name`).
  test('the longest names stay whole at text 1.6: both faces, then "swapped" '
      'give way to them', () {
    final ten = outcomeOf(recordedResults('results_ten_moved'));
    final ids = {for (final s in ten.seats) s.name: s.id};
    for (final (doer, other, swapped) in [
      ('Ana', 'Rosalind Fairweather', true),
      ('Maximilian Alexander', 'Ben', true),
      ('Maximilian Alexander', 'Rosalind Fairweather', false),
      ('Bartholomewsonington', 'Ben', true),
    ]) {
      final why = '$doer, $other';
      expect([doer.length, other.length], everyElement(lessThanOrEqualTo(20)));
      final own = lineOf(
        ten,
        name: 'Maximiliano',
        scale: 1.6,
        named: {ids['Christopher']!: doer, ids['Rosalind Fairweather']!: other},
      );
      expect(own.kind, OwnLineKind.swap, reason: why);
      expect(own.doer!.lines.join(' '), doer, reason: why);
      expect(own.other!.lines.join(' '), other, reason: why);
      expect(own.width, lessThanOrEqualTo(344), reason: why);
      expect(own.swapped, swapped, reason: why);
      if (own.doerFaced) expect(own.faced, isTrue, reason: why);
    }
  });

  test('names no line can hold fold it: one swap, never a second line', () {
    final ten = outcomeOf(recordedResults('results_ten_moved'));
    final line = lineOf(
      ten,
      name: 'Maximiliano',
      scale: 1.6,
      named: {for (final s in ten.seats) s.id: 'W' * 20},
    );
    expect(line.kind, OwnLineKind.folded);
    expect(line.count, EndCopy.oneSwap);
    expect(line.width, lessThanOrEqualTo(344));
  });

  test('a screen reader hears one plain sentence', () {
    final five = outcomeOf(recordedResults('results'));
    expect(
      lineOf(five, name: 'Ana').spoken,
      'Troublemaker Dev swapped you and Ben: you are now the Troublemaker.',
    );
    expect(
      lineOf(five, name: 'Dev').spoken,
      'Robber Ben swapped with you: you are now the Robber.',
    );
    expect(
      lineOf(five, name: 'Ben').spoken,
      'You were Robber, now Seer: 2 swaps.',
    );
    expect(
      lineOf(outcomeOf(recordedResults('results_five')), name: 'Dev').spoken,
      'Your card stayed: you are still the Troublemaker.',
    );
    for (final body in _told.values) {
      final outcome = outcomeOf(body);
      for (var i = 0; i < outcome.seats.length; i++) {
        final spoken = lineOf(outcome, seat: i).spoken;
        expect(spoken, isNot(contains('..')));
        // You are "you", never your own name.
        expect(
          spoken,
          isNot(
            matches(RegExp('\\b${RegExp.escape(outcome.seats[i].name)}\\b')),
          ),
        );
      }
    }
  });
}
