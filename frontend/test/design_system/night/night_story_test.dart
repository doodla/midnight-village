import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/copy/role_text.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/night_story.dart';
import 'package:midnight_village/features/lobby/domain/role_config.dart';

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
    test('$night: this phone is on top as dealt, the other cards are what '
        'the record shows', () {
      final story = _story(night);
      final record = _record(night);
      final you = story.cardAt(NightStory.youRef);
      expect(you.who, StoryWho.you);
      expect(you.label, 'You');
      expect(you.faceUp, isTrue);
      expect(you.role?.canonical, record.dealt);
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
      test('$night: one "Now" card, face up, in the role the record ends '
          'on; the sentence says still or now', () {
        final story = _story(night);
        final record = _record(night);
        final current = record.acts.single.info['current_role'] as String;
        final others = _othersOf(story);
        expect(others, hasLength(1));
        expect(others.single.who, StoryWho.now);
        expect(others.single.label, 'Now');
        expect(others.single.role?.canonical, current);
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
          // A changed card is the news; whom she copied is said where her own
          // card is not drawn.
          (record.foundChanged ? story.inChips : story.line).text,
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
      test('$night: her own card is the role she copied over her strip, as '
          'the end board draws it', () {
        final you = _story(night).cardAt(NightStory.youRef);
        expect(you.role, RoleId.doppelganger);
        expect(you.face?.canonical, _record(night).copiedRole);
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
      StoryCard now(NightStory s) =>
          _othersOf(s).singleWhere((c) => c.who == StoryWho.now);

      final kept = story('Doppelganger');
      expect(kept.line.text, 'You copied $name and are still an Insomniac.');
      expect(now(kept).face, RoleId.insomniac);
      expect(now(kept).role, RoleId.doppelganger);

      final moved = story('Seer');
      expect(moved.line.text, 'Swapped! You are now the Seer.');
      expect(now(moved).face, RoleId.seer);
      expect(now(moved).role, RoleId.seer);
    });

    test('no other card in any night has a face that is not its role', () {
      for (final night in _told.keys) {
        final story = _story(night);
        for (final c in _othersOf(story)) {
          if (c.who == StoryWho.now) continue;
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
      test('$night: the centre cards are all face down', () {
        final centre = _othersOf(
          _story(night),
        ).where((c) => c.who == StoryWho.center);
        expect(centre, hasLength(3));
        expect(centre.every((c) => !c.faceUp), isTrue);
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
        final two =
            record.foundChanged || text.startsWith(NightStoryCopy.wasOnlyMason);
        expect(
          RegExp(r'[.!?](\s|$)').allMatches(text),
          hasLength(two ? 2 : 1),
          reason: '"Swapped!", and where the other Mason card was, stand alone',
        );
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

    test('a taken card is what the player became: "the" for a role no set '
        'holds twice, else "a"', () {
      for (final role in RoleId.values) {
        expect(
          RoleText.theOne(role),
          RoleConfig.maxCount(role) > 1
              ? _one(role.displayName)
              : 'the ${role.displayName}',
        );
      }
      for (final night in _nights((r) => _acts(r, 'swap_with_player'))) {
        final info = _record(
          night,
        ).entries.firstWhere((e) => e.type == 'swap_with_player').info;
        final role = RoleId.values.singleWhere(
          (r) => r.canonical == info['new_role'],
        );
        expect(
          _story(night).line.text,
          endsWith(
            "took ${info['target_name']}'s card and became "
            '${RoleText.theOne(role)}.',
          ),
          reason: night,
        );
      }
    });

    test('a Seer who timed out has the story of one who chose nothing', () {
      for (final night in ['seer-timed-out', 'seer-skipped']) {
        expect([for (final e in _record(night).entries) e.type], ['skip']);
      }
      final (late, passed) = (_story('seer-timed-out'), _story('seer-skipped'));
      expect(late.line.text, passed.line.text);
      expect(late.rows, passed.rows);
      expect(late.wins.cases, passed.wins.cases);
    });

    test('threads join cards the story has', () {
      for (final night in _told.keys) {
        final story = _story(night);
        for (final link in story.links) {
          for (final ref in [link.from, link.to, ?link.pair]) {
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

  test('a screen reader hears the sentence, every card, then the win', () {
    for (final night in _nights((r) => _own(r, 'swap_others'))) {
      final story = _story(night);
      final record = _record(night);
      final swap = record.acts.single.info;
      expect(
        story.spoken,
        '${story.line.text} You: ${record.dealt}. '
        '${swap['player1_name']}: face down. '
        '${swap['player2_name']}: face down. '
        '${story.wins.lines.join(' ')}',
      );
    }
  });
}
