import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/known_card.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/models/role.dart';

import '../../helpers/contract/contract_samples.dart';
import '../../helpers/sheet/became_samples.dart';
import '../../helpers/sheet/board_cases.dart';
import '../../helpers/sheet/sheet_data.dart';
import '../../helpers/sheet/story_samples.dart';

// The card a player knows lies before them (known_card.dart): what each role
// reads on it from a night the server recorded, then every night of the
// rules model's board cases.

KnownCard _of(Map<String, dynamic> me) => knownCard(NightReport.fromMe(me));

KnownCard _after(String night) =>
    _of({...allNights, ...joinedNights}[night]!());

/// [card] shows [face] (null: a back) and says [lines], nothing else.
void _expect(
  KnownCard card,
  RoleId? face,
  List<String> lines, {
  String? reason,
}) {
  expect(card.face, face, reason: reason);
  expect(card.isBack, face == null, reason: reason);
  expect(card.lines, lines, reason: reason);
}

Map<String, Map<String, dynamic>> _everyMe() => {
  for (final sample in ContractSamples.index)
    if (sample.path == '/onuw/games/{game_id}/me/' && sample.status == 200)
      sample.name: ContractSamples.map(sample.name),
};

/// Told lines that are not about the player's own card: read in My night.
bool _onlyInMyNight(String told) =>
    told.startsWith('swapped ') || told == 'did nothing';

/// The sentences any one of which tells a player [told] (a line of the board
/// cases), written here in full, not taken from the app's copy.
List<String> _tellings(String told) {
  String role(String? name) => RoleId.values.byName(name!).displayName;
  Match? says(String pattern) => RegExp('^$pattern\$').firstMatch(told);
  if (told == 'did nothing') return ['You did nothing.'];
  if (told.startsWith('sees no other ')) return ['Only you.'];
  if (told == 'sees no werewolf') return ['There were no Werewolves.'];
  if (told.startsWith('sees ')) {
    final seen = [
      for (final one in told.substring(5).split(', ')) one.split(' '),
    ];
    final team = seen.first.last == 'mason' ? 'Masons' : 'Werewolves';
    return ['$team were: ${seen.map((one) => one.first).join(', ')}.'];
  }
  if (says(r'saw (\w+): (\w+)') case final m?) {
    return ["${m[1]}'s card was: ${role(m[2])}."];
  }
  if (says(r'saw (\w+) (\w+)') case final m?) {
    return ['${m[1]} was: ${role(m[2])}.'];
  }
  if (says(r'saw (\w+) (\w+), (\w+) (\w+)') case final m?) {
    return ['${m[1]} was: ${role(m[2])}. ${m[3]} was: ${role(m[4])}.'];
  }
  if (says(r"took (\w+)'s card: (\w+)") case final m?) {
    return ["You took ${m[1]}'s card: ${role(m[2])}."];
  }
  if (says(r'took (\w+), unseen') case final m?) {
    return ['You took the ${m[1]!.toLowerCase()} card, unseen.'];
  }
  if (says(r'swapped (\w+) and (\w+)') case final m?) {
    return ['You swapped ${m[1]} and ${m[2]}.'];
  }
  if (says(r'copied (\w+): (\w+)') case final m?) {
    return [
      // The face says which role: the test holds it to the case's.
      'You copied ${m[1]}.',
      "You copied ${m[1]}'s ${role(m[2])} card.",
      'You copied ${m[1]} and are still an ${role(m[2])}.',
    ];
  }
  if (says(r'own card at the end: (\w+)') case final m?) {
    return [
      'Your card now: ${role(m[1])}.',
      // The Doppelganger card, found by the one who copied the Insomniac.
      if (m[1] == 'doppelganger') 'are still an Insomniac.',
    ];
  }
  throw FormatException('A told line this test cannot read', told);
}

