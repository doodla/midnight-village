import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../../helpers/fresh_screen.dart';
import '../../../helpers/shell_setup.dart';

typedef _Json = Map<String, dynamic>;

/// The change to a `/me/` body, by what a player sees of it.
typedef _Changes = Map<String, void Function(_Json me)>;

/// Everything a game screen shows, one by one: the server says another value
/// and nothing else changes, and the screen shows it, as a phone that opens the
/// app then would. A part that listens to less than it shows fails here by the
/// name of what it forgot.
void main() {
  List<_Json> players(_Json me) => (me['players'] as List).cast<_Json>();
  _Json progress(_Json me) => me['progress'] as _Json;

  void later(_Json me) => me['deadline'] = '2024-03-07T21:22:22Z';
  final table = <String, void Function(_Json me)>{
    'the time left': later,
    "a friend's name": (me) => players(me)[2]['display_name'] = 'Oleander',
  };
  final tokens = <String, void Function(_Json me)>{
    "a friend's token": (me) => players(me)[2]['token'] = 'crow',
  };
  void done(_Json me) => progress(me)
    ..['done'] = 2
    ..['pending'] = [27, 28, 29];
  final counted = <String, void Function(_Json me)>{
    'two friends are done': done,
    'how many are done alone': (me) => progress(me)['done'] = 1,
    'how many it waits for': (me) => progress(me)['needed'] = 4,
    'which friend it waits for': (me) =>
        progress(me)['pending'] = [27, 28, 29, 30],
  };
  void role(_Json me) => me['your_role'] = {'original_role': 'Villager'};

  final screens = <String, _Changes>{
    'me_look_stage': {
      ...table,
      ...counted,
      'ready': (me) => me['ready'] = true,
    },
    'me_choose_prompt_seer': {
      ...table,
      ...tokens,
      'the turn': (me) => me.addAll({
        for (final key in ['action_prompt', 'your_role'])
          key: recordedMe('me_choose_prompt_robber')[key],
        'stage': 'w2.000000000005',
      }),
      'what the night told': (me) => me.addAll({
        for (final key in ['action_prompt', 'night_results'])
          key: recordedMe('me_choose_chosen')[key],
      }),
    },
    'me_discussion_choose_seer': {
      ...table,
      ...counted,
      'the deck': (me) => (me['roles_in_game'] as List).removeLast(),
      'no time limit': (me) => me['deadline'] = null,
      'ready': (me) => me['ready'] = true,
    },
    'me_voting_unpicked': {
      ...table,
      ...tokens,
      ...counted,
      'who can be voted for': (me) => me['vote_targets'] = [28, 29, 30],
      'no time limit': (me) => me['deadline'] = null,
      'a pick': (me) =>
          me['my_vote'] = {'target_player_id': 29, 'locked': false},
      'a vote': (me) =>
          me['my_vote'] = {'target_player_id': 29, 'locked': true},
      'a vote for no one': (me) =>
          me['my_vote'] = {'target_player_id': null, 'locked': true},
    },
    'me_voting_picked': {
      'another pick': (me) =>
          me['my_vote'] = {'target_player_id': 30, 'locked': false},
      'no pick': (me) => me['my_vote'] = null,
    },
  };

  /// What is seen only under a finger.
  final faces = <String, _Changes>{
    'me_look_stage': {'the card': role},
    'me_choose_prompt_seer': {'the card': role},
    'me_discussion_choose_seer': {
      'the card': role,
      'what the night told': (me) => me['night_results'] = recordedMe(
        'me_discussion_choose_seer_center',
      )['night_results'],
    },
  };

  /// A result just told is open for whoever saw it come.
  const ownToThisPhone = {'what the night told'};

  Future<ShellSetup> open(WidgetTester tester, _Json me) async {
    tester.view.physicalSize = const Size(411, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final setup = await ShellSetup.pump(
      tester,
      me,
      learned: Cue.values.toSet(),
      before: (setup) => setup.answerNightResultsSeen(),
    );
    setup.socket(connected: true);
    await _still(setup, tester);
    return setup;
  }

  Future<void> says(ShellSetup setup, WidgetTester tester, _Json me) async {
    setup.answerMe(me);
    setup.resume();
    await _still(setup, tester);
  }

  for (final MapEntry(key: sample, value: changes) in screens.entries) {
    group(sample, () {
      for (final MapEntry(key: what, value: change) in changes.entries) {
        testWidgets('$what changes, and the screen with it', (tester) async {
          final semantics = tester.ensureSemantics();
          final setup = await open(tester, recordedMe(sample));
          final before = screenDrawn(tester);
          final now = recordedMe(sample);
          change(now);
          await says(setup, tester, now);

          expect(
            apart(before, screenDrawn(tester)),
            isNotEmpty,
            reason: '$what changed and the screen did not',
          );
          Future<void> settle() => _still(setup, tester);
          await expectFresh(tester, what, settle);
          if (!ownToThisPhone.contains(what)) {
            await expectAsFromScratch(tester, what, settle);
          }
          semantics.dispose();
          await setup.close(tester);
        });
      }
    });
  }

  for (final MapEntry(key: sample, value: changes) in faces.entries) {
    group(sample, () {
      for (final MapEntry(key: what, value: change) in changes.entries) {
        testWidgets('$what changes, and what a finger opens with it', (
          tester,
        ) async {
          final setup = await open(tester, recordedMe(sample));
          final before = await heldOpen(tester);
          expect(before, isNotEmpty);
          final now = recordedMe(sample);
          change(now);
          await says(setup, tester, now);
          final after = await heldOpen(tester);
          expect(
            apart(before, after),
            isNotEmpty,
            reason: '$what changed and the face did not',
          );
          await setup.close(tester);

          final anew = await open(tester, now);
          expect(apart(after, await heldOpen(tester)), isEmpty);
          await anew.close(tester);
        });
      }
    });
  }
}

Future<void> _still(ShellSetup setup, WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await setup.settle(tester);
  }
}
