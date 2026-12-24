import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/card_movers.dart';

import '../../helpers/sheet/became_samples.dart';
import '../../helpers/sheet/night_record.dart';
import '../../helpers/sheet/story_samples.dart';

// Which roles My night says may have moved your card. Judged by playing the
// night out from what is public (docs/specs/onuw/night-phase.md: who wakes
// when; doppelganger.md: her copy acts at once, before everyone): every
// recorded night, on every deck its dealt role can be in.

/// Every recorded night, and hers joined from recorded entries.
final _told = {...allNights, ...joinedNights};

/// When a role acts, in the order of the night.
const _wakes = ['Doppelganger', 'Robber', 'Troublemaker', 'Drunk', 'Insomniac'];

/// When this phone last knew where its own card was: as dealt (-1), when it
/// moved its own card itself, or when it looked at the end.
int _knewAt(NightRecord r) {
  if (r.dealt == 'Insomniac' || r.copiedRole == 'Insomniac') return 99;
  // The server swaps a Drunk who chose nothing, so a Drunk always moved.
  if (r.dealt == 'Drunk') return _wakes.indexOf('Drunk');
  // Her copy came first of all, and what it did came at once.
  if (r.isDoppelganger) return 0;
  final took = r.acts.any((e) => e.type == 'swap_with_player');
  return took ? _wakes.indexOf('Robber') : -1;
}

/// The roles in [deck], this phone's own card left out, that can move a
/// card in front of another player after [r] last knew its own.
List<String> _mayHave(NightRecord r, Map<RoleId, int> deck) {
  int others(String role) =>
      (deck[_role(role)] ?? 0) - (r.dealt == role ? 1 : 0);
  bool inDeck(String role) => (deck[_role(role)] ?? 0) > 0;
  bool moves(String role) => switch (role) {
    'Robber' || 'Troublemaker' => others(role) > 0,
    // She moves a card only as the one she copied, anybody's, yours too.
    'Doppelganger' =>
      others(role) > 0 && (inDeck('Robber') || inDeck('Troublemaker')),
    // The Drunk moves their own card, the Insomniac none.
    _ => false,
  };
  return [
    for (final (at, role) in _wakes.indexed)
      if (at > _knewAt(r) && moves(role)) role,
  ];
}

RoleId _role(String name) =>
    RoleId.values.firstWhere((r) => r.name == name.toLowerCase());

/// Every deck of the roles that act, with the dealt role (and what a
/// Doppelganger copied) in it: each absent, once or twice.
Iterable<Map<RoleId, int>> _decks(NightRecord r) sync* {
  final roles = [for (final name in _wakes) _role(name)];
  var total = 1;
  for (final _ in roles) {
    total *= 3;
  }
  for (var n = 0; n < total; n++) {
    var rest = n;
    final deck = <RoleId, int>{RoleId.werewolf: 2, RoleId.villager: 3};
    for (final role in roles) {
      if (rest % 3 > 0) deck[role] = rest % 3;
      rest ~/= 3;
    }
    for (final held in [r.dealt, ?r.copiedRole]) {
      deck.putIfAbsent(_role(held), () => 1);
    }
    yield deck;
  }
}

List<RoleId> _movers(String night, Map<RoleId, int> deck) =>
    cardMovers(NightReport.fromMe(_told[night]!()), deck);

void main() {
  test('the recorded nights hold every role, and every role copied', () {
    final records = [for (final me in _told.values) NightRecord(me())];
    expect({for (final r in records) _role(r.dealt)}, RoleId.values.toSet());
    expect(
      {for (final r in records) ?r.copiedRole}.map(_role).toSet(),
      RoleId.values.toSet().difference({RoleId.doppelganger}),
    );
  });

  for (final night in _told.keys) {
    test('$night: on every deck, only who can have moved it since this '
        'phone last knew it', () {
      final record = NightRecord(_told[night]!());
      final report = NightReport.fromMe(_told[night]!());
      for (final deck in _decks(record)) {
        expect(
          [for (final r in cardMovers(report, deck)) r.displayName],
          _mayHave(record, deck),
          reason: '$night in $deck',
        );
      }
    });
  }

  // The same rule said outright, so a mistake in the reading above shows.
  const all = {
    RoleId.doppelganger: 1,
    RoleId.werewolf: 2,
    RoleId.robber: 1,
    RoleId.troublemaker: 1,
    RoleId.drunk: 1,
    RoleId.insomniac: 1,
    RoleId.villager: 2,
  };
  const d = RoleId.doppelganger;
  const r = RoleId.robber;
  const t = RoleId.troublemaker;
  for (final (night, movers) in [
    ('villager', [d, r, t]),
    ('seer', [d, r, t]),
    ('seer-timed-out', [d, r, t]),
    ('werewolf-pair', [d, r, t]),
    ('robber', [t]),
    ('robber-kept', [d, t]),
    ('troublemaker', [d, r]),
    ('drunk', <RoleId>[]),
    ('insomniac-same', <RoleId>[]),
    ('insomniac-changed', <RoleId>[]),
    ('doppelganger-villager', [r, t]),
    ('doppelganger-robber', [r, t]),
    ('doppelganger-troublemaker', [r, t]),
    ('doppelganger-drunk', [r, t]),
    ('doppelganger-insomniac', <RoleId>[]),
    ('doppelganger-insomniac-changed', <RoleId>[]),
  ]) {
    test(
      '$night with every swapper in the deck: '
      '${movers.isEmpty ? 'nobody' : movers.map((m) => m.name).join(', ')}',
      () {
        expect(_movers(night, all), movers);
      },
    );
  }

  test('a deck with nobody to move a card names nobody, a Doppelganger with '
      'no swapper to copy among them', () {
    const calm = {RoleId.werewolf: 2, RoleId.seer: 1, RoleId.villager: 3};
    expect(_movers('villager', calm), isEmpty);
    expect(_movers('villager', {...calm, d: 1, RoleId.drunk: 1}), isEmpty);
    expect(_movers('villager', {...calm, d: 1, r: 1}), [d, r]);
  });

  test('nothing in it comes from what really happened: /me/ carries the same '
      'night whether or not the card was moved, and only the phone\'s own '
      'results and the public deck are read', () {
    for (final night in _told.keys) {
      final me = _told[night]!();
      final before = cardMovers(NightReport.fromMe(me), all);
      // Everything else the server says to this phone, gone.
      final bare = {
        'your_role': {
          'original_role': (me['your_role'] as Map)['original_role'],
        },
        'roles_in_game': me['roles_in_game'],
        'night_results': me['night_results'],
      };
      expect(cardMovers(NightReport.fromMe(bare), all), before, reason: night);
    }
  });
}
