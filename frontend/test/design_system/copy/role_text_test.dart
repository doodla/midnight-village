import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/copy/role_text.dart';
import 'package:midnight_village/design_system/models/role.dart';

// The role text's shape: a tag that never repeats the name, then the same
// steps in the same order for every role.

void main() {
  test('no role\'s tag is its own name; red only for the Werewolf team', () {
    for (final role in RoleId.values) {
      final text = RoleText.of(role);
      expect(text.tag, isNot(role.displayName), reason: role.name);
      expect(
        text.team == TeamId.werewolf,
        role == RoleId.werewolf || role == RoleId.minion,
        reason: role.name,
      );
    }
    expect(RoleText.of(RoleId.werewolf).tag, 'Werewolf team');
    expect(RoleText.of(RoleId.minion).tag, 'Werewolf team');
    expect(RoleText.of(RoleId.tanner).tag, RoleCopy.alone);
  });

  test('every role says the same steps in the same order: Tonight, how it '
      'wins, By morning; only the Hunter has one more', () {
    for (final role in RoleId.values) {
      final text = RoleText.of(role);
      final wins = switch (role) {
        RoleId.minion ||
        RoleId.robber ||
        RoleId.drunk ||
        RoleId.doppelganger => RoleCopy.wins,
        _ => RoleCopy.winsIf,
      };
      expect(
        [for (final part in text.parts) part.label],
        [
          RoleCopy.tonight,
          if (role == RoleId.hunter) RoleCopy.vote,
          wins,
          RoleCopy.morning,
        ],
        reason: role.name,
      );
      for (final part in text.parts) {
        expect(part.lines.length, inInclusiveRange(1, 2), reason: role.name);
      }
    }
  });

  test('a role with nothing to do at night sleeps, and only such a role', () {
    expect(
      {
        for (final role in RoleId.values)
          if (RoleText.of(role).sleeps) role,
      },
      {RoleId.hunter, RoleId.villager, RoleId.tanner},
    );
  });

  test('the sheet says "At night" and the rest word for word; only the '
      'Doppelganger\'s night does not say "tonight" there', () {
    for (final role in RoleId.values) {
      final card = RoleText.of(role);
      final sheet = RoleText.sheet(role);
      final same = role == RoleId.doppelganger ? 3 : 2;
      expect(sheet.night.label, RoleCopy.atNight, reason: role.name);
      expect(sheet.lines.skip(same), card.lines.skip(same), reason: role.name);
    }
    expect(RoleText.sheet(RoleId.doppelganger).night.lines, [
      RoleCopy.doppelgangerAtNight,
    ]);
  });

  test('a copied Drunk and a copied Insomniac have mornings of their own; '
      'every other copied role, the Robber too, says the dealt words', () {
    for (final role in RoleId.values) {
      final dealt = RoleText.of(role);
      final copied = RoleText.copied(role);
      final own = switch (role) {
        RoleId.drunk => (RoleCopy.drunkMorning, RoleCopy.copiedDrunkMorning),
        RoleId.insomniac => (
          RoleCopy.insomniacMorning,
          RoleCopy.copiedInsomniacMorning,
        ),
        _ => null,
      };
      if (own case (final dealtWords, final copiedWords)) {
        expect(dealt.morning.lines, [dealtWords], reason: role.name);
        expect(copied.morning.lines, [copiedWords], reason: role.name);
        expect(
          copied.lines.take(copied.lines.length - 1),
          dealt.lines.take(dealt.lines.length - 1),
          reason: role.name,
        );
      } else {
        expect(copied.lines, dealt.lines, reason: role.name);
      }
    }
    expect(RoleText.copied(RoleId.robber).morning.lines, [
      RoleCopy.robberMorning,
    ]);
  });
}
