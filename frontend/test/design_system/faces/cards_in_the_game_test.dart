import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';

import '../../helpers/sheet/became_samples.dart';
import '../../helpers/sheet/sheet_data.dart';

// Which roles a held card may name is read from the deck every player sees
// (`roles_in_game`): a role in the center counts, and who was dealt what is
// never asked.

/// [me] in a game with the roles [deck] and nothing else changed.
Map<String, dynamic> _in(Map<String, dynamic> me, Set<RoleId> deck) => {
  ...me,
  'roles_in_game': [
    for (final role in deck) {'role': role.displayName, 'count': 1},
  ],
};

final _night = recordedMe('me_choose_prompt_seer');

Map<String, dynamic> _dealt(RoleId role) => {
  ..._night,
  'your_role': {
    ..._night['your_role'] as Map<String, dynamic>,
    'original_role': role.displayName,
  },
  'night_results': <Map<String, dynamic>>[],
};

List<String> _wins(NightReport report) =>
    report.card.pages.single.steps!.text.wins.lines;

void main() {
  final all = RoleId.values.toSet();

  test('the card names the Tanner when the deck holds him, though no phone was '
      'dealt him, and not when it does not', () {
    // Six cards for three players: nothing on any phone says where he lies.
    final deck = {
      RoleId.tanner,
      RoleId.werewolf,
      RoleId.minion,
      RoleId.robber,
      RoleId.drunk,
      RoleId.seer,
    };
    for (final role in [
      RoleId.werewolf,
      RoleId.minion,
      RoleId.robber,
      RoleId.drunk,
    ]) {
      final me = _dealt(role);
      expect(
        _wins(NightReport.fromMe(_in(me, deck))).join(),
        contains('Tanner'),
        reason: role.name,
      );
      expect(
        _wins(
          NightReport.fromMe(_in(me, deck.difference({RoleId.tanner}))),
        ).join(),
        isNot(contains('Tanner')),
        reason: role.name,
      );
    }
  });

  test('the words are the same whoever was dealt what: only the deck and the '
      'role in hand are asked', () {
    final deck = all.difference({RoleId.tanner});
    for (final role in RoleId.values) {
      final me = _in(_dealt(role), deck);
      final other = {
        ...me,
        'players': [
          for (final player in (me['players'] as List).reversed) player,
        ],
        'roles_in_game': [...(me['roles_in_game'] as List).reversed],
      };
      expect(
        NightReport.fromMe(other).card.pages.single.steps,
        NightReport.fromMe(me).card.pages.single.steps,
        reason: role.name,
      );
    }
  });

  test('"You" at night and the card a Doppelganger has become go by the same '
      'deck, before and after the choose is answered', () {
    final without = all.difference({RoleId.tanner});
    for (final role in [RoleId.werewolf, RoleId.minion]) {
      final me = nightOver(role);
      for (final (deck, named) in [(all, true), (without, false)]) {
        final report = NightReport.fromMe(_in(me, deck));
        final results = (me['night_results'] as List)
            .cast<Map<String, dynamic>>();
        for (final night in [report, report.withResults(results)]) {
          final steps = night.you(ChoosePrompt.fromMe(me)).pages.first.steps!;
          expect(steps.role, role);
          expect(
            steps.text.wins.lines.join().contains('Tanner'),
            named,
            reason: '${role.name}, ${deck.length} roles',
          );
        }
      }
    }
  });
}
