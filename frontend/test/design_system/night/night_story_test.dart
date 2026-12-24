import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/night_story.dart';

import '../../helpers/contract/contract_samples.dart';
import '../../helpers/sheet/became_samples.dart';
import '../../helpers/sheet/night_record.dart';
import '../../helpers/sheet/story_samples.dart';

// My night's picture story (08, held), judged by RULES a player would notice,
// each read against the night's own record (night_record.dart, from the API
// contract): which other cards, face up in which role, which names the one
// sentence carries. Every night is a recorded talk `/me/`
// (story_samples.dart), so no test names a player, a seat or a role of one
// game: a different recorded game changes nothing here.

/// A role as the server writes it ("Werewolf"), read from the enum's own
/// name, not from the app's display words.
extension on RoleId {
  String get canonical => name[0].toUpperCase() + name.substring(1);
}

/// Every recorded night, and hers joined from recorded entries.
final _told = {...allNights, ...joinedNights};

NightStory _story(String night) =>
    NightStory.of(NightReport.fromMe(_told[night]!()));

NightRecord _record(String night) => NightRecord(_told[night]!());

/// A card as the record writes it: "Ben:Seer", "Left:down".
String _card(StoryCard c) => card(c.label, c.role?.canonical);

/// Every card but this phone's own.
List<StoryCard> _othersOf(NightStory s) => [
  for (final row in s.rows)
    for (final c in row)
      if (c.who != StoryWho.you) c,
];

/// The nights whose record satisfies [test], never none (a rule about nothing
/// would pass for ever).
List<String> _nights(bool Function(NightRecord r) test) {
  final nights = [
    for (final n in _told.keys)
      if (test(_record(n))) n,
  ];
  if (nights.isEmpty) throw StateError('a rule with no night to hold it');
  return nights;
}

/// One of a role, in a sentence: "a Seer", "an Insomniac".
String _one(String role) =>
    '${RegExp('^[AEIOU]').hasMatch(role) ? 'an' : 'a'} $role';

bool _acts(NightRecord r, String type) => r.acts.any((e) => e.type == type);

/// A night of a role dealt as itself (not a Doppelganger's copy).
bool _own(NightRecord r, String type) => !r.isDoppelganger && _acts(r, type);

/// The names of a sentence, as the story marks them.
List<String> _marked(NightStory s) => [
  for (final p in s.line.parts)
    if (p.name) p.text,
];

bool _says(String text, String word) =>
    RegExp('\\b${RegExp.escape(word)}\\b').hasMatch(text);

