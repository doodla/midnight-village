import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/face_content.dart'
    show serverRole;
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/features/game/domain/end_story.dart';
import 'package:midnight_village/features/game/domain/night_timeline.dart';
import 'package:midnight_village/features/game/domain/outcome_view.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/end_board_plans.dart';
import '../../../helpers/outcome_samples.dart';

// What happened, as the board replays it (`endStoryOf`): on every recorded
// results body, and step by step on the games that each show a case: the
// Werewolves and the Seer and the Robber then the Troublemaker on the same
// card (`results`), the Doppelganger's copy and its copied look, the lone
// Werewolf's middle look, the Minion, the Masons, the Drunk and the Insomniac
// (`results_doppelganger`), a Doppelganger who copied a Werewolf and a Drunk
// the server moved (`results_tanner`), a dead card that moved
// (`results_moved_dead_card`), and roles that move cards and moved none
// (`results_tie`, `results_ten_none_moved`).

EndStory storyOf(String sample) =>
    endStoryOf(outcomeOf(recordedResults(sample)))!;

/// Player ids by name, in [sample].
Map<String, int> idsOf(String sample) => {
  for (final s in outcomeOf(recordedResults(sample)).seats) s.name: s.id,
};

StoryThread thread(CardPlace from, CardPlace to) => (from: from, to: to);

/// A line leads with the role that acted (or the team).
final _leadsWithRole = RegExp(
  '^(Werewolves|Masons|Lone Werewolf|Werewolf|Mason|Minion|Seer|Robber|'
  'Troublemaker|Drunk|Insomniac|Doppelganger) ',
);

/// "Left", "Right" or "Middle" alone: a middle card named by its side.
final _bareSide = RegExp(r'\b(Left|Right|Middle)\b');

