import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/copy/role_text.dart';
import 'package:midnight_village/design_system/copy/win_text.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/models/role.dart';

import '../../helpers/sheet/became_samples.dart';
import '../../helpers/sheet/story_samples.dart';

// How a player wins at the talk (My night), by the last card they know they
// have, on every recorded night; the rules are docs/specs/onuw/index.md.

const _village = 'A Werewolf dies. Or nobody dies, if no player is a Werewolf.';
const _pack = 'No Werewolf dies, and no Tanner dies.';

/// Who no longer has to ask around: the Insomniac looked last, and nobody
/// moves the Drunk's card after his turn.
const _settled = {
  'drunk',
  'insomniac-same',
  'insomniac-changed',
  'doppelganger-insomniac',
};

WinText _wins(Map<String, dynamic> me) => NightReport.fromMe(me).wins;

void main() {
  final all = RoleId.values.toSet();
  WinText holding(RoleId role, {Set<RoleId> without = const {}}) =>
      WinText.holding(
        role,
        inGame: all.difference(without),
        mayHaveMoved: false,
      );

  test('a night whose player has a card of a known role wins as that card', () {
    for (final (night, wins) in const [
      ('seer', _village),
      ('villager', _village),
      ('hunter', _village),
      ('robber-kept', _village),
      ('insomniac-same', _village),
      ('tanner', 'You die. So get the others to vote for you.'),
      ('werewolf-pair', _pack),
      ('insomniac-changed', _pack),
      ('doppelganger-robber', _pack),
      ('doppelganger-werewolf', _pack),
      ('doppelganger-insomniac', _village),
    ]) {
      final said = _wins(allNights[night]!());
      expect(said.heading, RoleCopy.winsIf, reason: night);
      expect(
        said.cases.single.then,
        anyOf(wins, wins.replaceFirst(', and no Tanner dies', '')),
        reason: night,
      );
    }
  });

  test('a card taken unseen wins as whatever it is', () {
    for (final night in ['drunk', 'doppelganger-drunk']) {
      final said = _wins(allNights[night]!());
      expect(said.heading, RoleCopy.wins);
      expect(said.cases.single.then, startsWith('As your new card wins.'));
    }
  });

  test('the Minion has two cases, and in a set with a Doppelganger another '
      'Minion\'s death does not count', () {
    for (final (without, spared, other) in [
      (
        <RoleId>{},
        'no Werewolf or Tanner dies. You may die.',
        'someone other than a Minion or the Tanner dies.',
      ),
      (
        {RoleId.tanner},
        'no Werewolf dies. You may die.',
        'someone other than a Minion dies.',
      ),
      (
        {RoleId.doppelganger},
        'no Werewolf or Tanner dies. You may die.',
        'someone other than you or the Tanner dies.',
      ),
      (
        {RoleId.doppelganger, RoleId.tanner},
        'no Werewolf dies. You may die.',
        'someone other than you (a Minion) dies.',
      ),
    ]) {
      final said = holding(RoleId.minion, without: without);
      expect(said.heading, 'As the Minion, you win');
      expect([for (final c in said.cases) c.then], [spared, other]);
      expect([for (final c in said.cases) c.werewolves], [true, false]);
    }
  });

  test('a role no longer in the set is not named', () {
    for (final role in RoleId.values) {
      for (final gone in RoleId.values) {
        if (gone == role || gone == RoleId.werewolf) continue;
        final said = holding(role, without: {gone}).lines.join(' ');
        expect(
          RegExp('\\b${gone.displayName}\\b').hasMatch(said),
          isFalse,
          reason: '${role.name} without ${gone.name}: $said',
        );
      }
    }
  });

  test('a card taken wins on the report card as it does in My night', () {
    for (final role in RoleId.values) {
      if (role == RoleId.minion) continue;
      expect(RoleText.taken(role, by: RoleId.robber, inGame: all).wins.lines, [
        holding(role).cases.single.then,
      ], reason: role.name);
    }
  });

  test('"Ask around" stands where a role in the set may have moved the card '
      'since the player last knew it, and only there', () {
    for (final MapEntry(key: night, value: me) in allNights.entries) {
      final report = NightReport.fromMe(me());
      // A Doppelganger moves a card only as a copy of one of the other two.
      const swappers = {RoleId.robber, RoleId.troublemaker};
      final movers = report.inGame.intersection({
        ...swappers,
        if (swappers.contains(report.dealt)) RoleId.doppelganger,
      })..remove(report.dealt);
      expect(
        report.wins.askAround,
        movers.isEmpty || _settled.contains(night) ? isNull : isNotNull,
        reason: night,
      );
    }
  });

  test('the words depend on the whole deck, not on who holds what: two '
      'players of one role and one set read the same', () {
    for (final role in copiedNights.keys) {
      final report = NightReport.fromMe(allNights[copiedNights[role]]!());
      if (report.saw != null || resultOf(role) != null) continue;
      expect(
        report.wins.cases.single.then,
        WinText.holding(
          role,
          inGame: report.inGame,
          mayHaveMoved: true,
        ).cases.single.then,
        reason: role.name,
      );
    }
  });
}
