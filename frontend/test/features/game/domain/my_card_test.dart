import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/features/game/domain/end_story.dart';
import 'package:midnight_village/features/game/domain/my_card.dart';
import 'package:midnight_village/features/game/domain/night_timeline.dart';

import '../../../helpers/outcome_samples.dart';

// Which steps of the night moved the card in front of a player (`myCardOf`),
// on recorded games: once, twice (there and back), three times at ten
// players, never, never for someone who swapped two others, a card the Drunk
// swapped, a Doppelganger who copied a role that moves cards.

/// What happened to the card of [name] in [sample], in short:
/// `[dealt, then "role doer: a <> b = held" for each move]`.
List<String> cardOf(String sample, String name) {
  final outcome = outcomeOf(recordedResults(sample));
  final names = {for (final s in outcome.seats) s.id: s.name};
  final id = names.entries.firstWhere((e) => e.value == name).key;
  String place(CardPlace p) => switch (p) {
    PlayerPlace(:final playerId) => names[playerId]!,
    CenterPlace(:final index) => 'middle $index',
  };
  final card = myCardOf(endStoryOf(outcome)!, id)!;
  return [
    card.dealt.strip.displayName,
    for (final m in card.moves)
      '${m.role.displayName} ${names[m.doer]}: ${place(m.first)} <> '
          '${place(m.second)} = ${m.held.strip.displayName}',
  ];
}

void main() {
  test('a card moved once', () {
    expect(cardOf('results', 'Dev'), [
      'Troublemaker',
      'Robber Ben: Ben <> Dev = Robber',
    ]);
    expect(cardOf('results', 'Ana'), [
      'Seer',
      'Troublemaker Dev: Ana <> Ben = Troublemaker',
    ]);
  });

  test('a card moved twice, the names in the order the step is told', () {
    expect(cardOf('results', 'Ben'), [
      'Robber',
      'Robber Ben: Ben <> Dev = Troublemaker',
      'Troublemaker Dev: Ana <> Ben = Seer',
    ]);
  });

  test('moved away and back: both moves, though first and last are one', () {
    for (final (name, dealt, held) in [
      ('Ana', 'Seer', 'Robber'),
      ('Ben', 'Robber', 'Seer'),
    ]) {
      final card = cardOf('results_five', name);
      expect(card.first, dealt);
      expect(card, hasLength(3), reason: name);
      expect(card[1], endsWith('= $held'));
      expect(card[2], endsWith('= $dealt'));
    }
  });

  test('swapping two others never moves your own', () {
    expect(cardOf('results_five', 'Dev'), ['Troublemaker']);
    expect(cardOf('results_five', 'Esme'), hasLength(1));
  });

  test('three moves at ten players, in the order of the night', () {
    expect(cardOf('results_ten_moved', 'Rosalind Fairweather'), [
      'Drunk',
      'Robber Annabelle Whitlock: Annabelle Whitlock <> '
          'Rosalind Fairweather = Robber',
      'Troublemaker Christopher: Rosalind Fairweather <> Maximiliano = Seer',
      'Drunk Rosalind Fairweather: Rosalind Fairweather <> middle 2 = Tanner',
    ]);
  });

  test('a Doppelganger who copied a role that moves cards is the doer', () {
    final drunk = cardOf('results_doppelganger_drunk', 'Ana');
    expect(drunk, hasLength(2));
    expect(drunk.last, startsWith('Doppelganger Ana: Ana <> middle '));
    final robber = cardOf('results_doppelganger_robber', 'Cleo');
    expect(robber, hasLength(2));
    expect(robber.last, startsWith('Doppelganger Ana: Ana <> Cleo = '));
    // She swapped two others: her own never moved.
    expect(cardOf('results_doppelganger_troublemaker', 'Ana'), hasLength(1));
  });

  test('nobody moved anything: every card stayed', () {
    for (final s in outcomeOf(
      recordedResults('results_ten_none_moved'),
    ).seats) {
      expect(cardOf('results_ten_none_moved', s.name), hasLength(1));
    }
  });

  test('someone who was dealt no card has none', () {
    final outcome = outcomeOf(recordedResults('results'));
    final stranger = outcome.seats.fold(0, (sum, s) => sum + s.id) + 1;
    expect(myCardOf(endStoryOf(outcome)!, stranger), isNull);
  });

  test('on every recorded game: the card it ends on is the board\'s own, '
      'portrait and strip, also for a Doppelganger whose card stayed', () {
    var copied = 0;
    for (final MapEntry(key: name, value: body) in toldResults().entries) {
      final outcome = outcomeOf(body);
      final story = endStoryOf(outcome)!;
      for (final seat in outcome.seats) {
        final mine = myCardOf(story, seat.id)!;
        final board = story.last.players[seat.id]!;
        expect(mine.last, board, reason: '$name ${seat.name}');
        if (mine.moves.isEmpty && board.face != board.strip) copied++;
      }
    }
    expect(copied, greaterThan(0));
  });

  // The recording's own positions, not the app's reading of its steps: a
  // player has a move for each step after which another card lies before them.
  test('on every recorded game: a move for each time the card changed', () {
    var moved = 0, still = 0;
    for (final MapEntry(key: name, value: body) in toldResults().entries) {
      final outcome = outcomeOf(body);
      for (final seat in outcome.seats) {
        final changes = servedCardsOf(body, seat.id).length - 1;
        final mine = myCardOf(endStoryOf(outcome)!, seat.id)!;
        expect(mine.moves, hasLength(changes), reason: '$name ${seat.name}');
        for (final m in mine.moves) {
          expect([m.first, m.second], contains(PlayerPlace(seat.id)));
        }
        changes == 0 ? still++ : moved++;
      }
    }
    expect(moved, greaterThan(10));
    expect(still, greaterThan(10));
  });
}
