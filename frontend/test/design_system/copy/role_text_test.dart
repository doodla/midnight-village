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

  group('a card names another role only when it is in tonight\'s set', () {
    final all = RoleId.values.toSet();
    final texts = {
      'dealt': RoleText.of,
      'the sheet': RoleText.sheet,
      'copied': RoleText.copied,
    };

    test('with the Tanner and without: the Werewolf, the Minion, the Robber '
        'and the Drunk, dealt, copied and on the sheet', () {
      final without = all.difference({RoleId.tanner});
      const said = {
        RoleId.werewolf: (
          ['No Werewolf dies, and no Tanner dies.'],
          ['No Werewolf dies.'],
        ),
        RoleId.minion: (
          [
            'If a player is a Werewolf: when no Werewolf and no Tanner dies. '
                "Your own death doesn't matter.",
            'If no player is a Werewolf: when someone other than a Minion or '
                'a Tanner dies.',
          ],
          [
            'If a player is a Werewolf: when no Werewolf dies. '
                "Your own death doesn't matter.",
            'If no player is a Werewolf: when someone other than a Minion '
                'dies.',
          ],
        ),
        RoleId.robber: (
          [
            'As the card you end with wins. '
                'It may be Village, Werewolf or Tanner.',
          ],
          ['As the card you end with wins. It may be Village or Werewolf.'],
        ),
        RoleId.drunk: (
          ['As your new card wins. It may be Village, Werewolf or Tanner.'],
          ['As your new card wins. It may be Village or Werewolf.'],
        ),
      };
      for (final MapEntry(key: how, value: text) in texts.entries) {
        for (final MapEntry(key: role, value: (named, unnamed))
            in said.entries) {
          final reason = '${role.name}, $how';
          expect(text(role).wins.lines, named, reason: reason);
          expect(text(role, inGame: all).wins.lines, named, reason: reason);
          expect(
            text(role, inGame: without).wins.lines,
            unnamed,
            reason: reason,
          );
        }
      }
    });

    test('without the Doppelganger the Minion is the only one there is', () {
      final lone = all.difference({RoleId.doppelganger});
      expect(
        RoleText.of(RoleId.minion, inGame: lone).wins.lines.last,
        'If no player is a Werewolf: when someone else dies. '
        "The Tanner doesn't count.",
      );
      expect(
        RoleText.of(
          RoleId.minion,
          inGame: lone.difference({RoleId.tanner}),
        ).wins.lines.last,
        'If no player is a Werewolf: when someone else dies.',
      );
    });

    test('"Someone may swap your card" only when another card in the set '
        'can', () {
      const all = {RoleId.robber, RoleId.troublemaker, RoleId.doppelganger};
      const saysSo = 'Someone may swap your card.';
      for (final MapEntry(key: how, value: text) in texts.entries) {
        for (final role in RoleId.values) {
          // Their mornings are their own: nobody swaps the Drunk's card after
          // him, and the Insomniac has seen hers.
          if (role == RoleId.insomniac) continue;
          if (role == RoleId.drunk && how != 'copied') continue;
          for (var pick = 0; pick < 8; pick++) {
            final swappers = {
              for (final (i, r) in all.indexed)
                if (pick & (1 << i) != 0) r,
            };
            final set = {RoleId.werewolf, ...swappers, role};
            // Rules check over 25,000 played nights a set: a Robber or a
            // Troublemaker who is not this card; for those two cards a
            // Doppelganger who copies them will do.
            final others = set.difference({role});
            final can =
                others.contains(RoleId.robber) ||
                others.contains(RoleId.troublemaker) ||
                ((role == RoleId.robber || role == RoleId.troublemaker) &&
                    others.contains(RoleId.doppelganger));
            final morning = text(role, inGame: set).morning.lines.single;
            final reason = '${role.name}, $how, with $set';
            expect(morning.contains(saysSo), can, reason: reason);
            expect(
              morning.contains(RoleCopy.nobodySwaps),
              !can,
              reason: reason,
            );
          }
        }
      }
    });

    test("My night's lines on a card that cannot move are the mornings' own "
        'sentences', () {
      for (final (line, mornings) in [
        (
          RoleCopy.lookedLast,
          [RoleCopy.insomniacMorning, RoleCopy.copiedInsomniacMorning],
        ),
        (RoleCopy.nobodyAfter, [RoleCopy.drunkMorning]),
        (
          RoleCopy.nobodySwaps,
          [
            RoleCopy.robberMorningUnswapped,
            RoleCopy.copiedDrunkMorningUnswapped,
          ],
        ),
      ]) {
        for (final morning in mornings) {
          expect(morning, contains(line));
        }
      }
    });

    test('the Robber and the Drunk may end a Werewolf only with a Werewolf or '
        'a Minion in the set', () {
      const starts = {
        RoleId.robber: 'As the card you end with wins.',
        RoleId.drunk: 'As your new card wins.',
      };
      const maybe = {
        {RoleId.werewolf, RoleId.tanner}:
            ' It may be Village, Werewolf or Tanner.',
        {RoleId.minion, RoleId.tanner}:
            ' It may be Village, Werewolf or Tanner.',
        {RoleId.werewolf}: ' It may be Village or Werewolf.',
        {RoleId.minion}: ' It may be Village or Werewolf.',
        {RoleId.tanner}: ' It may be Village or Tanner.',
        <RoleId>{}: '',
      };
      for (final text in texts.values) {
        for (final MapEntry(key: role, value: start) in starts.entries) {
          for (final MapEntry(key: others, value: end) in maybe.entries) {
            expect(
              text(role, inGame: {role, RoleId.villager, ...others}).wins.lines,
              ['$start$end'],
              reason: '${role.name} with $others',
            );
          }
        }
      }
    });

    test('with the Insomniac and without: the Doppelganger\'s morning', () {
      const start =
          'Someone may swap your card. '
          'Then you are your new card, and win as it does. ';
      const role = RoleId.doppelganger;
      final without = all.difference({RoleId.insomniac});
      for (final text in [RoleText.of, RoleText.sheet]) {
        expect(text(role, inGame: all).morning.lines, [
          '${start}Nobody tells you, unless you copied the Insomniac.',
        ]);
        expect(text(role, inGame: without).morning.lines, [
          '${start}Nobody tells you.',
        ]);
      }
    });

    test('no role\'s card names a role that is not in the set; the Werewolf '
        'team and the village\'s win keep their name', () {
      for (final MapEntry(key: how, value: text) in texts.entries) {
        for (final role in RoleId.values) {
          for (final gone in RoleId.values) {
            if (gone == role || gone == RoleId.werewolf) continue;
            // A set the server allows, less this role.
            final lines = text(role, inGame: all.difference({gone})).lines;
            expect(
              [
                for (final line in lines)
                  if (line != RoleCopy.village &&
                      RegExp('\\b${gone.displayName}\\b').hasMatch(line))
                    line,
              ],
              isEmpty,
              reason: '${role.name}, $how, without ${gone.name}',
            );
          }
        }
        expect(
          text(
            RoleId.villager,
            inGame: all.difference({RoleId.werewolf}),
          ).wins.lines,
          [RoleCopy.villageWins],
        );
        expect(
          text(RoleId.minion, inGame: all.difference({RoleId.werewolf})).tag,
          'Werewolf team',
        );
      }
    });
  });
}
