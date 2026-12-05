import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/night_rail.dart';
import 'package:midnight_village/design_system/primitives/you_tag.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/werewolf_portrait.dart';

import '../../helpers/pump_skinned.dart';
import '../../helpers/sheet/sheet_data.dart' as sheet;

/// The rules' wake order (`docs/specs/onuw/night-phase.md`, "Wake Order"),
/// one role per row, a Doppelganger's second turn left out (she is drawn at
/// her own place only).
List<RoleId> _specWakeOrder() {
  final spec = File('../docs/specs/onuw/night-phase.md').readAsLinesSync();
  final table = spec
      .skip(spec.indexWhere((l) => l.startsWith('## Wake Order')))
      .skipWhile((l) => !l.startsWith('|'))
      .takeWhile((l) => l.startsWith('|'));
  final row = RegExp(r'^\| \d+ \| ([A-Za-z-]+) \|');
  return [
    for (final line in table)
      if (row.firstMatch(line)?.group(1) case final name?)
        if (!name.contains('-'))
          RoleId.values.singleWhere(
            (r) => r.displayName == name || r.pluralName == name,
          ),
  ];
}

const _nineWake = {
  RoleId.doppelganger: 1,
  RoleId.werewolf: 2,
  RoleId.minion: 1,
  RoleId.mason: 2,
  RoleId.seer: 1,
  RoleId.robber: 1,
  RoleId.troublemaker: 1,
  RoleId.drunk: 1,
  RoleId.insomniac: 1,
  RoleId.villager: 1,
  RoleId.hunter: 1,
  RoleId.tanner: 1,
};

void main() {
  test('the night order names every night role, in the rules\' order', () {
    expect(nightOrder, const [
      RoleId.doppelganger,
      RoleId.werewolf,
      RoleId.minion,
      RoleId.mason,
      RoleId.seer,
      RoleId.robber,
      RoleId.troublemaker,
      RoleId.drunk,
      RoleId.insomniac,
    ]);
    expect(
      _specWakeOrder(),
      nightOrder,
      reason: 'the app keeps the spec\'s wake order',
    );
  });

  test('a role with several cards wakes once; the sleepers never show', () {
    final game7 = sheet.deckCounts;
    expect(NightRail.rolesIn(game7), const [
      RoleId.werewolf,
      RoleId.seer,
      RoleId.robber,
      RoleId.troublemaker,
    ]);
    expect(NightRail.rolesIn(_nineWake), nightOrder);
    expect(
      NightRail.rolesIn(const {
        RoleId.villager: 6,
        RoleId.hunter: 1,
        RoleId.tanner: 1,
      }),
      isEmpty,
    );
    expect(
      NightRail.rolesIn(const {RoleId.seer: 0, RoleId.villager: 3}),
      isEmpty,
    );
  });

  test('a screen reader hears one line: the roles in order, its own said', () {
    final game7 = sheet.deckCounts;
    expect(
      NightRail.spoken(game7),
      'Night order: Werewolves, Seer, Robber, Troublemaker',
    );
    expect(
      NightRail.spoken(game7, you: RoleId.robber),
      'Night order: Werewolves, Seer, Robber, you, Troublemaker',
    );
  });

  testWidgets('no role that wakes: no rail, and it takes no room', (
    tester,
  ) async {
    const deck = {RoleId.villager: 6, RoleId.hunter: 1, RoleId.tanner: 1};
    await pumpSkinned(tester, const NightRail(deck: deck));
    expect(tester.getSize(find.byType(NightRail)), Size.zero);
    expect(find.bySemanticsLabel(RegExp('Night order')), findsNothing);
  });

  testWidgets('at rest nobody is marked; held, only the own role is', (
    tester,
  ) async {
    await pumpSkinned(
      tester,
      const SizedBox(height: 500, child: NightRail(deck: _nineWake)),
    );
    expect(find.byType(YouTag), findsNothing);
    final rest = tester.getSize(find.byType(NightRail));

    await pumpSkinned(
      tester,
      const SizedBox(
        height: 500,
        child: NightRail(deck: _nineWake, you: RoleId.drunk),
      ),
    );
    expect(find.byType(YouTag), findsOneWidget);
    expect(
      tester.getSize(find.byType(NightRail)).width,
      rest.width,
      reason: 'held, nothing moves sideways',
    );
    expect(
      find.bySemanticsLabel(
        'Night order: Doppelganger, Werewolves, Minion, Masons, Seer, '
        'Robber, Troublemaker, Drunk, you, Insomniac',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a role not in the deck is never marked', (tester) async {
    await pumpSkinned(
      tester,
      SizedBox(
        height: 400,
        child: NightRail(deck: sheet.deckCounts, you: RoleId.villager),
      ),
    );
    expect(find.byType(YouTag), findsNothing);
  });

  test('every night role has a face in the skin, each Werewolf too', () {
    for (final id in SkinId.values) {
      final art = id.skin.art;
      for (final role in nightOrder) {
        for (final wolf in WerewolfPortrait.values) {
          final path = art.face(role, wolf: wolf).path;
          expect(File(path).existsSync(), isTrue, reason: path);
        }
      }
    }
  });
}