void main() {
  group('the card each role knows', () {
    test('a Werewolf reads the others by name; alone, that they are, and the '
        'center card they looked at', () {
      _expect(_after('werewolf-pair'), RoleId.werewolf, [
        'Werewolves were: Ida.',
      ]);
      _expect(_after('werewolf-lone'), RoleId.werewolf, ['Only you.']);
      _expect(_after('werewolf-lone-looked'), RoleId.werewolf, [
        'Only you.',
        'Left was: Werewolf.',
      ]);
    });

    test('a Minion reads the Werewolves by name, or that there are none', () {
      _expect(_after('minion'), RoleId.minion, ['Werewolves were: Cleo, Ida.']);
      _expect(_after('minion-none'), RoleId.minion, [
        'There were no Werewolves.',
      ]);
    });

    test('a Villager has the first card and no words', () {
      _expect(_after('villager'), RoleId.villager, []);
    });

    test('a Seer keeps the Seer, though the Robber took it, and what was '
        'seen', () {
      _expect(_after('seer'), RoleId.seer, ["Cleo's card was: Werewolf."]);
      _expect(_after('seer-centre'), RoleId.seer, [
        'Left was: Mason. Right was: Werewolf.',
      ]);
      _expect(_after('seer-skipped'), RoleId.seer, []);
    });

    test('a Robber has the card taken; with no robbery, or before it, the '
        'Robber', () {
      _expect(_after('robber'), RoleId.seer, ["You took Ana's card: Seer."]);
      _expect(_after('robber-kept'), RoleId.robber, []);
      _expect(_of(recordedMe('me_choose_prompt_robber')), RoleId.robber, []);
    });

    test('a Troublemaker keeps the Troublemaker; the swap is My night\'s', () {
      _expect(_after('troublemaker'), RoleId.troublemaker, []);
    });

    test('a Drunk has a back once the card is swapped, the Drunk before', () {
      _expect(_of(recordedMe('me_choose_prompt_drunk')), RoleId.drunk, []);
      _expect(_after('drunk'), null, [
        'You were the Drunk.',
        'You took the middle card, unseen.',
      ]);
    });

    test('an Insomniac has the card seen at the end of the night', () {
      final asleep = recordedMe('me_choose_prompt_insomniac');
      _expect(_of(asleep), RoleId.insomniac, []);
      _expect(_after('insomniac-same'), RoleId.insomniac, [
        'Your card now: Insomniac.',
      ]);
      _expect(_after('insomniac-changed'), RoleId.werewolf, [
        'Your card now: Werewolf.',
      ]);
    });

    test('a Mason reads the other by name, or that there is none', () {
      _expect(_after('mason'), RoleId.mason, ['Masons were: Fin.']);
      _expect(_after('mason-alone'), RoleId.mason, ['Only you.']);
    });

    test('a Hunter has the first card and no words', () {
      _expect(_after('hunter'), RoleId.hunter, []);
    });

    test('a Tanner has the first card and no words', () {
      _expect(_after('tanner'), RoleId.tanner, []);
    });

    test('a Doppelganger has the role she copied, under whom she copied it, '
        'and what that role was told or took', () {
      final before = recordedMe('me_choose_prompt_doppelganger_look');
      _expect(_of(before), RoleId.doppelganger, []);
      final cards = <String, (RoleId?, List<String>)>{
        'werewolf': (
          RoleId.werewolf,
          ['You copied Ben.', 'Werewolves were: Ben.'],
        ),
        'minion': (
          RoleId.minion,
          ['You copied Dev.', 'Werewolves were: Cleo, Esme.'],
        ),
        'minion-none': (
          RoleId.minion,
          ['You copied Dev.', 'There were no Werewolves.'],
        ),
        'villager': (RoleId.villager, ['You copied Ben.']),
        'timed-out': (RoleId.villager, ['You copied Esme.']),
        'seer': (
          RoleId.seer,
          ['You copied Ben.', 'Left was: Villager. Middle was: Villager.'],
        ),
        'robber': (
          RoleId.werewolf,
          ["You copied Ben's Robber card.", "You took Cleo's card: Werewolf."],
        ),
        'troublemaker': (RoleId.troublemaker, ['You copied Ben.']),
        'drunk': (
          null,
          ["You copied Ben's Drunk card.", 'You took the middle card, unseen.'],
        ),
        'drunk-timed-out': (
          null,
          ["You copied Ben's Drunk card.", 'You took the right card, unseen.'],
        ),
        'insomniac': (
          RoleId.insomniac,
          ['You copied Ben and are still an Insomniac.'],
        ),
        'insomniac-changed': (
          RoleId.werewolf,
          ["You copied Ben's Insomniac card.", 'Your card now: Werewolf.'],
        ),
        'mason': (RoleId.mason, ['You copied Ben.', 'Masons were: Ben, Fin.']),
        'hunter': (RoleId.hunter, ['You copied Ben.']),
        'tanner': (RoleId.tanner, ['You copied Ben.']),
      };
      expect([
        for (final night in cards.keys) 'doppelganger-$night',
      ], containsAll(allNights.keys.where((n) => n.startsWith('doppel'))));
      for (final MapEntry(key: night, value: (face, lines)) in cards.entries) {
        _expect(_after('doppelganger-$night'), face, lines, reason: night);
      }
    });

    test('a copied Minion is told in the first turn; a copied Drunk or Robber '
        'has the copied role until its own swap', () {
      _expect(_of(lookAnswered(RoleId.minion)), RoleId.minion, [
        'You copied Dev.',
        'Werewolves were: Cleo, Esme.',
      ]);
      for (final role in [RoleId.drunk, RoleId.robber]) {
        _expect(_of(afterLook(role)), role, ['You copied Ben.']);
      }
    });
  });

  test('its only input is the player\'s own report, which reads their first '
      'card, the deck\'s roles and their own night results', () {
    expect(
      '${knownCard.runtimeType}',
      '($NightReport) => $KnownCard',
      reason: 'a second input could carry what the player does not know',
    );
    var ended = 0;
    for (final MapEntry(key: name, value: me) in _everyMe().entries) {
      final whole = _of(me);
      final own = me['your_role'] as Map<String, dynamic>;
      if (own.containsKey('current_role')) ended++;
      own.removeWhere((key, _) => key != 'original_role');
      const read = {'your_role', 'roles_in_game', 'night_results'};
      me.removeWhere((key, _) => !read.contains(key));
      expect(_of(me), whole, reason: name);
    }
    expect(ended, greaterThan(0), reason: 'an end names the last card too');
  });

  test('a player whose card another moved is shown the first card, even when '
      'the server has named the last', () {
    final me = recordedMe('me_results_six_cleo');
    expect((me['your_role'] as Map)['current_role'], 'Robber');
    _expect(_of(me), RoleId.troublemaker, []);
  });

  test('it never says "You are now", nor that a card was dealt', () {
    final never = RegExp(
      r'\b(you are now|deals?|dealt)\b',
      caseSensitive: false,
    );
    for (final card in [
      for (final me in _everyMe().values) _of(me),
      for (final night in {...allNights, ...joinedNights}.keys) _after(night),
    ]) {
      expect(card.lines.join(' '), isNot(matches(never)));
    }
  });

  test('every night of the board cases: the card is the one the rules model '
      'says the player knows, and says all they were told', () {
    final (:nights, :ends) = boardCases();
    expect((nights.length, ends.length), (24, 20));
    for (final json in ends) {
      expect(json.keys, isNot(contains('own card by day')));
      expect(json.keys, isNot(contains('told')));
    }

    final wrong = <String>[];
    for (final night in nights) {
      for (final player in night.dealt.keys) {
        final report = night.reportOf(player);
        final card = knownCard(report);
        final byDay = night.cardByDay(player);
        // "doppelganger, now seer": the board draws the role copied.
        final face = byDay == 'a back' ? 'null' : byDay.split(', now ').last;
        if ('${card.face?.name}' != face) {
          wrong.add('${night.name}, $player: $byDay, shown $card');
        }
        for (final told in {
          ...night.told(player),
          ...night.readableInTheTalk(player),
        }) {
          final read = _onlyInMyNight(told)
              ? [for (final page in report.myNight.pages) ...page.lines]
              : card.lines;
          if (!_tellings(told).any(read.join(' ').contains)) {
            wrong.add('${night.name}, $player: told "$told", reads $read');
          }
        }
      }
    }
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });
}
