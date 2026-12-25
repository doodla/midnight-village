import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/role_steps.dart';
import 'package:midnight_village/design_system/faces/role_steps_card.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/table_setup.dart';

Finder _role(RoleId role) =>
    find.byWidgetPredicate((w) => w is RoleCard && w.role == role);

/// The sheet a hold on [role] opens, closed again.
Future<RoleSteps> _read(WidgetTester tester, RoleId role) async {
  await tester.ensureVisible(_role(role));
  await tester.longPress(_role(role));
  await tester.pumpAndSettle();
  final steps = tester.widget<RoleStepsCard>(find.byType(RoleStepsCard)).steps;
  await pressLikeAFinger(tester, find.text(RoleSheetCopy.close));
  await tester.pumpAndSettle();
  return steps;
}

/// Four players and their seven cards: no Tanner, no Mason, no Troublemaker.
const _deck = {
  RoleId.werewolf: 2,
  RoleId.seer: 1,
  RoleId.robber: 1,
  RoleId.insomniac: 1,
  RoleId.villager: 2,
};

/// The table's lobby body with [deck] chosen.
Map<String, dynamic> _lobby(Map<RoleId, int> deck) {
  final lobby = v2Lobby('detail_custom_deck');
  final roles = {
    for (final MapEntry(:key, :value) in deck.entries) key.displayName: value,
  };
  (lobby['settings'] as Map)['roles'] = roles;
  lobby['deck_cards'] = roles;
  return lobby;
}

Future<TableSetup> _pump(WidgetTester tester, String viewer) =>
    TableSetup.pump(tester, lobby: _lobby(_deck), viewer: viewer);

void main() {
  testWidgets('02: every card in the table\'s deck reads as it will be dealt', (
    tester,
  ) async {
    final setup = await _pump(tester, 'Ben');
    for (final role in _deck.keys) {
      expect(
        await _read(tester, role),
        RoleSteps.sheet(role, inGame: _deck.keys.toSet()),
        reason: role.name,
      );
    }
    await setup.close(tester);
  });

  testWidgets('02: a guest\'s held card follows a deck the host changed', (
    tester,
  ) async {
    final setup = await _pump(tester, 'Ben');
    final before = await _read(tester, RoleId.seer);
    expect(before, RoleSteps.sheet(RoleId.seer, inGame: _deck.keys.toSet()));

    const changed = {
      RoleId.werewolf: 2,
      RoleId.seer: 1,
      RoleId.hunter: 1,
      RoleId.villager: 3,
    };
    setup.event({
      ...ContractSamples.map('ws/lobby/lobby_update_joined'),
      'data': _lobby(changed),
    });
    await setup.settle(tester);

    final after = await _read(tester, RoleId.seer);
    expect(after, RoleSteps.sheet(RoleId.seer, inGame: changed.keys.toSet()));
    expect(after, isNot(before));
    await setup.close(tester);
  });

  testWidgets('03: a role in the deck goes by the deck; one not in it, by the '
      'deck with it added', (tester) async {
    final setup = await _pump(tester, 'Ana');
    // Nine sit at the table, so the deck does not fit and the main button is
    // the way in.
    await pressLikeAFinger(tester, find.byType(PrimaryButton));
    await tester.pumpAndSettle();
    expect(find.text(DeckCopy.headline), findsOneWidget);
    for (final role in RoleId.values) {
      expect(
        await _read(tester, role),
        RoleSteps.sheet(role, inGame: {..._deck.keys, role}),
        reason: role.name,
      );
    }
    await setup.close(tester);
  });
}
