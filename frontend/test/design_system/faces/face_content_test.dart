import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/copy/role_text.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/faces/role_steps.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';

import '../../helpers/contract/contract_samples.dart';
import '../../helpers/sheet/sheet_data.dart';

// The faces read from what the server recorded (contract_samples/): every
// prompt, every talk.

const _game7Prompts = [
  'me_choose_prompt_seer',
  'me_choose_prompt_robber',
  'me_choose_prompt_troublemaker',
  'me_choose_prompt_villager',
  'me_choose_prompt_werewolf_lone',
];
const _game8Prompts = [
  'me_choose_prompt_drunk',
  'me_choose_prompt_insomniac',
  'me_choose_prompt_mason',
  'me_choose_prompt_minion',
  'me_choose_prompt_werewolf_pack',
];
const _game7Talks = [
  'me_discussion_choose_seer',
  'me_discussion_choose_robber',
  'me_discussion_choose_villager',
  'me_discussion_choose_werewolf_lone',
];
const _game8Talks = [
  'me_discussion_choose_doppelganger',
  'me_discussion_choose_drunk',
  'me_discussion_choose_insomniac',
  'me_discussion_choose_mason',
  'me_discussion_choose_minion',
  'me_discussion_choose_werewolf_pack',
];

FaceContent _you(String name) {
  final me = recordedMe(name);
  return NightReport.fromMe(me).you(ChoosePrompt.fromMe(me));
}

FaceContent _myNight(String name) =>
    NightReport.fromMe(recordedMe(name)).myNight;

List<String> _lines(FacePage page) => page.lines;

/// The picture on [page] shows a card for each of [names] and no other.
void _expectPartners(FacePage page, List<String> names) {
  final act = page.steps!.act;
  expect(
    [
      for (final piece in act)
        if (piece is CardPiece) piece.label,
    ],
    names,
    reason: page.name,
  );
}

/// The teams [me]'s results tell, of one other player or more.
List<NightResult> _teams(Map<String, dynamic> me) => [
  for (final entry in (me['night_results'] as List?) ?? const [])
    if (entry case {
      'action_type': 'see_team',
      'revealed_info': {'teammate_names': List(isNotEmpty: true)},
    })
      NightResult.fromEntry(entry.cast<String, dynamic>()),
];

