import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/primitives/setting_row.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart'
    show AppScreen;
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart'
    show MyNightPanel;
import 'package:midnight_village/features/lobby/presentation/show_code_page.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';
import 'package:midnight_village/features/settings/presentation/settings_sheet.dart';

import '../../helpers/component_sheet.dart' show holdDown;
import '../../helpers/contract/contract_samples.dart';
import '../../helpers/contract/server_json.dart';
import '../../helpers/finger.dart';
import '../../helpers/game_events.dart';
import '../../helpers/mock_http_client.dart';
import '../../helpers/shell_setup.dart';
import '../../helpers/table_setup.dart';

// The table goes on under "Show the code": the slip on the page is the same,
// and comes at the same moment, on every phone at the table; and the page goes
// by itself when the table is no longer this phone's.

final _row = find.widgetWithText(SettingRow, SettingsCopy.showCode);
final _page = find.byType(ShowCodePage);
final _slip = find.descendant(of: _page, matching: find.byType(PaperScrap));

Future<void> _pass(WidgetTester tester, int milliseconds) async {
  for (var i = 0; i < milliseconds; i += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _open(WidgetTester tester) async {
  await pressLikeAFinger(tester, find.byType(SettingsOpener));
  await _pass(tester, 600);
  await pressLikeAFinger(tester, _row);
  await _pass(tester, 600);
  expect(_page, findsOneWidget);
}

/// All a player, or a reader, gets of the page.
List<Object> _all(WidgetTester tester) => [
  for (final e
      in find.descendant(of: _page, matching: find.byType(RichText)).evaluate())
    (e.widget as RichText).text.toPlainText(),
  for (final node in tester.semantics.simulatedAccessibilityTraversal())
    (node.label, node.rect.size),
];

/// The villager's phone as the cards are looked at: its own recorded `/me/` of
/// the night, at the recorded look's stage.
Map<String, dynamic> _villagerLooks() {
  final look = recordedMe('me_look_stage');
  return withValues(recordedMe('me_choose_prompt_villager'), {
    for (final key in ['current_wave', 'stage', 'action_prompt', 'ready'])
      if (look.containsKey(key)) key: look[key],
  });
}

final _face = find.byType(HeldFace);

/// The Seer's look at Cleo's card, its answer still on its way.
Future<(ShellSetup, void Function())> _looking(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_prompt_seer'),
    learned: {...Cue.values},
    appRoutes: true,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  s.answerPost('/action/', 'game/choose_submitted_seer');
  final post = s.http.hold(
    method: 'POST',
    path: '/onuw/games/${s.gameId}/action/',
  );
  await pressLikeAFinger(tester, find.text('Cleo').last);
  await tester.pump();
  await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
  await _pass(tester, 100);
  return (s, post.release);
}

/// The page closed, no face from its first frame out to its last; then the
/// result is behind "You", at the first hold, and was not sent as seen.
Future<void> _closesOnTheResultHidden(
  WidgetTester tester,
  ShellSetup s, {
  void Function()? asItGoes,
}) async {
  await pressLikeAFinger(
    tester,
    find.descendant(of: _page, matching: find.byType(PrimaryButton)),
  );
  await tester.pump(const Duration(milliseconds: 10));
  expect(_page, findsOneWidget);
  asItGoes?.call();
  for (var i = 0; i < 60; i++) {
    expect(_face, findsNothing);
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(_page, findsNothing);
  final finger = await holdDown(
    tester,
    find.ancestor(
      of: find.text(NightCopy.you),
      matching: find.byType(FaceDownCard),
    ),
  );
  expect(
    find.descendant(of: _face, matching: find.textContaining('Cleo')),
    findsWidgets,
  );
  expect(s.posts('/night-results/seen/'), 0);
  await finger.up();
  await _pass(tester, 300);
  expect(_face, findsNothing);
}

/// The day comes to a phone: its own talk, then everybody's.
void _dawn(ShellSetup s, String talk) {
  final me = recordedMe(talk);
  s
    ..answerMe(me)
    ..ws.addServerEvent(GameEvents.ownView(me))
    ..ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
}

final _note = find.byType(SealedNote);

/// The page closed over the morning: no face from its first frame out until
/// long after the day stands, nothing sent as seen; then the night is in My
/// night, and is seen as it is held.
Future<void> _closesOnTheMorning(
  WidgetTester tester,
  ShellSetup s,
  String night, {
  void Function()? asItGoes,
}) async {
  await pressLikeAFinger(
    tester,
    find.descendant(of: _page, matching: find.byType(PrimaryButton)),
  );
  await tester.pump(const Duration(milliseconds: 10));
  expect(_page, findsOneWidget);
  asItGoes?.call();
  for (var i = 0; i < 250; i++) {
    expect(_face, findsNothing, reason: 'frame $i from Close');
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(_page, findsNothing);
  expect(s.screenOn(tester), AppScreen.talk);
  expect((tester.widget(_note) as SealedNote).open, isFalse);
  expect(s.posts('/night-results/seen/'), 0);
  final finger = await holdDown(tester, _note);
  expect(
    find.descendant(
      of: find.byType(MyNightPanel),
      matching: find.textContaining(night),
    ),
    findsWidgets,
  );
  expect(s.posts('/night-results/seen/'), 1);
  await finger.up();
  await _pass(tester, 300);
}

/// A phone in the night, [cues] learned.
Future<ShellSetup> _night(
  WidgetTester tester,
  String sample, {
  Set<Cue>? cues,
}) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe(sample),
    learned: cues ?? {...Cue.values},
    appRoutes: true,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  return s;
}

void main() {
  // One phone that has something to do in the stage that comes, one that has
  // nothing.
  final phones = <String, List<(String, List<Map<String, dynamic>>)>>{
    'the cards, the night, the talk': [
      (
        'the Seer',
        [
          recordedMe('me_look_stage'),
          recordedMe('me_choose_prompt_seer'),
          recordedMe('me_discussion_choose_seer'),
        ],
      ),
      (
        'a Villager',
        [
          _villagerLooks(),
          recordedMe('me_choose_prompt_villager'),
          recordedMe('me_discussion_choose_villager'),
        ],
      ),
    ],
    'the night\'s first turn, its second, the talk': [
      (
        'the Doppelganger, whose turn the first is',
        [
          recordedMe('me_choose_prompt_doppelganger_look'),
          recordedMe('me_window_2_doppelganger_acted'),
          recordedMe('me_discussion_choose_doppelganger'),
        ],
      ),
      (
        'a Werewolf, whose turn the second is',
        [
          recordedMe('me_choose_prompt_window1_sleeper'),
          recordedMe('me_choose_prompt_werewolf_pack'),
          recordedMe('me_discussion_choose_werewolf_pack'),
        ],
      ),
    ],
  };
  for (final MapEntry(key: name, value: seats) in phones.entries) {
    testWidgets('$name: at each the slip comes, the same with a turn and '
        'without one', (tester) async {
      final semantics = tester.ensureSemantics();
      final seen = <String, List<List<Object>>>{};
      for (final (who, stages) in seats) {
        final pages = seen[who] = [];
        for (var from = 0; from + 1 < stages.length; from++) {
          final s = await ShellSetup.pump(
            tester,
            stages[from],
            learned: {...Cue.values},
            appRoutes: true,
            before: (s) => s.answerNightResultsSeen(),
          );
          await s.settle(tester);
          await _open(tester);
          await _pass(tester, 1000);
          expect(_slip, findsNothing, reason: '$who, before it');
          pages.add(_all(tester));
          s
            ..answerMe(stages[from + 1])
            ..ws.addServerEvent(GameEvents.ownView(stages[from + 1]));
          // The moment itself: no phone hears of it later than another.
          await _pass(tester, 100);
          expect(_slip, findsOneWidget, reason: '$who, at stage ${from + 1}');
          await _pass(tester, 600);
          pages.add(_all(tester));
          // It stays, as it is, for as long as the page is open.
          await _pass(tester, 5000);
          expect(_all(tester), pages.last);
          await s.close(tester);
        }
      }
      expect(seen.values.first, seen.values.last);
      semantics.dispose();
    });
  }

  testWidgets('this phone\'s own part in a stage brings no slip', (
    tester,
  ) async {
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_choose_prompt_seer'),
      learned: {...Cue.values},
      appRoutes: true,
    );
    await s.settle(tester);
    await _open(tester);
    s
      ..answerMe(recordedMe('me_choose_chosen'))
      ..resume();
    await s.settle(tester);
    expect(_page, findsOneWidget);
    expect(_slip, findsNothing);
    await tester.binding.handlePopRoute();
    await _pass(tester, 600);
    expect(_page, findsNothing);
    expect(find.text(NightCopy.chosen), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('a night result that comes under the page is not face up as the '
      'page closes: it waits behind "You"', (tester) async {
    final (s, answer) = await _looking(tester);
    await _open(tester);
    answer();
    await _pass(tester, 600);
    expect(_page, findsOneWidget);
    expect(_face, findsNothing);
    await _closesOnTheResultHidden(tester, s);
    await s.close(tester);
  });

  testWidgets('nor is one that comes while the page goes out', (tester) async {
    final (s, answer) = await _looking(tester);
    await _open(tester);
    await _closesOnTheResultHidden(tester, s, asItGoes: answer);
    await s.close(tester);
  });

  testWidgets('a night result already up under the settings goes as the page '
      'opens, and waits behind "You"', (tester) async {
    final (s, answer) = await _looking(tester);
    await pressLikeAFinger(tester, find.byType(SettingsOpener));
    await _pass(tester, 600);
    answer();
    await _pass(tester, 600);
    expect(_face, findsOneWidget);
    await pressLikeAFinger(tester, _row);
    await _pass(tester, 600);
    expect(_page, findsOneWidget);
    expect(_face, findsNothing);
    await _closesOnTheResultHidden(tester, s);
    await s.close(tester);
  });

  group('the day comes under the page: no card is face up as it closes, the '
      'night is in My night, unread', () {
    const insomniac = 'me_choose_prompt_insomniac';
    const wakesTo = 'me_discussion_choose_insomniac';

    for (final open in [3000, 60000]) {
      testWidgets('the Insomniac, closed $open ms later', (tester) async {
        final s = await _night(tester, insomniac);
        await _open(tester);
        _dawn(s, wakesTo);
        await _pass(tester, open);
        await _closesOnTheMorning(tester, s, 'Insomniac');
        await s.close(tester);
      });

      testWidgets('the Seer who picked and never chose, closed $open ms '
          'later', (tester) async {
        final s = await _night(tester, 'me_choose_prompt_seer');
        await pressLikeAFinger(tester, find.text('Cleo').last);
        await _pass(tester, 300);
        await _open(tester);
        _dawn(s, 'me_discussion_choose_seer');
        await _pass(tester, open);
        await _closesOnTheMorning(tester, s, 'Cleo');
        await s.close(tester);
      });
    }

    testWidgets('the Seer who chose, her answer coming with the day', (
      tester,
    ) async {
      final (s, answer) = await _looking(tester);
      await _open(tester);
      answer();
      _dawn(s, 'me_discussion_choose_seer');
      await _pass(tester, 3000);
      await _closesOnTheMorning(tester, s, 'Cleo');
      await s.close(tester);
    });

    testWidgets('the day comes while the page goes out', (tester) async {
      final s = await _night(tester, insomniac);
      await _open(tester);
      await _closesOnTheMorning(
        tester,
        s,
        'Insomniac',
        asItGoes: () => _dawn(s, wakesTo),
      );
      await s.close(tester);
    });

    testWidgets('a card already over the talk goes as the page opens', (
      tester,
    ) async {
      final s = await _night(tester, insomniac);
      _dawn(s, wakesTo);
      await _pass(tester, 6000);
      expect(_face, findsOneWidget);
      await _open(tester);
      expect(_face, findsNothing);
      await _closesOnTheMorning(tester, s, 'Insomniac');
      await s.close(tester);
    });

    testWidgets('My night stirs once the page is gone where it was never '
        'opened, with a card and without one', (tester) async {
      final note = find.byType(SealedNote, skipOffstage: false);
      int stir() => (tester.widget(note) as SealedNote).stir;
      for (final role in ['insomniac', 'villager']) {
        final s = await _night(
          tester,
          'me_choose_prompt_$role',
          cues: {...Cue.values}..remove(Cue.myNight),
        );
        await _open(tester);
        _dawn(s, 'me_discussion_choose_$role');
        await _pass(tester, 3000);
        expect(stir(), 0, reason: role);
        await tester.binding.handlePopRoute();
        await _pass(tester, 600);
        expect(_page, findsNothing);
        expect(stir(), 1, reason: role);
        await s.close(tester);
      }
    });
  });

  testWidgets('the day comes under the settings alone: the card is up as they '
      'close', (tester) async {
    final s = await _night(tester, 'me_choose_prompt_insomniac');
    await pressLikeAFinger(tester, find.byType(SettingsOpener));
    await _pass(tester, 600);
    _dawn(s, 'me_discussion_choose_insomniac');
    await _pass(tester, 3000);
    await tester.binding.handlePopRoute();
    await _pass(tester, 600);
    expect(find.byType(SettingsSheet), findsNothing);
    expect(_face, findsOneWidget);
    await s.close(tester);
  });

  testWidgets('opened before the phone knows its place in the game: hearing it '
      'is no move, the next stage is', (tester) async {
    final me = recordedMe('me_look_stage');
    final s = await ShellSetup.pump(
      tester,
      me,
      learned: {...Cue.values},
      appRoutes: true,
      before: (s) => s.failMe(),
    );
    await _pass(tester, 600);
    await _open(tester);
    s
      ..answerMe(me)
      ..resume();
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.yourCard);
    expect(_page, findsOneWidget);
    expect(_slip, findsNothing);
    s
      ..answerMe(recordedMe('me_choose_prompt_seer'))
      ..resume();
    await s.settle(tester);
    expect(_slip, findsOneWidget);
    await s.close(tester);
  });

  testWidgets('from the end board: the table goes back to 02, host and guest '
      'see it', (tester) async {
    final me = recordedMe('me_results');
    final s = await ShellSetup.pump(
      tester,
      me,
      learned: {...Cue.values},
      appRoutes: true,
    );
    await s.settle(tester);
    await _open(tester);
    s
      ..http.answer('GET', '/lobbies/${me['lobby_code']}/', s.playedAgain())
      ..answerTable(
        serverMyTable(code: me['lobby_code'] as String, isHost: true),
      )
      ..resume();
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.table);
    expect(_page, findsOneWidget);
    expect(_slip, findsOneWidget);
    await s.close(tester);
  });

  group('the table is no longer this phone\'s: the page goes by itself', () {
    testWidgets('the game is gone', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_talk_ready'),
        learned: {...Cue.values},
        appRoutes: true,
      );
      await s.settle(tester);
      s.answerHome();
      await _open(tester);
      s
        ..refuseMe()
        ..answerTable(serverMyTable())
        ..resume();
      await s.settle(tester);
      expect(_page, findsNothing);
      expect(find.byType(SettingsSheet), findsNothing);
      expect(find.text(JoinCopy.nameHint), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('the waiting table is gone: 02 is there and says so', (
      tester,
    ) async {
      final s = await TableSetup.pump(
        tester,
        lobby: v2Lobby('detail_auto_deck_5'),
        viewer: 'Ben',
      );
      await _open(tester);
      s.http.answer(
        'GET',
        '/lobbies/${s.code}/',
        ContractSamples.map('http/lobby/not_found'),
        status: 404,
      );
      // The socket drops and comes back: the phone reads its table again.
      await s.dropLobbySocket();
      await tester.pump(const Duration(seconds: 2));
      await s.settle(tester);
      expect(_page, findsNothing);
      expect(find.byType(SettingsSheet), findsNothing);
      expect(find.text(BannerCopy.tableClosed).hitTestable(), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('this player is off it; another one leaving is nothing', (
      tester,
    ) async {
      final lobby = v2Lobby('detail_auto_deck_5');
      final s = await TableSetup.pump(tester, lobby: lobby, viewer: 'Ben');
      await _open(tester);
      Future<void> without(String name) async {
        final gone = memberId(lobby, name);
        (lobby['players'] as List<dynamic>).removeWhere(
          (p) => switch (p) {
            {'user': {'id': final Object id}} => id == gone,
            _ => false,
          },
        );
        s
          ..http.answer('GET', '/lobbies/${s.code}/', lobby)
          ..event({'type': 'lobby_update', 'data': lobby});
        await s.settle(tester);
      }

      await without('Cleo');
      expect(_page, findsOneWidget);
      expect(_slip, findsNothing);
      await without('Ben');
      expect(_page, findsNothing);
      expect(find.byType(SettingsSheet), findsNothing);
      await s.close(tester);
    });
  });
}