void main() {
  test('every recorded talk of a night is a night of the story', () {
    final recorded = {
      for (final s in ContractSamples.index)
        if (s.isHttp &&
            s.status == 200 &&
            s.name.startsWith('http/game/me_discussion_choose_'))
          s.name.substring('http/game/'.length),
    };
    expect(nightSamples.values.toSet().containsAll(recorded), isTrue);
  });

  for (final night in _told.keys) {
    test('$night: this phone is first, its card as its night left it; the '
        'other cards are what the record shows', () {
      final story = _story(night);
      final record = _record(night);
      final you = story.cardAt(NightStory.youRef);
      expect(you.who, StoryWho.you);
      expect(_card(you), record.yours);
      expect(
        [for (final c in _othersOf(story)) _card(c)]..sort(),
        [...record.cards]..sort(),
      );
    });
  }

  group('a look at a player', () {
    for (final night in _nights((r) => _own(r, 'peek_player'))) {
      test('$night: one other card, face up, the player and role the record '
          'names', () {
        final story = _story(night);
        final look = _record(night).acts.single.info;
        final others = _othersOf(story);
        expect(others, hasLength(1));
        expect(others.single.faceUp, isTrue);
        expect(others.single.label, look['target_name']);
        expect(others.single.role?.canonical, look['role']);
        expect(story.line.text, contains(look['target_name'] as String));
        expect(_says(story.line.text, look['role'] as String), isTrue);
      });
    }
  });

  group('a swap of two others (the Troublemaker)', () {
    for (final night in _nights((r) => _own(r, 'swap_others'))) {
      test('$night: exactly the two players the record names, both face '
          'down, both in the sentence', () {
        final story = _story(night);
        final swap = _record(night).acts.single.info;
        final pair = [swap['player1_name'], swap['player2_name']];
        final others = _othersOf(story);
        expect([for (final c in others) c.label], unorderedEquals(pair));
        expect(others.every((c) => !c.faceUp), isTrue);
        for (final name in pair) {
          expect(story.line.text, contains(name as String));
        }
      });
    }
  });

  group('the Insomniac', () {
    final nights = _nights((r) => _own(r, 'insomniac'));
    for (final night in nights) {
      test('$night: one card, yours, face up in the role the record ends '
          'on; the sentence says still or now', () {
        final story = _story(night);
        final record = _record(night);
        final current = record.acts.single.info['current_role'] as String;
        expect(_othersOf(story), isEmpty);
        expect(story.cardAt(NightStory.youRef).role?.canonical, current);
        final text = story.line.text;
        expect(_says(text, current), isTrue);
        expect(_says(text, current == record.dealt ? 'still' : 'now'), isTrue);
      });
    }

    test('the recordings hold a card that stayed and one that changed', () {
      expect(
        {
          for (final n in nights)
            _record(n).acts.single.info['current_role'] == _record(n).dealt,
        },
        {true, false},
      );
    });
  });

  group('a Doppelganger', () {
    for (final night in _nights((r) => r.isDoppelganger && r.copy != null)) {
      test('$night: her copy sits beside her card, the player and role the '
          'record names; the sentence opens on it', () {
        final story = _story(night);
        final record = _record(night);
        expect(story.rows.first.first.who, StoryWho.you);
        final copy = story.rows.first[1];
        expect(copy.label, record.copiedName);
        expect(copy.role?.canonical, record.copiedRole);
        expect(
          story.line.text,
          startsWith(
            record.copyWentOn
                ? 'You became ${_one(record.copiedRole!)}'
                : 'You copied ${record.copiedName}',
          ),
        );
      });

      test('$night: then her copy\'s own rule: its entries show the cards '
          'they show for the role dealt', () {
        final record = _record(night);
        final rest = [for (final e in record.acts) ...record.cardsOf(e)];
        final shown = [for (final c in _othersOf(_story(night))) _card(c)]
          ..remove(card(record.copiedName!, record.copiedRole));
        expect(shown..sort(), rest..sort());
      });

      test('$night: a team she joined shows the one she copied once', () {
        final record = _record(night);
        if (!record.acts.any((e) => e.type == 'see_team')) return;
        final shown = [for (final c in _othersOf(_story(night))) c.label];
        expect(shown.where((n) => n == record.copiedName), hasLength(1));
        expect(shown.toSet(), hasLength(shown.length));
      });
    }

    for (final night in _nights((r) => r.isDoppelganger && r.copy != null)) {
      test('$night: her dealt card, wherever it lies now, is the role she '
          'copied over her strip, as the end board draws it', () {
        final hers = [
          for (final c in _story(night).rows.expand((row) => row))
            if (c.role == RoleId.doppelganger) c,
        ];
        // An Insomniac's copy may have woken to another card.
        final gone = _record(night).acts.any(
          (e) =>
              e.type == 'insomniac' && e.info['current_role'] != 'Doppelganger',
        );
        expect(hers, hasLength(gone ? 0 : 1));
        for (final c in hers) {
          expect(c.face?.canonical, _record(night).copiedRole);
        }
      });
    }

    test('one whose copy did nothing else reads that she became the role', () {
      final quiet = _nights(
        (r) => r.isDoppelganger && r.copy != null && r.acts.isEmpty,
      );
      for (final night in quiet) {
        final record = _record(night);
        expect(
          _story(night).line.text,
          'You copied ${record.copiedName} and became '
          '${_one(record.copiedRole!)}.',
          reason: night,
        );
      }
    });

    test('two friends of one name on her team: only the one she copied is '
        'left out of the team', () {
      final me = _told['doppelganger-werewolf']!();
      final team = [
        for (final e in me['night_results'] as List)
          if ((e as Map)['revealed_info'] case {
            'teammate_names': final List<dynamic> names,
          })
            names,
      ].single;
      final copied = NightRecord(me).copiedName!;
      expect(team, [copied], reason: 'the recording has her one mate');
      team.add(copied);
      final story = NightStory.of(NightReport.fromMe(me));
      expect([for (final c in _othersOf(story)) c.label], [copied, copied]);
    });

    test('one who copied the Insomniac: still her card plays as the '
        'Insomniac, or the card she has now by its own name', () {
      final night = _nights(
        (r) => r.isDoppelganger && _acts(r, 'insomniac'),
      ).first;
      Map<String, dynamic> endingAs(String role) {
        final me = _told[night]!();
        for (final e in (me['night_results'] as List).cast<Map>()) {
          if (e['action_type'] == 'insomniac') {
            (e['revealed_info'] as Map)['current_role'] = role;
          }
        }
        return me;
      }

      final name = _record(night).copiedName;
      NightStory story(String role) =>
          NightStory.of(NightReport.fromMe(endingAs(role)));
      StoryCard now(NightStory s) => s.cardAt(NightStory.youRef);

      final kept = story('Doppelganger');
      expect(kept.line.text, 'You copied $name and are still an Insomniac.');
      expect(now(kept).face, RoleId.insomniac);
      expect(now(kept).role, RoleId.doppelganger);

      final moved = story('Seer');
      expect(moved.line.text, 'You copied $name; your card now: Seer.');
      expect(now(moved).face, RoleId.seer);
      expect(now(moved).role, RoleId.seer);
    });

    test('no other card in any night has a face that is not its role', () {
      for (final night in _told.keys) {
        final story = _story(night);
        for (final c in _othersOf(story)) {
          if (c.role == RoleId.doppelganger) continue;
          expect(c.face, c.role, reason: '$night: $c');
        }
        if (_record(night).isDoppelganger) continue;
        final you = story.cardAt(NightStory.youRef);
        expect(you.face, you.role, reason: night);
      }
    });

    test(
      'one whose look timed out has the story of the copy the server made',
      () {
        final record = _record('doppelganger-timed-out');
        expect(record.copy, isNotNull);
        expect(
          _story('doppelganger-timed-out').line.text,
          startsWith('You copied ${record.copiedName}'),
        );
      },
    );
  });

  group('cards moved unseen stay face down', () {
    for (final night in _nights((r) => _acts(r, 'swap_others'))) {
      test('$night: the players swapped are face down', () {
        final swap = _record(
          night,
        ).acts.firstWhere((e) => e.type == 'swap_others').info;
        for (final name in [swap['player1_name'], swap['player2_name']]) {
          expect(
            _othersOf(_story(night)).where((c) => c.label == name),
            anyElement((StoryCard c) => !c.faceUp),
            reason: '$name in $night',
          );
        }
      });
    }

    for (final night in _nights((r) => _acts(r, 'swap_with_center'))) {
      test('$night: the card taken from the centre is yours, face down; your '
          'dealt one lies in its place, named', () {
        final story = _story(night);
        final record = _record(night);
        final at =
            record.acts
                    .firstWhere((e) => e.type == 'swap_with_center')
                    .info['card_index']
                as int;
        expect(story.cardAt(NightStory.youRef).faceUp, isFalse);
        final centre = _othersOf(
          story,
        ).where((c) => c.who == StoryWho.center).single;
        expect(centre.label, ['Left', 'Middle', 'Right'][at]);
        expect(centre.role?.canonical, record.dealt);
      });
    }
  });

  group('a centre look', () {
    for (final night in _nights((r) => _acts(r, 'peek_center'))) {
      test('$night: all three centre cards, face up only where the record '
          'looked', () {
        final look = _record(
          night,
        ).acts.firstWhere((e) => e.type == 'peek_center');
        final at = (look.info['center_indices'] as List).cast<int>();
        final centre = _othersOf(
          _story(night),
        ).where((c) => c.who == StoryWho.center).toList();
        expect(centre.map((c) => c.label), ['Left', 'Middle', 'Right']);
        expect(
          [for (final c in centre) c.faceUp],
          [for (var i = 0; i < 3; i++) at.contains(i)],
        );
      });
    }
  });

  group('the one sentence', () {
    for (final night in _told.keys) {
      test('$night: one sentence, with the names and roles the record '
          'gives it, and no one else', () {
        final story = _story(night);
        final record = _record(night);
        final text = story.line.text;
        expect(RegExp(r'[.!?](\s|$)').allMatches(text), hasLength(1));
        expect(text, endsWith('.'));
        for (final name in record.sentenceNames) {
          expect(_says(text, name), isTrue, reason: '$name in "$text"');
        }
        for (final role in record.sentenceRoles) {
          expect(_says(text, role), isTrue, reason: '$role in "$text"');
        }
        // Nothing about anyone else's night: no player the record does not
        // name, in the sentence or on a card.
        final labels = story.rows.expand((r) => r).map((c) => c.label);
        for (final other in record.table.where(
          (n) => !record.names.contains(n),
        )) {
          expect(_says(text, other), isFalse, reason: '$other in "$text"');
          expect(labels, isNot(contains(other)), reason: other);
        }
        expect(
          _marked(story).toSet().difference({...record.names, ...record.table}),
          isEmpty,
        );
        expect(story.line.parts.map((p) => p.text).join(), text);
      });
    }

    test('a team is named as names; the rest of the sentence is plain', () {
      for (final night in _nights((r) => _own(r, 'see_team'))) {
        final team = (_record(night).acts.single.info['teammate_names'] as List)
            .cast<String>();
        expect(_marked(_story(night)), team, reason: night);
      }
    });
  });

  group('a story is this phone\'s night only', () {
    test('a Seer\'s story says nothing of a swap made on their cards', () {
      for (final night in _nights((r) => _own(r, 'peek_player'))) {
        expect(_story(night).line.text, isNot(contains('swap')), reason: night);
      }
    });

    test('a Seer who timed out has the story of one who chose nothing', () {
      for (final night in ['seer-timed-out', 'seer-skipped']) {
        expect([for (final e in _record(night).entries) e.type], ['skip']);
      }
      expect(_story('seer-timed-out'), _story('seer-skipped'));
    });

    test('threads join cards the story has', () {
      for (final night in _told.keys) {
        final story = _story(night);
        for (final link in story.links) {
          for (final ref in [link.from, link.to]) {
            expect(ref.row, inInclusiveRange(0, story.rows.length - 1));
            expect(
              ref.col,
              inInclusiveRange(0, story.rows[ref.row].length - 1),
              reason: '$night: $link',
            );
          }
        }
      }
    });
  });

  test('two cards lie side by side; with more, your own is over the '
      'others', () {
    for (final night in _nights((r) => !r.isDoppelganger)) {
      final story = _story(night);
      final others = _record(night).cards.length;
      expect(
        [for (final row in story.rows) row.length],
        switch (others) {
          0 => [1],
          1 => [2],
          _ => [1, others],
        },
        reason: night,
      );
    }
  });

  group('a card given away', () {
    const swappers = [RoleId.doppelganger, RoleId.robber, RoleId.troublemaker];
    // Who acts before each, in the rules' order.
    const before = {
      'drunk': swappers,
      'robber': [RoleId.doppelganger],
      'doppelganger-drunk': <RoleId>[],
      'doppelganger-robber': <RoleId>[],
    };
    for (final MapEntry(key: night, value: first) in before.entries) {
      test('$night: on every deck, it is face up only where nobody can have '
          'moved it before, and a story with it down names your role', () {
        for (var n = 0; n < 1 << swappers.length; n++) {
          final deck = {
            _record(night).dealt == 'Drunk' ? RoleId.drunk : RoleId.robber: 1,
            for (final (i, role) in swappers.indexed)
              if (n & (1 << i) != 0) role: 1,
          };
          // A Doppelganger moves cards only as a Robber or a Troublemaker.
          final moved = first.any(
            (r) =>
                deck.containsKey(r) &&
                (r != RoleId.doppelganger ||
                    deck.containsKey(RoleId.robber) ||
                    deck.containsKey(RoleId.troublemaker)),
          );
          final story = NightStory.of(
            NightReport.fromMe(_told[night]!()),
            deck: deck,
          );
          final swap = story.links.singleWhere(
            (l) => l.kind == StoryLinkKind.swap,
          );
          expect(story.cardAt(swap.to).faceUp, !moved, reason: '$deck');
          if (moved) {
            expect(_says(story.line.text, _record(night).dealt), isTrue);
          }
        }
      });
    }
  });

  group('who may have moved your card', () {
    const deck = {
      RoleId.doppelganger: 1,
      RoleId.robber: 1,
      RoleId.troublemaker: 1,
      RoleId.villager: 5,
    };
    NightStory story(String night, Map<RoleId, int> deck) =>
        NightStory.of(NightReport.fromMe(_told[night]!()), deck: deck);

    test('is of the deck (card_movers_test.dart), and said by a screen '
        'reader last', () {
      final slept = story('villager', deck);
      expect(slept.movers, [
        RoleId.doppelganger,
        RoleId.robber,
        RoleId.troublemaker,
      ]);
      expect(
        slept.spoken,
        endsWith(
          ' Doppelganger, Robber or Troublemaker may have moved your card.',
        ),
      );
      expect(
        story('robber', deck).spoken,
        endsWith(' Troublemaker may have moved your card.'),
      );
    });

    test('is not said at all where nobody can', () {
      for (final (night, deck) in [
        ('drunk', deck),
        ('insomniac-same', deck),
        ('villager', const {RoleId.werewolf: 2, RoleId.villager: 6}),
      ]) {
        final told = story(night, deck);
        expect(told.movers, isEmpty, reason: night);
        expect(told.spoken, isNot(contains('moved')), reason: night);
      }
    });
  });

  test('a screen reader hears the sentence, then every card', () {
    for (final night in _nights((r) => _own(r, 'swap_others'))) {
      final story = _story(night);
      final record = _record(night);
      final swap = record.acts.single.info;
      expect(
        story.spoken,
        '${story.line.text} You: ${record.dealt}. '
        '${swap['player1_name']}: face down. '
        '${swap['player2_name']}: face down.',
      );
    }
  });
}