void main() {
  group('every phone has the same number of pages at the same beat', () {
    test('04: one page, the whole card, for every role', () {
      expect(
        {
          for (final role in RoleId.values)
            FaceContent.roleText(role).pages.length,
        },
        {1},
      );
    });

    test('06: one page, with a window 1 or without; '
        'a team told at waking is on the first page, never a page (#341)', () {
      expect({for (final name in _game7Prompts) _you(name).pages.length}, {1});
      expect({for (final name in _game8Prompts) _you(name).pages.length}, {1});
    });

    test('06: no phone is told "You slept." of the window before its own', () {
      var turns = 0;
      for (final sample in ContractSamples.index) {
        if (!sample.name.startsWith('http/game/me_')) continue;
        final me = ContractSamples.map(sample.name);
        if (me['phase'] != 'night' || me['action_prompt'] == null) continue;
        final face = NightReport.fromMe(me).you(ChoosePrompt.fromMe(me));
        turns++;
        for (final page in face.pages) {
          expect(
            page.lines,
            isNot(contains(NightCopy.slept)),
            reason: sample.name,
          );
        }
      }
      expect(turns, greaterThan(10));
    });

    test('08: the result, window 1 when it ran, then the dealt card', () {
      expect(
        {for (final name in _game7Talks) _myNight(name).pages.length},
        {2},
      );
      expect(
        {for (final name in _game8Talks) _myNight(name).pages.length},
        {3},
      );
      final seer = _myNight('me_discussion_choose_seer');
      expect(_lines(seer.pages.first), ["Cleo's card was: Werewolf."]);
      expect(_lines(seer.pages.last), ['Started as Seer']);
    });
  });

  group('a role told its team (#341)', () {
    final told = [
      for (final sample in ContractSamples.index)
        if (sample.name.startsWith('http/game/me_'))
          if (ContractSamples.map(sample.name) case final me
              when _teams(me).isNotEmpty)
            (sample.name, me),
    ];

    test('at night: the team is pictures on the role\'s own card, never a '
        'sentence, in the present', () {
      final night = [
        for (final (name, me) in told)
          if (me['phase'] == 'night' && me['action_prompt'] != null) (name, me),
      ];
      expect(night, isNotEmpty);
      for (final (name, me) in night) {
        final report = NightReport.fromMe(me);
        final page = report.you(ChoosePrompt.fromMe(me)).pages.single;
        expect(
          page.steps!.over,
          report.became ? NightCopy.youAreNow : isNull,
          reason: name,
        );
        for (final team in _teams(me)) {
          final shown = team.told!;
          _expectPartners(page, shown.names);
          for (final piece in page.steps!.act.whereType<CardPiece>()) {
            expect(piece.role, shown.role, reason: name);
          }
          expect(page.lines, isNot(containsAll(team.lines)), reason: name);
          expect(page.spoken, contains(shown.spoken), reason: name);
          expect(page.spoken, isNot(contains(' were')), reason: name);
        }
        expect(page.lines, isNot(contains(NightCopy.noChoice)), reason: name);
      }
    });

    test('who is on the team: the others, each a card of the team\'s role, '
        'and short words for what they are', () {
      final pack = _you('me_choose_prompt_werewolf_pack').pages.single;
      final masons = _you('me_choose_prompt_mason').pages.single;
      final minion = _you('me_choose_prompt_minion').pages.single;
      _expectPartners(pack, ['Ida']);
      _expectPartners(masons, ['Fin']);
      _expectPartners(minion, ['Cleo', 'Ida']);
      expect(
        [pack.name, masons.name, minion.name],
        ['Werewolf', 'Mason', 'Minion'],
      );
      expect(pack.steps!.text.night.lines, [RoleCopy.otherWerewolf]);
      expect(masons.steps!.text.night.lines, [RoleCopy.otherMason]);
      expect(minion.steps!.text.night.lines, [RoleCopy.minionUnseen]);
      expect(pack.spoken, contains('Werewolves: You, Ida'));
      expect(masons.spoken, contains('Masons: You, Fin'));
      expect(minion.spoken, contains('Werewolves: Cleo, Ida'));
    });

    test('several partners are "The other Werewolves.", "The other '
        'Masons."', () {
      for (final (team, words) in const [
        (FaceTeam.werewolves(['Ida', 'Ben']), RoleCopy.otherWerewolves),
        (FaceTeam.masons(['Ida', 'Ben']), RoleCopy.otherMasons),
        (FaceTeam.minion(['Ida', 'Ben', 'Fin']), RoleCopy.minionUnseen),
      ]) {
        final steps = team.steps(RoleText.of(team.role));
        expect(steps.text.night.lines, [words]);
        expect(
          steps.act.whereType<CardPiece>().map((card) => card.label),
          team.names,
        );
      }
    });

    test('nobody to show: the answer comes first, in My night\'s own '
        'words, then only what still applies, and nothing is asked; no '
        'card for anybody', () {
      FacePage alone(String prompt) {
        final me = recordedMe(prompt);
        for (final entry in (me['night_results'] as List).cast<Map>()) {
          (entry['revealed_info'] as Map)['teammate_names'] = <String>[];
        }
        return NightReport.fromMe(me).you(ChoosePrompt.fromMe(me)).pages.single;
      }

      for (final (prompt, role, words) in const [
        (
          'me_choose_prompt_werewolf_lone',
          RoleId.werewolf,
          [
            NightStoryCopy.onlyWerewolf,
            'You may look at 1 of the 3 cards in the center.',
          ],
        ),
        (
          'me_choose_prompt_mason',
          RoleId.mason,
          [
            NightStoryCopy.onlyMason,
            "The other card went to the center. You don't look.",
          ],
        ),
        ('me_choose_prompt_minion', RoleId.minion, [SawCopy.noWerewolves]),
      ]) {
        final page = alone(prompt);
        final inGame = NightReport.fromMe(recordedMe(prompt)).inGame;
        final dealt = RoleText.of(role, inGame: inGame);
        _expectPartners(page, []);
        expect(page.steps!.text.night.lines, words, reason: role.name);
        expect(page.steps!.text.wins.lines, dealt.wins.lines);
        expect(page.steps!.text.morning.lines, dealt.morning.lines);
        for (final line in words.skip(1)) {
          expect(dealt.night.lines.single, endsWith(line), reason: role.name);
        }
        expect(words.first.allMatches(page.spoken), hasLength(1));
        expect(page.spoken, isNot(contains('?')));
        expect(page.spoken, isNot(contains(' were')));
      }
    });

    test('the Insomniac\'s own card lies face down until she has looked: a '
        'face there would read as what she saw; 04 and the sheet show the '
        'example', () {
      const at = CardPiece(null, label: NightCopy.you);
      final dealt = FaceContent.roleText(RoleId.insomniac).pages.single;
      for (final live in [
        RoleSteps.of(RoleId.insomniac, live: true),
        RoleSteps(
          RoleText.copied(RoleId.insomniac),
          act: RoleSteps.actOf(RoleText.of(RoleId.insomniac), live: true),
        ),
      ]) {
        expect(live.act.last, at);
      }
      for (final steps in [dealt.steps!, RoleSteps.sheet(RoleId.insomniac)]) {
        expect((steps.act.last as CardPiece).role, isNotNull);
      }
    });

    test('a lone Werewolf\'s card has the three center cards, face down; '
        'nobody else\'s has', () {
      final lone = _you('me_choose_prompt_werewolf_lone').pages.single;
      expect(lone.steps!.act, const [LookPiece(), CenterPiece()]);
      for (final team in const [FaceTeam.masons([]), FaceTeam.minion([])]) {
        expect(
          team.steps(RoleText.of(team.role)).act.whereType<CenterPiece>(),
          isEmpty,
        );
      }
    });

    test('a Doppelganger who copied the Minion sees the same team on the card '
        'she has become', () {
      const prompt = 'me_choose_doppelganger_minion_followup';
      final page = _you(prompt).pages.single;
      final inGame = NightReport.fromMe(recordedMe(prompt)).inGame;
      _expectPartners(page, ['Cleo', 'Esme']);
      expect(page.name, 'Minion');
      expect(page.steps!.over, NightCopy.youAreNow);
      expect(page.steps!.text.wins.lines, [
        RoleCopy.minionWins.among(inGame),
        RoleCopy.minionNoWerewolfOrCopy.among(inGame),
      ]);
    });

    test('at the talk: My night says it in the past', () {
      final talk = [
        for (final (name, me) in told)
          if (me['phase'] == 'discussion') (name, me),
      ];
      expect(talk, isNotEmpty);
      for (final (name, me) in talk) {
        final every = [
          for (final page in NightReport.fromMe(me).myNight.pages)
            ...page.lines,
        ];
        for (final team in _teams(me)) {
          expect(every, containsAll(team.lines), reason: name);
          expect(every.join(' '), contains(' were'), reason: name);
        }
      }
    });
  });

  test('once the turn is over the card says what happened, never what may '
      'still be done', () {
    final prompt = ChoosePrompt.fromMe(
      recordedMe('me_choose_prompt_werewolf_lone'),
    );
    final missed = NightReport.fromMe(recordedMe('me_talk_untimed'));
    final text = missed.you(prompt, talk: true).pages.single.steps!.text;
    expect(text.night.lines, [
      NightStoryCopy.wasOnlyWerewolf,
      SawCopy.didNothing,
    ]);
    final seer = NightReport.fromMe(recordedMe('me_discussion_choose_seer'));
    final asked = ChoosePrompt.fromMe(recordedMe('me_choose_prompt_seer'));
    final card = seer.you(asked, talk: true).pages.single;
    expect(card.steps!.text.past, isTrue);
    expect(card.lines, isNot(contains(NightCopy.seer)));
  });

  test('each prompt kind the server sends has its own instruction, for the '
      'board; the held card is the role\'s own', () {
    for (final (name, role, instruction) in [
      ('seer', RoleId.seer, NightCopy.seer),
      ('villager', RoleId.villager, NightCopy.noChoice),
      ('doppelganger_look', RoleId.doppelganger, NightCopy.doppelgangerLook),
    ]) {
      final me = recordedMe('me_choose_prompt_$name');
      expect(ChoosePrompt.fromMe(me).kind.instruction, instruction);
      final page = _you('me_choose_prompt_$name').pages.single;
      final inGame = NightReport.fromMe(me).inGame;
      expect(page.steps, RoleSteps.of(role, inGame: inGame), reason: name);
    }
    expect(
      ChoosePrompt.fromMe(
        recordedMe('me_choose_prompt_werewolf_lone'),
      ).kind.instruction,
      NightCopy.loneWerewolf,
    );
    // A kind the server adds later is a plain board, never a throw.
    final unknown = NightPrompt.fromKind('not_a_kind');
    expect(unknown.title, NightCopy.chooseNone);
    expect(unknown.go.fill({'cards': 'Cleo'}), 'Choose Cleo');
    expect(unknown.pass, NightCopy.skip);
  });

  test('every prompt kind has its button words, so none can crash a board: '
      '"Choose {cards}" and "Skip" where nothing better is said', () {
    for (final prompt in NightPrompt.values) {
      expect(
        prompt.go.fill({'cards': 'Cleo'}),
        allOf(contains('Cleo'), isNot(contains('{'))),
        reason: prompt.kind,
      );
      expect(prompt.pass, isNotEmpty, reason: prompt.kind);
    }
    final fallback = NightPrompt.fromKind('none');
    expect(fallback.go.fill({'cards': 'Cleo'}), 'Choose Cleo');
    expect(fallback.pass, 'Skip');
    expect(
      NightPrompt.fromKind('not_a_kind').go.fill({'cards': 'a'}),
      isNotEmpty,
    );
  });

  test("the Doppelganger's held line and her title agree: a player's role", () {
    final prompt = NightPrompt.fromKind('doppelganger_look');
    expect(prompt.instruction, "Copy 1 player's role.");
    expect(prompt.title, "Copy a player's role");
  });

  test('the results fill their lines with names, cards and roles', () {
    String result(String name) => _lines(_myNight(name).pages.first).join(' ');
    expect(result('me_discussion_choose_robber'), "You took Ana's card: Seer.");
    expect(
      result('me_discussion_choose_werewolf_lone'),
      'You were the only Werewolf. Left was: Werewolf.',
    );
    expect(result('me_discussion_choose_villager'), NightCopy.slept);
    // Chose, and nothing picked meant anything: the server says so.
    expect(
      result('me_discussion_choose_seer_nothing_chosen'),
      SawCopy.didNothing,
    );
    expect(result('me_discussion_choose_drunk'), 'You took Middle, unseen.');
    expect(
      result('me_discussion_choose_minion'),
      'Werewolves were: Cleo, Ida.',
    );
    expect(result('me_discussion_choose_mason'), 'Masons were: Fin.');
    expect(
      result('me_discussion_choose_insomniac'),
      'Your card now: Insomniac.',
    );
    expect(
      result('me_discussion_choose_werewolf_pack'),
      'Werewolves were: Ida.',
    );
    final doppelganger = _myNight('me_discussion_choose_doppelganger');
    expect(_lines(doppelganger.pages[1]), [
      'You copied Ben.',
      'Left was: Villager. Middle was: Villager.',
    ]);
  });

  test('every line is a fact of the night: nothing says "now" but the '
      "Insomniac's, who looks last", () {
    for (final name in _game7Talks.followedBy(_game8Talks)) {
      for (final page in _myNight(name).pages) {
        for (final line in page.lines) {
          if (line.contains('now')) {
            expect(name, 'me_discussion_choose_insomniac', reason: line);
          }
        }
      }
    }
  });

  test('the portrait is the card seen, or the moon when nothing was', () {
    final seer = _myNight('me_discussion_choose_seer').pages.first;
    expect(seer.portrait, const RoleFacePortrait(RoleId.werewolf));
    for (final name in [
      'me_discussion_choose_villager',
      'me_discussion_choose_drunk',
    ]) {
      expect(_myNight(name).pages.first.portrait, isA<MoonFacePortrait>());
    }
  });

  test('a result the app does not know is a broken payload', () {
    final me = recordedMe('me_discussion_choose_seer');
    ((me['night_results'] as List).first as Map)['action_type'] = 'unknown';
    expect(() => NightReport.fromMe(me), throwsA(isA<FormatException>()));
  });

  test('the role text face is the role text, in its order, on the screen and '
      'read aloud', () {
    for (final role in RoleId.values) {
      final page = FaceContent.roleText(role).pages.single;
      final text = RoleText.of(role);
      expect(page.name, role.displayName);
      expect(page.steps, RoleSteps.of(role));
      expect(page.lines, text.lines);
      var from = 0;
      for (final words in [role.displayName, ...text.lines]) {
        final said = words.replaceAll(RegExp(r'\.$'), '');
        final at = page.spoken.indexOf(said, from);
        expect(at, isNonNegative, reason: '${role.name}: $words, in order');
        from = at + said.length;
      }
    }
  });
}
