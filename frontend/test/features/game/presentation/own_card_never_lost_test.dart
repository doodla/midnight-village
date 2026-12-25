import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/deck_pile.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/role_sheet_body.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/shell_setup.dart';

/// Who looks at their own card gets to read it: with a screen reader, with a
/// slow finger, and when the night ends under it (24 December 2026: "Nothing
/// to do" stood there though the partner had been up for 0.02 s, was never
/// read out, or went with the night).

const _ms = Duration(milliseconds: 1);

/// Each role with a partner, and the partner.
const _partners = {'werewolf_pack': 'Ida', 'mason': 'Fin', 'minion': 'Cleo'};

Finder get _face => find.byType(HeldFace);
Finder get _own => find.byType(OwnNightCard);
Finder get _look => find.widgetWithText(PrimaryButton, NightCopy.whoIsWithYou);

Future<ShellSetup> _at(
  WidgetTester tester,
  String me, {
  bool still = false,
}) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe(me),
    learned: Cue.values.toSet(),
    disableAnimations: still,
  );
  await s.settle(tester);
  s.answerPost('/night-results/seen/', 'game/night_results_seen');
  return s;
}

/// Presses at [at] for [press].
Future<void> _press(WidgetTester tester, Offset at, Duration press) async {
  final finger = await tester.startGesture(at);
  for (var t = Duration.zero; t < press; t += _ms * 8) {
    await tester.pump(_ms * 8);
  }
  await finger.up(timeStamp: press);
  await tester.pump();
  await tester.pump();
}

/// How long [what] stays, up to 20 s.
Future<Duration> _stays(WidgetTester tester, Finder what) async {
  var up = Duration.zero;
  while (what.evaluate().isNotEmpty && up < _ms * 20000) {
    await tester.pump(_ms * 20);
    up += _ms * 20;
  }
  return up;
}

void main() {
  for (final MapEntry(key: role, value: partner) in _partners.entries) {
    testWidgets('$role: a screen reader on the button hears $partner', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final s = await _at(tester, 'me_choose_prompt_$role');
      tester.semantics.tap(find.semantics.byLabel(NightCopy.whoIsWithYou));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(_face, findsOneWidget);
      expect(
        find.descendant(
          of: _face,
          matching: find.bySemanticsLabel(RegExp(partner)),
        ),
        findsOneWidget,
      );
      semantics.dispose();
      await s.close(tester);
    });

    for (final press in [96, 128, 160, 208, 288]) {
      testWidgets('$role: a tap of $press ms on the own card is a look long '
          'enough to read', (tester) async {
        final s = await _at(tester, 'me_choose_prompt_$role');
        await _press(tester, tester.getCenter(_own), _ms * press);
        expect(_face, findsOneWidget);
        expect(await _stays(tester, _face), greaterThan(_ms * 4000));
        await s.close(tester);
      });
    }

    for (final still in [false, true]) {
      for (final button in [false, true]) {
        testWidgets('$role: the night ends under the look (by the '
            '${button ? 'button' : 'card'}, reduce motion: $still): it is '
            'read on the talk', (tester) async {
          final s = await _at(tester, 'me_choose_prompt_$role', still: still);
          await pressLikeAFinger(tester, button ? _look : _own);
          await tester.pump();
          await tester.pump();
          final before = tester.getRect(_face);
          await tester.pump(_ms * 400);
          final talk = recordedMe('me_discussion_choose_$role');
          s.answerMe(talk);
          s.ws.addServerEvent(GameEvents.ownView(talk));
          s.ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
          for (
            var i = 0;
            i < 100 && find.byType(TalkScreen).evaluate().isEmpty;
            i++
          ) {
            expect(_face, findsOneWidget);
            await tester.pump(_ms * 5);
          }
          await tester.pump(_ms * 20);
          expect(tester.getRect(_face), before, reason: 'it does not move');
          expect(
            find.descendant(of: _face, matching: find.text(partner)),
            findsOneWidget,
          );
          expect(await _stays(tester, _face), greaterThan(_ms * 3500));
          expect(_face, findsNothing, reason: 'by itself, into My night');
          await s.close(tester);
        });
      }
    }
  }

  testWidgets('a hold is a hold: let go of after a while, it covers', (
    tester,
  ) async {
    final s = await _at(tester, 'me_choose_prompt_mason');
    await _press(tester, tester.getCenter(_own), _ms * 400);
    expect(_face, findsNothing);
    await s.close(tester);
  });

  testWidgets('before choosing, a slow tap leaves nothing open', (
    tester,
  ) async {
    final s = await _at(tester, 'me_choose_prompt_seer');
    await _press(tester, tester.getCenter(_own), _ms * 208);
    expect(_face, findsNothing);
    await s.close(tester);
  });

  for (final late in [50, 150, 300]) {
    testWidgets('My night covers itself; a tap $late ms later opens nothing', (
      tester,
    ) async {
      final s = await _at(tester, 'me_discussion_choose_seer');
      final note = find.byType(SealedNote);
      final card = tester.getCenter(find.byType(DeckPile).first);
      for (final at in [card, tester.getCenter(note)]) {
        await pressLikeAFinger(tester, note);
        await tester.pump();
        bool open() => tester.widget<SealedNote>(note).open;
        expect(open(), isTrue);
        for (var i = 0; i < 2000 && open(); i++) {
          await tester.pump(_ms * 10);
        }
        expect(open(), isFalse);
        await tester.pump(_ms * late);
        await pressAtLikeAFinger(tester, at);
        await tester.pump();
        await tester.pump();
        expect(open(), isFalse);
        expect(find.byType(RoleSheetBody), findsNothing);
        await tester.pump(_ms * 400);
      }
      // A moment later the board answers again.
      await pressLikeAFinger(tester, note);
      await tester.pump();
      expect(tester.widget<SealedNote>(note).open, isTrue);
      await s.close(tester);
    });
  }
}
