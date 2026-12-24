import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/night_rail.dart';
import 'package:midnight_village/design_system/skin/dress.dart';

import '../../helpers/finger.dart';
import '../../helpers/sheet/became_samples.dart';
import '../../helpers/sheet/sheet_data.dart';
import 'board_harness.dart';

// A team meets by itself (first-time play spec, 06): its cards open large for
// a moment, then the others' signs turn over to their role on the board and
// stay, without a hold, and that phone is never told "Nothing to do". It shows what the server told that phone, no more:
// everyone else's board, the own card, and a lone Werewolf's stay as they are.

/// Who is shown as what on the board, by name.
Map<String, RoleId> _shown(WidgetTester tester) => {
  for (final card in tester.widgetList<FaceDownCard>(find.byType(FaceDownCard)))
    card.ownerName ?? '': ?card.shows,
};

Finder get _faces => find.byType(RailFace);

Map<String, dynamic> _alone(String sample) =>
    teamTold(recordedMe(sample), (_) => []);

void main() {
  final cases = <String, (Map<String, dynamic>, Map<String, RoleId>, String)>{
    'a Werewolf with a partner': (
      recordedMe('me_choose_prompt_werewolf_pack'),
      {'Ida': RoleId.werewolf},
      NightCopy.werewolves,
    ),
    'a Werewolf with two (a Doppelganger copied one)': (
      teamTold(recordedMe('me_choose_prompt_werewolf_pack'), withDoppelganger),
      {doppelganger.name: RoleId.werewolf, 'Ida': RoleId.werewolf},
      NightCopy.werewolves,
    ),
    'a Mason': (
      recordedMe('me_choose_prompt_mason'),
      {'Fin': RoleId.mason},
      NightCopy.masons,
    ),
    'a lone Mason': (_alone('me_choose_prompt_mason'), {}, NightCopy.onlyMason),
    'the Minion': (
      recordedMe('me_choose_prompt_minion'),
      {'Cleo': RoleId.werewolf, 'Ida': RoleId.werewolf},
      NightCopy.werewolves,
    ),
    'the Minion with no Werewolves': (
      _alone('me_choose_prompt_minion'),
      {},
      NightCopy.noWerewolves,
    ),
  };
  for (final dress in Dress.values) {
    for (final MapEntry(:key, value: (me, met, title)) in cases.entries) {
      testWidgets('$key, ${dress.name}: seen without a hold', (tester) async {
        final semantics = tester.ensureSemantics();
        await BoardHarness(me, dress: dress).pump(tester);
        expect(_shown(tester), met);
        expect(_faces, findsNWidgets(met.length));
        expect(find.text(title), findsOneWidget);
        expect(find.text(CommonCopy.nightTitle), findsNothing);
        expect(
          find.semantics.byLabel(NightCopy.nothingToDo),
          findsNothing,
          reason: 'not said',
        );
        expect(
          find.text(NightCopy.nothingToDo).hitTestable(),
          findsNothing,
          reason: 'not shown',
        );
        for (final MapEntry(key: name, value: role) in met.entries) {
          final too = key.contains('Minion') ? '' : ' too';
          expect(
            find.semantics.byLabel('$name is a ${role.displayName}$too'),
            findsOne,
          );
        }
        // The own card keeps its sign (owner, 28 November 2026).
        expect(
          find.descendant(
            of: find.byKey(OwnNightCard.boardKey),
            matching: _faces,
          ),
          findsNothing,
        );
        semantics.dispose();
      });
    }
  }

  testWidgets('nobody else is shown anyone: every other recorded prompt, a '
      'lone Werewolf before and after her look', (tester) async {
    for (final sample in [
      'me_choose_prompt_seer',
      'me_choose_prompt_villager',
      'me_choose_prompt_insomniac',
      'me_choose_prompt_werewolf_lone',
      'me_choose_prompt_window1_sleeper',
      'me_choose_prompt_doppelganger_look',
      'me_choose_doppelganger_followup',
    ]) {
      final board = BoardHarness(recordedMe(sample));
      expect(board.meets, isNull, reason: sample);
      await board.pump(tester);
      expect(_faces, findsNothing, reason: sample);
      expect(find.text(NightCopy.onlyMason), findsNothing, reason: sample);
    }
  });

  group('the Doppelganger', () {
    for (final role in RoleId.values) {
      if (!copiedNights.containsKey(role)) continue;
      test('who copied the ${role.displayName}, in window 2', () {
        final meets = BoardHarness(nightOver(role)).meets;
        switch (role) {
          case RoleId.werewolf || RoleId.mason:
            expect(meets!.role, role);
            expect(meets.withYou, isTrue);
            expect(meets.names, contains(copiedName(role)));
          case RoleId.minion:
            expect(meets!.role, RoleId.werewolf);
            expect(meets.withYou, isFalse);
          case _:
            expect(meets, isNull);
        }
      });
    }

    testWidgets('who copied the Minion reads her new card first; the signs '
        'turn as she puts it away, and stay in window 2', (tester) async {
      final board = BoardHarness(
        recordedMe('me_choose_prompt_doppelganger_look'),
        dress: Dress.paper,
      );
      await board.pump(tester);
      board.show(lookAnswered(RoleId.minion));
      await tester.pumpWidget(board.build());
      await tester.pump(Motion.reveal);
      expect(find.byType(HeldFace), findsOneWidget);
      expect(_shown(tester), isEmpty);
      await pressAtLikeAFinger(tester, const Offset(8, 300));
      await tester.pump();
      expect(_shown(tester).keys, unorderedEquals(board.meets!.names));
      expect(_faces, findsNothing, reason: 'still turning');
      await tester.pump(Motion.reveal);
      expect(_faces, findsNWidgets(board.meets!.names.length));

      board.show(nightOver(RoleId.minion));
      await tester.pumpWidget(board.build());
      await tester.pump();
      expect(_faces, findsNWidgets(board.meets!.names.length));
    });
  });

  testWidgets('the window opening opens the team\'s cards for a moment, then '
      'turns the sign over (with reduce motion, at once); a touch goes on to '
      'the sign', (tester) async {
    for (final (still, touched) in [
      (false, false),
      (true, false),
      (false, true),
    ]) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: still);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final board = BoardHarness.of(Viewer.windowOneSleeper);
      final keeps = <BoardKeep>[];
      board.onKeep = keeps.add;
      await board.pump(tester);
      expect(find.text(NightCopy.nothingToDo), findsOneWidget);
      board.show(recordedMe('me_choose_prompt_werewolf_pack'));
      await tester.pumpWidget(board.build());
      await tester.pump();
      await tester.pump(Motion.reveal);
      expect(find.byType(HeldFace), findsOneWidget);
      expect(_shown(tester), isEmpty);
      if (touched) {
        await pressAtLikeAFinger(tester, const Offset(8, 300));
      } else {
        await tester.pump(NightBoard.meeting);
      }
      await tester.pump();
      expect(_shown(tester), {'Ida': RoleId.werewolf});
      expect(_faces, still ? findsOneWidget : findsNothing);
      await tester.pump(Motion.reveal);
      await tester.pump();
      expect(find.byType(HeldFace), findsNothing);
      expect(_faces, findsOneWidget);
      expect(keeps, isEmpty, reason: 'the board never stays for it');
    }
  });

  testWidgets('two players of the partner\'s name: neither sign turns (the '
      'server tells a name), the title still says it', (tester) async {
    await BoardHarness(
      tableOf(
        recordedMe('me_choose_prompt_werewolf_pack'),
        rename: {'Ben': 'Ida'},
      ),
    ).pump(tester);
    expect(_faces, findsNothing);
    expect(find.text(NightCopy.werewolves), findsOneWidget);
  });
}