void main() {
  final samples = [
    for (final info in ContractSamples.index)
      if (info.name.startsWith('http/game/results') &&
          info.status == 200 &&
          ContractSamples.map(info.name)['night_timeline'] != null)
        info.name.substring('http/game/'.length),
  ];

  test('every recorded game with a night is read', () {
    expect(samples, containsAll(['results', 'results_doppelganger']));
  });

  group('on every recorded game', () {
    for (final name in samples) {
      test(name, () {
        final outcome = outcomeOf(recordedResults(name));
        final story = endStoryOf(outcome)!;
        final seats = endSeatsOf(outcome);
        // The deal: what each player was dealt; the end: the settled board's
        // faces exactly (a Doppelganger shows what it copied).
        for (final s in seats) {
          expect(story.dealt.players[s.seat.id]!.face, s.dealt, reason: name);
          expect(story.last.players[s.seat.id], (
            face: s.plays,
            strip: s.copied != null ? RoleId.doppelganger : s.now,
          ), reason: s.seat.name);
        }
        expect([
          for (final f in story.last.centre) f.face,
        ], outcome.result.centerCards);
        // At the deal and after every step, every seat and every middle card
        // shows the card the server recorded there, read from the recording
        // itself: its role on the strip, and as its portrait, but for the
        // Doppelganger card in a player's hand once it has copied, which
        // shows what it copied. A card that moves keeps its own face.
        final raw =
            ContractSamples.map('http/game/$name')['night_timeline'] as Map;
        final roleOf = {
          for (final c in (raw['cards'] as List).cast<Map<dynamic, dynamic>>())
            c['card_id'] as String: serverRole(c['role']),
        };
        const movers = {'Robber', 'Troublemaker', 'Drunk'};
        final rawSteps = [
          for (final s in (raw['steps'] as List).cast<Map<dynamic, dynamic>>())
            if (s['action'] != 'skip' || movers.contains(s['role'])) s,
        ];
        // A role that moves cards, dealt to the middle, is told in a step
        // the recording has not: nobody woke for it, nothing moved.
        final inMiddle = {
          for (final card in ((raw['dealt'] as Map)['center'] as List))
            if (movers.contains(roleOf[card]!.displayName))
              roleOf[card]!.displayName,
        };
        final asleep = [
          for (final s in story.steps)
            if (s.actors.isEmpty) s,
        ];
        const end = ' in the center: no swap.';
        final toldRoles = [
          for (final s in asleep)
            ...s.line
                .substring(0, s.line.length - end.length)
                .split(RegExp(', | and ')),
        ];
        expect(toldRoles, unorderedEquals(inMiddle));
        for (final s in asleep) {
          expect(s.line, endsWith(end));
          expect(s.kind, StoryKind.still);
          expect(s.after, same(story.before(s.number - 1)));
          // Never two such steps in a row: they are told as one.
          if (s.number > 1) {
            expect(story.steps[s.number - 2].actors, isNotEmpty, reason: name);
          }
          // Its own middle cards are the ones raised in the foot.
          for (final index in s.asleep) {
            expect(
              s.line,
              contains(s.after.centre[index].strip.displayName),
              reason: name,
            );
          }
        }
        final told = [
          for (final s in story.steps)
            if (s.actors.isNotEmpty) s,
        ];
        RoleId? copied;
        void matchesRecording(
          StoryFaces faces,
          Map<dynamic, dynamic> at,
          String when,
        ) {
          void check(StoryFace f, String card, {required bool held}) {
            final role = roleOf[card]!;
            final copy = held && role == RoleId.doppelganger ? copied : null;
            expect(f, (face: copy ?? role, strip: role), reason: '$name $when');
          }

          final players = (at['players'] as Map).cast<String, String>();
          expect(faces.players.keys.toSet(), players.keys.map(int.parse));
          for (final MapEntry(:key, :value) in players.entries) {
            check(faces.players[int.parse(key)]!, value, held: true);
          }
          final centre = (at['center'] as List).cast<String>();
          expect(faces.centre, hasLength(centre.length));
          for (final (i, card) in centre.indexed) {
            check(faces.centre[i], card, held: false);
          }
        }

        matchesRecording(story.dealt, raw['dealt'] as Map, 'dealt');
        for (final (i, step) in told.indexed) {
          if (rawSteps[i]['copied_role'] case final String role) {
            copied = serverRole(role);
          }
          matchesRecording(
            step.after,
            rawSteps[i]['positions_after'] as Map,
            step.line,
          );
        }
        // Numbered in order; another role's step that did nothing is not one.
        expect(told, hasLength(rawSteps.length));
        for (final (i, step) in story.steps.indexed) {
          expect(step.number, i + 1);
          // The movers, whatever they did, in the order of the night.
          if (step.kind == StoryKind.still) {
            expect(step.threads, isEmpty);
            expect(step.line, endsWith(': no swap.'));
          }
          // The line leads with the role that acted, and never names a
          // middle card by a bare side.
          expect(step.line, matches(_leadsWithRole), reason: step.line);
          expect(step.line, isNot(matches(_bareSide)), reason: step.line);
          // Red only for the Werewolf team's own acts: read from the
          // recording's own words, not the app's team table.
          final acted = step.actors.isEmpty
              ? step.role.displayName
              : rawSteps[told.indexOf(step)]['role'] as String;
          expect(
            step.werewolf,
            const {'Werewolf', 'Minion'}.contains(acted),
            reason: '$name ${step.line}',
          );
          // A step only moves what its threads join.
          final before = story.before(i);
          for (final MapEntry(:key, :value) in step.after.players.entries) {
            if (before.players[key]!.face != value.face &&
                step.kind != StoryKind.copy) {
              expect(step.kind.moves, isTrue, reason: '$name ${step.line}');
              expect(step.places, contains(PlayerPlace(key)));
            }
          }
        }
      });
    }
  });

  test('a six-player game: the Robber then the Troublemaker on one card', () {
    final story = storyOf('results');
    final id = idsOf('results');
    PlayerPlace p(String name) => PlayerPlace(id[name]!);
    expect(
      [for (final s in story.steps) s.line],
      [
        'Werewolves Cleo and Esme meet.',
        'Seer Ana sees Cleo: Werewolf.',
        "Robber Ben takes Dev's card.",
        'Troublemaker Dev swaps Ana and Ben.',
      ],
    );
    expect(story.steps.map((s) => s.kind), [
      StoryKind.team,
      StoryKind.look,
      StoryKind.take,
      StoryKind.swap,
    ]);
    expect(story.steps.map((s) => s.werewolf), [true, false, false, false]);
    expect(story.steps[0].threads, [thread(p('Cleo'), p('Esme'))]);
    expect(story.steps[1].threads, [thread(p('Ana'), p('Cleo'))]);
    expect(story.steps[2].threads, [thread(p('Ben'), p('Dev'))]);
    expect(story.steps[3].threads, [thread(p('Ana'), p('Ben'))]);
    // Faces: Ben takes the Troublemaker; Dev swaps it on to Ana.
    RoleId face(int step, String name) =>
        story.steps[step].after.players[id[name]]!.face;
    expect(story.dealt.players[id['Ben']]!.face, RoleId.robber);
    expect(face(1, 'Ben'), RoleId.robber);
    expect(face(2, 'Ben'), RoleId.troublemaker);
    expect(face(2, 'Dev'), RoleId.robber);
    expect(face(3, 'Ana'), RoleId.troublemaker);
    expect(face(3, 'Ben'), RoleId.seer);
  });

  test('the Doppelganger, the lone Werewolf, the Minion, the Drunk and the '
      'Insomniac', () {
    final story = storyOf('results_doppelganger');
    final id = idsOf('results_doppelganger');
    PlayerPlace p(String name) => PlayerPlace(id[name]!);
    expect(
      [for (final s in story.steps) s.line],
      [
        'Doppelganger Ana copies Ben: now a Seer.',
        'Doppelganger Ana peeks at two center cards.',
        'Lone Werewolf Cleo peeks at a center card.',
        'Minion Dev sees the Werewolves.',
        'Masons Esme and Fin meet.',
        'Drunk Gus swaps with a center card.',
        'Insomniac Hana wakes: still Insomniac.',
      ],
      reason: "Ben's Seer did nothing: no step",
    );
    final [copy, copiedLook, lone, minion, masons, drunk, insomniac] =
        story.steps;
    // The copy: a look at Ben's card, and from then on Ana's card shows the
    // Seer and says "Doppelganger".
    expect(copy.kind, StoryKind.copy);
    expect(copy.threads, [thread(p('Ana'), p('Ben'))]);
    expect(story.dealt.players[id['Ana']], (
      face: RoleId.doppelganger,
      strip: RoleId.doppelganger,
    ));
    expect(copy.after.players[id['Ana']], (
      face: RoleId.seer,
      strip: RoleId.doppelganger,
    ));
    // The copied Seer's look at two middle cards.
    expect(copiedLook.kind, StoryKind.look);
    expect(copiedLook.threads, [
      thread(p('Ana'), const CenterPlace(0)),
      thread(p('Ana'), const CenterPlace(2)),
    ]);
    expect(copiedLook.werewolf, isFalse);
    // The lone Werewolf's look at the middle: red.
    expect(lone.threads, [thread(p('Cleo'), const CenterPlace(1))]);
    expect(lone.werewolf, isTrue);
    // The Minion sees the Werewolf: red, from the Minion.
    expect(minion.threads, [thread(p('Dev'), p('Cleo'))]);
    expect(minion.werewolf, isTrue);
    expect(masons.threads, [thread(p('Esme'), p('Fin'))]);
    expect(masons.werewolf, isFalse);
    // The Drunk takes the left middle card: the cards trade faces.
    expect(drunk.kind, StoryKind.take);
    expect(drunk.threads, [thread(p('Gus'), const CenterPlace(0))]);
    expect(drunk.after.players[id['Gus']]!.face, RoleId.werewolf);
    expect(drunk.after.centre[0].face, RoleId.drunk);
    expect(story.before(5).centre[0].face, RoleId.werewolf);
    // The Insomniac looks at her own card: no thread, her card is the place.
    expect(insomniac.threads, isEmpty);
    expect(insomniac.places, [p('Hana')]);
  });

  test('a Doppelganger who copied a Werewolf wakes with the Werewolves', () {
    final story = storyOf('results_tanner');
    final id = idsOf('results_tanner');
    final [copy, wolves, ..._] = story.steps;
    expect(copy.after.players[id['Ana']]!.face, RoleId.werewolf);
    expect(copy.werewolf, isFalse, reason: 'the copy is the Doppelganger’s');
    expect(wolves.line, 'Werewolves Ana and Cleo meet.');
    expect(wolves.werewolf, isTrue);
    // The Drunk the server moved (he chose nothing): still his step.
    final drunk = story.steps.firstWhere((s) => s.kind == StoryKind.take);
    expect(drunk.line, 'Drunk Gus swaps with a center card.');
  });

  test('a dead card that moved: Ben robs the Werewolf he hangs with', () {
    final story = storyOf('results_moved_dead_card');
    final id = idsOf('results_moved_dead_card');
    expect(story.steps.last.line, 'Troublemaker in the center: no swap.');
    final robbery = story.steps[story.steps.length - 2];
    expect(robbery.line, "Robber Ben takes Cleo's card.");
    expect(robbery.after.players[id['Ben']]!.face, RoleId.werewolf);
    expect(robbery.after.players[id['Cleo']]!.face, RoleId.robber);
  });

  test('a role that moves cards says so when it moved none, in its place', () {
    List<String> lines(String sample) => [
      for (final s in storyOf(sample).steps) s.line,
    ];
    expect(lines('results_tie'), [
      'Werewolves Cleo and Esme meet.',
      'Robber Ben: no swap.',
      'Troublemaker in the center: no swap.',
    ], reason: "Ana's Seer did nothing and is left out");
    expect(lines('results_ten_none_moved'), [
      'Doppelganger Annabelle Whitlock copies Rosalind Fairweather: '
          'now a Robber.',
      'Doppelganger Annabelle Whitlock: no swap.',
      'Werewolves Ida and Jo meet.',
      'Minion Wolfgang sees the Werewolves.',
      'Masons Bartholomew and Esmeralda meet.',
      'Robber Rosalind Fairweather: no swap.',
      'Troublemaker in the center: no swap.',
      'Insomniac Penelope wakes: still Insomniac.',
    ]);
    expect(
      lines('results_doppelganger_troublemaker'),
      containsAllInOrder([
        startsWith('Doppelganger Ana swaps '),
        'Troublemaker Ben: no swap.',
      ]),
    );
  });

  test('movers in the middle, one after the other, are one step and point at '
      'their own cards', () {
    final step = storyOf(
      'results_three_players',
    ).steps.singleWhere((s) => s.actors.isEmpty);
    expect(step.line, 'Robber and Troublemaker in the center: no swap.');
    expect(step.asleep, [0, 1]);
  });

  test('a step names the role its line leads with', () {
    for (final name in samples) {
      for (final s in storyOf(name).steps) {
        if (s.kind == StoryKind.team) continue;
        expect(
          s.line.replaceFirst('Lone ', ''),
          startsWith(s.role.displayName),
          reason: name,
        );
      }
    }
  });

  test('a lone Werewolf who woke alone: no thread, her own card', () {
    final story = storyOf('results_three_players');
    expect(story.steps.first.line, 'Werewolf Ana is alone.');
    expect(story.steps.first.threads, isEmpty);
    expect(story.steps.first.places, hasLength(1));
  });

  test('ten players: the steps are the recording’s', () {
    final outcome = outcomeOf(endSamples['doppelganger_10']!);
    final story = endStoryOf(outcome)!;
    expect(story.steps, hasLength(7));
    expect(story.dealt.players, hasLength(10));
  });
}
