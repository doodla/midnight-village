import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/night_card.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/deck_pile.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/role_sheet_body.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';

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
Finder get _look => find.widgetWithText(PrimaryButton, TalkCopy.myNight);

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

/// The night ends for this phone: the talk, with all the night told it.
void _dawn(ShellSetup s, String role) {
  final talk = recordedMe('me_discussion_choose_$role');
  s.answerMe(talk);
  s.ws.addServerEvent(GameEvents.ownView(talk));
  s.ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
}

/// [ms] go by, on the phone's clock too.
Future<void> _runs(WidgetTester tester, ShellSetup s, int ms) async {
  for (var t = 0; t < ms; t += 10) {
    s.waited += _ms * 10;
    await tester.pump(_ms * 10);
  }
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
      tester.semantics.tap(find.semantics.byLabel(TalkCopy.myNight));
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
          final after = tester.getRect(_face);
          expect(
            (after.topLeft, after.width),
            (before.topLeft, before.width),
            reason: 'it does not move',
          );
          // Only its foot draws in, and only as far as the button needs.
          final ready = tester.getRect(find.byType(PrimaryButton).last);
          expect(after.bottom, lessThanOrEqualTo(before.bottom));
          if (still) expect(after.bottom, lessThanOrEqualTo(ready.top));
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

  for (final still in [false, true]) {
    for (final landed in [100, 1200, 2300]) {
      Future<(ShellSetup, TestGesture)> early(WidgetTester tester) async {
        final s = await _at(tester, 'me_choose_prompt_minion', still: still);
        await pressLikeAFinger(tester, _look);
        await tester.pump();
        await tester.pump();
        _dawn(s, 'minion');
        for (
          var i = 0;
          i < 100 && find.byType(TalkScreen).evaluate().isEmpty;
          i++
        ) {
          await tester.pump(_ms * 5);
        }
        await _runs(tester, s, landed);
        return (s, await tester.startGesture(tester.getCenter(_face.last)));
      }

      final how = '$landed ms into the morning (reduce motion: $still)';

      testWidgets('a finger that lands on the card $how keeps it past its '
          'reading time; the lift puts it in', (tester) async {
        final (s, finger) = await early(tester);
        for (var i = 0; i < 300; i++) {
          await tester.pump(_ms * 50);
          expect(_face, findsWidgets, reason: '${i * 50} ms under the finger');
        }
        await finger.up();
        expect(await _stays(tester, _face), lessThan(_ms * 500));
        await s.close(tester);
      });

      // With reduced motion the talk stands at once: later is not early.
      if (still && landed > NightCardOver.firstMoment.inMilliseconds) continue;
      testWidgets('a tap on the card $how leaves it to be read', (
        tester,
      ) async {
        final (s, finger) = await early(tester);
        await tester.pump(_ms * 80);
        await finger.up();
        await _runs(tester, s, 400);
        expect(_face, findsOneWidget);
        await s.close(tester);
      });
    }
  }

  for (final still in [false, true]) {
    testWidgets('a finger that lands on the card on the talk keeps it, its '
        'foot drawn in (reduce motion: $still)', (tester) async {
      final s = await _at(tester, 'me_choose_prompt_minion', still: still);
      await pressLikeAFinger(tester, _look);
      await tester.pump();
      await tester.pump();
      final before = tester.getRect(_face);
      final talk = recordedMe('me_discussion_choose_minion');
      s.answerMe(talk);
      s.ws.addServerEvent(GameEvents.ownView(talk));
      s.ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
      for (
        var i = 0;
        i < 500 && tester.getRect(_face.last).bottom == before.bottom;
        i++
      ) {
        await tester.pump(_ms * 10);
      }
      await tester.pump(NightCardOver.firstMoment);
      final finger = await tester.startGesture(before.center);
      for (var i = 0; i < 300; i++) {
        await tester.pump(_ms * 50);
        expect(_face, findsOneWidget);
      }
      final after = tester.getRect(_face);
      expect(
        (after.topLeft, after.width),
        (before.topLeft, before.width),
        reason: 'it does not move',
      );
      final ready = tester.getRect(find.byType(PrimaryButton).last);
      expect(after.bottom, lessThan(before.bottom));
      expect(after.bottom, lessThanOrEqualTo(ready.top));
      await finger.up();
      await s.close(tester);
    });
  }

  for (final still in [false, true]) {
    for (final MapEntry(key: role, value: partner) in _partners.entries) {
      for (final tapped in [false, true]) {
        testWidgets('$role: a finger on the own card as the night ends '
            '(${tapped ? 'resting on it, tapped open' : 'holding it'}) keeps '
            'it on the talk (reduce motion: $still)', (tester) async {
          final s = await _at(tester, 'me_choose_prompt_$role', still: still);
          if (tapped) {
            await pressLikeAFinger(tester, _own);
            await _runs(tester, s, 400);
          }
          final finger = await tester.startGesture(tester.getCenter(_own));
          await _runs(tester, s, 600);
          final before = tester.getRect(_face);
          _dawn(s, role);
          await tester.pump();
          for (var i = 0; i < 40; i++) {
            await _runs(tester, s, 200);
            expect(_face, findsOneWidget, reason: '$i');
            expect(tester.getRect(_face).topLeft, before.topLeft);
          }
          expect(find.byType(TalkScreen), findsOneWidget);
          expect(
            find.descendant(of: _face, matching: find.text(partner)),
            findsOneWidget,
          );
          await finger.up();
          await _runs(tester, s, 500);
          expect(_face, findsNothing, reason: 'let go of, it covers');
          await s.close(tester);
        });
      }

      testWidgets('$role: a tap the night ends under is a look all the same '
          '(reduce motion: $still)', (tester) async {
        final s = await _at(tester, 'me_choose_prompt_$role', still: still);
        final finger = await tester.startGesture(tester.getCenter(_own));
        await _runs(tester, s, 150);
        expect(_face, findsOneWidget);
        _dawn(s, role);
        await _runs(tester, s, 50);
        expect(find.byType(TalkScreen), findsOneWidget);
        await finger.up(timeStamp: _ms * 200);
        await _runs(tester, s, 3000);
        expect(_face, findsOneWidget);
        await _runs(tester, s, 20000);
        expect(_face, findsNothing, reason: 'read, it covers');
        await s.close(tester);
      });
    }
  }

  for (final still in [false, true]) {
    for (final tap in [false, true]) {
      testWidgets('let go of while the talk loads, a ${tap ? 'tap' : 'hold'} '
          '${tap ? 'is read' : 'stays covered'} (reduce motion: $still)', (
        tester,
      ) async {
        final s = await _at(
          tester,
          'me_choose_prompt_werewolf_pack',
          still: still,
        );
        final finger = await tester.startGesture(tester.getCenter(_own));
        await _runs(tester, s, tap ? 150 : 1000);
        expect(_face, findsOneWidget);
        final loads = s.http.hold(
          method: 'GET',
          path: '/onuw/games/${s.gameId}/me/',
        );
        s
          ..answerPost('/ready/', 'game/ready_talk')
          ..answerMe(recordedMe('me_discussion_choose_werewolf_pack'))
          ..resume();
        while (find.byType(TalkWait).evaluate().isEmpty) {
          await _runs(tester, s, 10);
        }
        await finger.up(timeStamp: _ms * (tap ? 250 : 1200));
        await _runs(tester, s, 200);
        loads.releaseAll();
        var seen = 0;
        for (var i = 0; i < 200; i++) {
          await _runs(tester, s, 100);
          if (_face.evaluate().isNotEmpty) seen++;
        }
        expect(find.byType(TalkScreen), findsOneWidget);
        expect(seen, tap ? greaterThan(30) : 0);
        expect(_face, findsNothing);
        await s.close(tester);
      });
    }
  }

  for (final still in [false, true]) {
    for (final lost in [false, true]) {
      testWidgets('locked under a finger as the night ends, it is not open '
          'after (lift lost: $lost, reduce motion: $still)', (tester) async {
        final s = await _at(
          tester,
          'me_choose_prompt_werewolf_pack',
          still: still,
        );
        final finger = await tester.startGesture(tester.getCenter(_own));
        await _runs(tester, s, 1000);
        expect(_face, findsOneWidget);
        for (final state in const [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        if (!lost) await finger.cancel(timeStamp: _ms * 1100);
        _dawn(s, 'werewolf_pack');
        await _runs(tester, s, 3000);
        for (final state in const [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        for (var i = 0; i < 50; i++) {
          await _runs(tester, s, 100);
          expect(_face, findsNothing, reason: '$i');
        }
        expect(find.byType(TalkScreen), findsOneWidget);
        if (lost) await finger.up();
        await s.close(tester);
      });
    }

    for (final byDay in [false, true]) {
      testWidgets('a result that came up under a holding finger is read over '
          'the talk, lifted ${byDay ? 'after' : 'before'} it (reduce motion: '
          '$still)', (tester) async {
        final s = await _at(tester, 'me_choose_prompt_seer', still: still);
        s.answerPost('/action/', 'game/choose_submitted_seer');
        final answer = s.http.hold(
          method: 'POST',
          path: '/onuw/games/${s.gameId}/action/',
        );
        await pressLikeAFinger(tester, find.text('Cleo').last);
        await tester.pump();
        await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
        await tester.pump();
        final finger = await tester.startGesture(tester.getCenter(_own));
        await _runs(tester, s, 500);
        answer.releaseAll();
        await _runs(tester, s, 500);
        expect(_face, findsOneWidget);
        if (!byDay) await finger.up(timeStamp: _ms * 1000);
        await _runs(tester, s, 300);
        _dawn(s, 'seer');
        await _runs(tester, s, 700);
        if (byDay) await finger.up(timeStamp: _ms * 2000);
        await _runs(tester, s, 700);
        expect(find.byType(TalkScreen), findsOneWidget);
        expect(_face, findsOneWidget);
        await _runs(tester, s, 15000);
        expect(_face, findsNothing, reason: 'read, it covers');
        await s.close(tester);
      });
    }
  }

  testWidgets('a second finger beside the card neither keeps nor shuts it', (
    tester,
  ) async {
    final s = await _at(tester, 'me_choose_prompt_werewolf_pack');
    final beside = await tester.startGesture(const Offset(20, 300));
    await _runs(tester, s, 100);
    final other = await tester.startGesture(const Offset(30, 320));
    final holds = await tester.startGesture(tester.getCenter(_own));
    await _runs(tester, s, 1000);
    _dawn(s, 'werewolf_pack');
    await _runs(tester, s, 9000);
    await other.up();
    await _runs(tester, s, 1000);
    expect(_face, findsOneWidget);
    await holds.up();
    await _runs(tester, s, 1000);
    expect(_face, findsNothing);
    await beside.up();
    await s.close(tester);
  });

  testWidgets('opened by a key, the night ends with the card drawn once', (
    tester,
  ) async {
    final s = await _at(tester, 'me_choose_prompt_werewolf_pack');
    Focus.of(tester.element(_own)).requestFocus();
    await _runs(tester, s, 50);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _runs(tester, s, 500);
    expect(_face, findsOneWidget);
    _dawn(s, 'werewolf_pack');
    await _runs(tester, s, 50);
    for (var i = 0; i < 20; i++) {
      await _runs(tester, s, 100);
      expect(_face, findsOneWidget, reason: '$i');
    }
    await _runs(tester, s, 20000);
    expect(_face, findsNothing);
    await s.close(tester);
  });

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
