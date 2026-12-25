import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/presentation/end/try_rules.dart';

import '../../../helpers/try_case.dart';

// The rows of the board's case table (14 to 24a) the trial's endings judge.

String _banner(Map<String, dynamic> body, [int viewer = 1]) =>
    noWerewolfBannerOf(GameOutcome.fromJson(body), viewer).forms.first;

bool _none(Map<String, dynamic> body) =>
    noWerewolfIn(GameOutcome.fromJson(body));

String? _saw(Map<String, dynamic> body) =>
    switch (sawWerewolfIn(GameOutcome.fromJson(body))) {
      null => null,
      final saw => '${saw.seer.seat.name} ${saw.seen.seat.name}',
    };

const _none1 = 'There is no Werewolf among you.';

void main() {
  group('no Werewolf among the players', () {
    test('14, 14b, 19b: one hanged and nobody wins', () {
      final body = tryCase(
        end: {'Ann': 'Villager', 'Ben': 'Villager', 'Cat': 'Seer'},
        hanged: ['Ben'],
        teams: [],
        winners: [],
      );
      expect(_none(body), isTrue);
      expect(_banner(body), 'Ben hanged. Nobody wins. $_none1');
      final minion = tryCase(
        end: {'Ann': 'Minion', 'Ben': 'Villager', 'Cat': 'Seer'},
        hanged: ['Ann'],
        teams: [],
        winners: [],
      );
      expect(_none(minion), isTrue);
      expect(_banner(minion), 'Ann hanged. Nobody wins. $_none1');
    });

    test('17a, 19a: nobody dies and the village wins', () {
      final body = tryCase(
        end: {'Ann': 'Villager', 'Ben': 'Minion', 'Cat': 'Hunter'},
        teams: ['village'],
        winners: ['Ann', 'Cat'],
      );
      expect(_banner(body), '$_none1 You and the village win.');
      expect(_banner(body, 2), '$_none1 You lose to the village.');
    });

    test('19c: the village wins with nobody of it at the table', () {
      final body = tryCase(
        end: {'Ann': 'Minion', 'Ben': 'Tanner', 'Cat': 'Doppelganger/Minion'},
        teams: ['village'],
        winners: [],
      );
      expect(_none(body), isTrue);
      expect(_banner(body), '$_none1 Nobody wins.');
    });

    test('19d, 19e, 19j: a Minion wins, never "the Werewolves"', () {
      final body = tryCase(
        end: {'Ann': 'Minion', 'Ben': 'Villager', 'Cat': 'Seer'},
        hanged: ['Ben'],
        teams: ['werewolf'],
        winners: ['Ann'],
      );
      expect(_banner(body), 'Ben hanged. You win alone. $_none1');
      expect(
        _banner(body, 3),
        'Ben hanged. The Minion wins. You lose. $_none1',
      );
      for (var viewer = 1; viewer <= 3; viewer++) {
        final forms = noWerewolfBannerOf(
          GameOutcome.fromJson(body),
          viewer,
        ).forms;
        expect(forms.join(), isNot(contains('Werewolves')));
      }
    });

    test('15b, 19g: the Tanner and the Minion win', () {
      final body = tryCase(
        end: {
          'Ann': 'Hunter',
          'Ben': 'Tanner',
          'Cat': 'Minion',
          'Dan': 'Villager',
        },
        hanged: ['Ann'],
        shot: ['Ben'],
        teams: ['tanner', 'werewolf'],
        winners: ['Ben', 'Cat'],
      );
      expect(_banner(body), contains('The Tanner and the Minion win.'));
      expect(_banner(body, 3), contains('You win.'));
    });

    test('19f, 19i: the Tanner wins alone', () {
      final body = tryCase(
        end: {'Ann': 'Tanner', 'Ben': 'Tanner', 'Cat': 'Villager'},
        hanged: ['Ann'],
        teams: ['tanner'],
        winners: ['Ann'],
      );
      expect(_banner(body), contains('You win alone.'));
      expect(_banner(body, 2), contains('The Tanner wins. You lose.'));
    });

    test('18b: a Doppelganger who copied a Werewolf is one', () {
      Map<String, dynamic> body({required bool told}) => tryCase(
        end: {
          'Ann': 'Villager',
          'Ben': 'Doppelganger/Werewolf',
          'Cat': 'Hunter',
        },
        teams: ['werewolf'],
        winners: ['Ben'],
        told: told,
      );
      expect(_none(body(told: true)), isFalse);
      expect(_none(body(told: false)), isFalse, reason: 'not told: not said');
    });

    test('a Werewolf at the end', () {
      final body = tryCase(
        end: {'Ann': 'Werewolf', 'Ben': 'Villager', 'Cat': 'Seer'},
        teams: ['werewolf'],
        winners: ['Ann'],
      );
      expect(_none(body), isFalse);
    });
  });

  group('the Seer who was right', () {
    Map<String, dynamic> night({
      String seer = 'Seer',
      String seen = 'Werewolf',
      List<String> hanged = const ['Cat'],
      List<String> teams = const ['werewolf'],
      List<String> winners = const ['Ben'],
      List<String> swapped = const [],
      List<String> practice = const [],
      bool told = true,
    }) => tryCase(
      end: {'Ann': seer, 'Ben': seen, 'Cat': 'Robber', 'Dan': 'Werewolf'},
      hanged: hanged,
      teams: teams,
      winners: winners,
      saw: {'Ann': 'Ben'},
      swapped: swapped,
      practice: practice,
      told: told,
    );

    test('20a, 20b: the Werewolves win, the Seer alive or hanged', () {
      expect(_saw(night()), 'Ann Ben');
      expect(_saw(night(hanged: ['Ann'])), 'Ann Ben');
    });

    test('20c, 24a: not when the Werewolves do not win', () {
      expect(_saw(night(teams: ['village'], winners: ['Ann'])), isNull);
      expect(_saw(night(seer: 'Tanner', teams: ['tanner'])), isNull);
    });

    test('21: told Doppelganger, never Werewolf', () {
      expect(_saw(night(seen: 'Doppelganger/Werewolf')), isNull);
    });

    test('22: a Werewolf still, but not the card that was seen', () {
      expect(_saw(night(swapped: ['Ben', 'Dan'])), isNull);
    });

    test("23: not one who ends on the Werewolves' side", () {
      for (final side in ['Minion', 'Werewolf', 'Doppelganger/Minion']) {
        expect(_saw(night(seer: side)), isNull, reason: side);
      }
    });

    test('24: one who ends as the Tanner still saw it', () {
      expect(_saw(night(seer: 'Tanner')), 'Ann Ben');
    });

    test('a practice player saw nothing, but may be seen', () {
      expect(_saw(night(practice: ['Ann'])), isNull);
      expect(_saw(night(practice: ['Ben'])), 'Ann Ben');
    });

    test('no timeline: nothing, and no error', () {
      expect(_saw(night(told: false)), isNull);
    });

    test('of two, the hanged one, else the Seer', () {
      Map<String, dynamic> two(List<String> hanged) => tryCase(
        end: {
          'Ann': 'Doppelganger/Seer',
          'Ben': 'Werewolf',
          'Cat': 'Seer',
          'Dan': 'Villager',
        },
        hanged: hanged,
        teams: ['werewolf'],
        winners: ['Ben'],
        saw: {'Cat': 'Ben'},
        sawAsDoppelganger: {'Ann': 'Ben'},
      );
      expect(_saw(two(['Dan'])), 'Cat Ben');
      expect(_saw(two(['Ann'])), 'Ann Ben');
      expect(_saw(two(['Cat'])), 'Cat Ben');
    });
  });
}
