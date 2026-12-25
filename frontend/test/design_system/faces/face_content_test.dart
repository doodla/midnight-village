import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/copy/role_text.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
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

    test('at night: the team leads the first page as pictures, never as a '
        'sentence, in the present; a sleeper\'s card leaves "nothing to do" '
        'to the foot', () {
      final night = [
        for (final (name, me) in told)
          if (me['phase'] == 'night' && me['action_prompt'] != null) (name, me),
      ];
      expect(night, isNotEmpty);
      for (final (name, me) in night) {
        final prompt = ChoosePrompt.fromMe(me);
        final report = NightReport.fromMe(me);
        final face = report.you(prompt);
        final first = face.pages.first;
        final every = [for (final page in face.pages) ...page.lines];
        expect(
          first.name,
          (first.told?.withYou ?? false) ? isNull : isNotNull,
          reason: '$name: among the team, its word says the role',
        );
        for (final team in _teams(me)) {
          final drawn = first.told ?? first.mates;
          expect(drawn, team.told, reason: name);
          if (report.became) {
            expect(first.mates, isNotNull, reason: '$name: her role leads');
            continue;
          }
          expect(every, isNot(containsAll(team.lines)), reason: name);
          expect(first.told!.spoken, isNot(contains(' were')), reason: name);
          expect(
            first.spoken,
            startsWith(first.told!.spoken),
            reason: '$name: the team is said first, as it is seen',
          );
        }
        expect(every, isNot(contains(NightCopy.noChoice)), reason: name);
      }
    });

    test('who is on the team: the others, each a card of the team\'s role; '
        'a Werewolf and a Mason are among them, the Minion never', () {
      final pack = _you('me_choose_prompt_werewolf_pack').pages.first.told!;
      final masons = _you('me_choose_prompt_mason').pages.first.told!;
      final minion = _you('me_choose_prompt_minion').pages.first;
      expect(pack.names, ['Ida']);
      expect(masons.names, ['Fin']);
      expect(minion.told!.names, ['Cleo', 'Ida']);
      expect(
        [pack.withYou, masons.withYou, minion.told!.withYou],
        [true, true, false],
      );
      expect(
        [pack.role, masons.role, minion.told!.role],
        [RoleId.werewolf, RoleId.mason, RoleId.werewolf],
      );
      expect(minion.told!.label, NightCopy.werewolves);
      expect(minion.portrait, const RoleFacePortrait(RoleId.minion));
      expect((minion.tag, minion.name), (NightCopy.you, 'Minion'));
      expect(masons.label, NightCopy.masons);
      for (final team in [pack, masons, minion.told!]) {
        expect(team.alone, isNull);
      }
      expect(pack.spoken, contains('${NightCopy.you}, Ida'));
      expect(minion.told!.spoken, isNot(contains(NightCopy.you)));
    });

    test('nobody to show, at a glance and in the present: a lone Werewolf '
        'and a lone Mason are "Only you", a Minion with no Werewolves reads '
        '"No Werewolves"; no card for anybody', () {
      final lone = _you('me_choose_prompt_werewolf_lone').pages.single;
      expect(lone.told!.label, NightCopy.werewolves);
      expect(lone.told!.names, isEmpty);
      expect(lone.told!.alone, NightCopy.onlyYou);
      expect(lone.now, isNull, reason: 'the board\'s title says it');
      expect(lone.lines, isEmpty, reason: 'said once');

      FacePage alone(String prompt) {
        final me = recordedMe(prompt);
        for (final entry in (me['night_results'] as List).cast<Map>()) {
          (entry['revealed_info'] as Map)['teammate_names'] = <String>[];
        }
        return NightReport.fromMe(me).you(ChoosePrompt.fromMe(me)).pages.first;
      }

      final mason = alone('me_choose_prompt_mason');
      expect(mason.told!.names, isEmpty);
      expect(mason.told!.alone, NightCopy.onlyYou);
      final minion = alone('me_choose_prompt_minion');
      expect(minion.told!.names, isEmpty);
      expect(minion.told!.heading, NightCopy.noWerewolves);
      expect(minion.spoken, isNot(contains(NightCopy.noOne)));
      for (final (page, word) in [
        (lone, NightCopy.onlyYou),
        (mason, NightCopy.onlyYou),
        (minion, NightCopy.noWerewolves),
      ]) {
        expect(page.spoken, contains(word));
        expect(page.spoken, isNot(contains(' were')));
        expect(page.lines, isNot(contains(SawCopy.noWerewolves)));
      }
    });

    test('a Doppelganger who copied the Minion sees the same team, under the '
        'role she is now: that is her news', () {
      final pages = _you('me_choose_doppelganger_minion_followup').pages;
      final page = pages.single;
      expect(page.told, isNull);
      expect(page.mates!.names, ['Cleo', 'Esme']);
      expect(page.mates!.role, RoleId.werewolf);
      expect(page.name, 'Minion');
      expect(page.tag, NightCopy.youAreNow);
      expect(page.lines, [
        RoleCopy.winsLabel,
        RoleCopy.minionWins,
      ], reason: 'she never had the Minion\'s card to read');
      expect(page.notes, isEmpty);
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
    final words = [for (final page in missed.you(prompt).pages) ...page.lines];
    expect(words, [SawCopy.onlyYou, SawCopy.didNothing]);
    final seer = NightReport.fromMe(recordedMe('me_discussion_choose_seer'));
    final asked = ChoosePrompt.fromMe(recordedMe('me_choose_prompt_seer'));
    expect([
      for (final page in seer.you(asked).pages) ...page.lines,
    ], seer.saw!.lines);
  });

  test('each prompt kind the server sends has its own instruction', () {
    expect(_lines(_you('me_choose_prompt_seer').pages.first), [NightCopy.seer]);
    final villager = _you('me_choose_prompt_villager').pages.first;
    expect(villager.now, NightCopy.noChoice);
    expect(villager.lines.first, RoleCopy.winsLabel);
    expect(
      ChoosePrompt.fromMe(
        recordedMe('me_choose_prompt_werewolf_lone'),
      ).kind.instruction,
      NightCopy.loneWerewolf,
    );
    expect(_lines(_you('me_choose_prompt_doppelganger_look').pages.first), [
      NightCopy.doppelgangerLook,
    ]);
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
      'Only you. Left was: Werewolf.',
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

  test('the role text face is the role text, in its order', () {
    final face = FaceContent.roleText(RoleId.minion);
    final text = RoleText.of(RoleId.minion);
    expect(face.pages.single.name, 'Minion');
    expect(face.pages.single.tag, 'Werewolf team');
    expect(face.pages.single.rules?.role, text.role);
    expect(face.pages.single.lines, [
      RoleCopy.nightLabel,
      RoleCopy.minionNight,
      RoleCopy.minionUnseen,
      RoleCopy.winsLabel,
      RoleCopy.minionWins,
      RoleCopy.minionNoWerewolf,
      RoleCopy.shared,
    ]);
  });
}
