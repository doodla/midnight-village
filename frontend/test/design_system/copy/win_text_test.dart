import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/copy/role_text.dart';
import 'package:midnight_village/design_system/copy/win_text.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';

import '../../helpers/sheet/became_samples.dart';
import '../../helpers/sheet/every_set.dart';
import '../../helpers/sheet/night_record.dart';
import '../../helpers/sheet/story_samples.dart';

// How a player wins at the talk (My night), by the last card they know they
// have, on every recorded night; the rules are docs/specs/onuw/index.md.

const _village = 'A Werewolf dies. Or nobody dies, if no player is a Werewolf.';
const _pack = 'No Werewolf dies, and no Tanner dies.';

final _nights = {...allNights, ...joinedNights};

/// Whether another player can still move the card of the night [r] in [set],
/// from the order the roles act in (docs/specs/onuw/index.md): Doppelganger,
/// Robber, Troublemaker, Drunk, Insomniac.
bool _mayStillMove(NightRecord r, Set<RoleId> set) {
  final robber = set.contains(RoleId.robber);
  final troublemaker = set.contains(RoleId.troublemaker);
  final doppelganger = set.contains(RoleId.doppelganger);
  if (r.acts.any((e) => e.type == 'insomniac')) return false;
  if (r.isDoppelganger) return robber || troublemaker;
  final took = r.acts.any((e) => e.type == 'swap_with_player');
  return switch (r.dealt) {
    'Drunk' => false,
    'Robber' => troublemaker || (!took && doppelganger),
    'Troublemaker' => robber || doppelganger,
    _ => robber || troublemaker,
  };
}

/// Why nobody can move the card of the night [r] any more, by what its player
/// did last.
String _settled(NightRecord r) => switch (r.copiedRole ?? r.dealt) {
  'Insomniac' => "Your card can't change now.",
  'Drunk' || 'Robber' => 'Nobody swapped it after you.',
  _ => 'Nobody could swap your card.',
};

/// The card the night [r] leaves its player with, as far as they know: null
/// for one taken unseen.
String? _lastKnown(NightRecord r) {
  for (final act in r.acts) {
    switch (act.type) {
      case 'swap_with_center':
        return null;
      case 'swap_with_player':
        return act.info['new_role'] as String;
      case 'insomniac' when act.info['current_role'] != r.dealt:
        return act.info['current_role'] as String;
    }
  }
  return r.copiedRole ?? r.dealt;
}

WinText _wins(Map<String, dynamic> me) => NightReport.fromMe(me).wins;

void main() {
  final all = RoleId.values.toSet();
  WinText holding(RoleId role, {Set<RoleId> without = const {}}) =>
      WinText.holding(
        role,
        inGame: all.difference(without),
        since: RoleCopy.nobodySwaps,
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
        'someone other than a Minion or a Tanner dies.',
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

  test('in every set, the slip says the card may have been swapped, and the '
      'report card that someone may swap it, where another player still can; '
      'elsewhere the slip says why it cannot have been', () {
    for (final MapEntry(key: night, value: me) in _nights.entries) {
      final record = NightRecord(me());
      for (final set in everySetWith(rolesOf(me()))) {
        final still = _mayStillMove(record, set);
        final body = withSet(turnOver(me()), set);
        final report = NightReport.fromMe(body);
        final reason = '$night in ${set.map((r) => r.name)}';
        expect(
          report.wins.since,
          still ? RoleCopy.askAround : _settled(record),
          reason: reason,
        );
        final page = report.you(ChoosePrompt.fromMe(body)).pages.single;
        final morning = page.steps!.text.morning.lines.join(' ');
        expect(
          morning.contains('Someone may swap'),
          still,
          reason: '$reason: $morning',
        );
      }
    }
  });

  test('in every set, a player wins as the last card they know they have, a '
      'copy too', () {
    for (final MapEntry(key: night, value: me) in _nights.entries) {
      final record = NightRecord(me());
      final known = _lastKnown(record);
      for (final set in everySetWith(rolesOf(me()))) {
        final wins = NightReport.fromMe(withSet(me(), set)).wins;
        final reason = '$night in ${set.map((r) => r.name)}';
        if (known == null) {
          expect(
            wins.cases.single.then,
            startsWith('As your new card wins.'),
            reason: reason,
          );
          continue;
        }
        final role = RoleId.values.firstWhere(
          (r) => r.name == known.toLowerCase(),
        );
        final expected = WinText.holding(
          role,
          inGame: set,
          since: RoleCopy.nobodySwaps,
        );
        expect(wins.heading, expected.heading, reason: reason);
        expect(wins.cases, expected.cases, reason: reason);
      }
    }
  });

  test('in every set, the slip and the card after the night say how you win in '
      'the same words, for every role', () {
    final held = <RoleId?>{};
    for (final MapEntry(key: night, value: me) in _nights.entries) {
      for (final set in everySetWith(rolesOf(me()))) {
        final body = withSet(turnOver(me()), set);
        final report = NightReport.fromMe(body);
        final card = report
            .you(ChoosePrompt.fromMe(body), talk: true)
            .pages
            .single
            .steps!
            .text;
        final reason = '$night in ${set.map((r) => r.name)}';
        if (report.wins.cases.length == 2) {
          // The Minion's two cases: a heading and a row each on the slip.
          expect(card.role, RoleId.minion, reason: reason);
          continue;
        }
        held.add(card.role);
        expect(
          [card.wins.label, ...card.wins.lines],
          [report.wins.heading, report.wins.cases.single.then],
          reason: reason,
        );
      }
    }
    expect(held, containsAll([RoleId.drunk, RoleId.robber, RoleId.werewolf]));
    for (final set in everySetWith({RoleId.drunk})) {
      expect(
        WinText.unseen(
          inGame: set,
          since: RoleCopy.nobodyAfter,
        ).cases.single.then.contains('Werewolf'),
        set.contains(RoleId.werewolf) || set.contains(RoleId.minion),
        reason: '$set',
      );
    }
  });

  test('in every set with a Doppelganger and a Tanner, the Minion is told "a '
      'Tanner", on the card and in My night; "the" would be one of two', () {
    for (final set in everySetWith({RoleId.minion})) {
      final slip = WinText.holding(
        RoleId.minion,
        inGame: set,
        since: RoleCopy.nobodySwaps,
      ).cases.last.then;
      final card = RoleText.of(RoleId.minion, inGame: set).wins.lines.last;
      final both = set.containsAll({RoleId.doppelganger, RoleId.tanner});
      expect(slip == 'someone other than a Minion or a Tanner dies.', both);
      for (final words in [slip, card]) {
        expect(
          words.contains('a Minion or a Tanner dies'),
          both,
          reason: words,
        );
        expect(words.contains('Tanner'), set.contains(RoleId.tanner));
      }
    }
  });

  test('in every set, one who holds the Doppelganger\'s card is told that the '
      'phone does not say what she copied', () {
    const words =
        "As the role the Doppelganger copied. Your phone won't say which.";
    for (final set in everySetWith({RoleId.doppelganger})) {
      final said = WinText.holding(
        RoleId.doppelganger,
        inGame: set,
        since: RoleCopy.askAround,
      );
      expect(said.cases.single.then, words);
      expect(
        RoleText.taken(
          RoleId.doppelganger,
          by: RoleId.robber,
          inGame: set,
        ).wins.lines,
        [words],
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
          since: RoleCopy.askAround,
        ).cases.single.then,
        reason: role.name,
      );
    }
  });
}
