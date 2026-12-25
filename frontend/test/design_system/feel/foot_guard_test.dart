import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/feel/double_press.dart';
import 'package:midnight_village/design_system/feel/foot_guard.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/feel/press.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/shell/table_changes.dart';

import '../../helpers/finger.dart';

// A press meant for the last screen's button never lands on the next one's
// (`FootGuard`), in every change of screen the game plays.

const _ms = Duration(milliseconds: 1);

/// The screen changing from 'last' to 'next', each with its button in the
/// foot ([foot]: whether 'last' has one) and one thing to tap on its board.
class _Table {
  _Table(
    this.tester, {
    required this.change,
    this.still = false,
    this.foot = true,
    this.byHand,
  });

  final WidgetTester tester;
  final PhaseChange change;
  final bool still;
  final bool foot;
  final bool? byHand;
  final presses = <String>[];

  /// Where the tap of the last screen's button is.
  var tap = ButtonTap.rest;

  /// What the next screen's first frame costs to build.
  var slow = Duration.zero;

  /// The screens that have no button, whatever [foot] says.
  final footless = <String>{};

  Widget _button(String stage, ButtonTap tap) => PrimaryButton(
    label: Words.forTest(stage),
    tap: tap,
    onPressed: () => presses.add(stage),
  );

  Widget _screen(String stage) => Column(
    children: [
      if (stage == 'next')
        Builder(
          builder: (_) {
            (tester.binding as AutomatedTestWidgetsFlutterBinding)
                .elapseBlocking(slow);
            slow = Duration.zero;
            return const SizedBox.shrink();
          },
        ),
      Expanded(
        child: ChangePart(
          name: ScreenPart.board,
          child: SizedBox.expand(
            child: TextButton(
              onPressed: () => presses.add('$stage board'),
              child: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
      if ((foot || stage == 'next') && !footless.contains(stage))
        ChangePart(
          name: ScreenPart.foot,
          child: SizedBox(
            width: 300,
            // The next one as 08's ready: a double tap is one tap.
            child: stage == 'next'
                ? DoublePressOnce(child: _button(stage, ButtonTap.rest))
                : _button(stage, tap),
          ),
        ),
    ],
  );

  Future<void> show(String stage) => tester.pumpWidget(
    MaterialApp(
      theme: skinTheme(SkinId.fallback.skin),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: GroundScope(ground: GroundKind.night, child: app!),
      ),
      home: Material(
        child: SceneSwitcher<String>(
          stage: stage,
          changeBetween: (_, _) => change,
          byHand: (_, _) => byHand,
          child: _screen(stage),
        ),
      ),
    ),
  );

  /// The next screen, up to the first frame that shows any of it.
  Future<void> goOn() async {
    await show('next');
    if (!still) await tester.pump(fingerFrame);
  }

  Finder get button => find.widgetWithText(PrimaryButton, 'next');

  Future<void> press(Offset at) => pressAtLikeAFinger(tester, at);
}

/// The phone's own clock now, as it stamps a frame and a finger.
Future<Duration> _now(WidgetTester tester) async {
  tester.binding.scheduleFrame();
  await tester.pump();
  return SchedulerBinding.instance.currentSystemFrameTimeStamp;
}

/// A quick tap that landed on [at] when the phone's clock said [landed], heard
/// by the app only now: a phone busy drawing hands its fingers over late.
Future<void> _finger(
  WidgetTester tester,
  Offset at, {
  required Duration landed,
}) async {
  final binding = tester.binding;
  final before = binding.shouldPropagateDevicePointerEvents;
  binding.shouldPropagateDevicePointerEvents = true;
  final on = at * tester.view.devicePixelRatio;
  void hands(ui.PointerChange change, int ms) =>
      binding.platformDispatcher.onPointerDataPacket!(
        ui.PointerDataPacket(
          data: [
            ui.PointerData(
              viewId: tester.view.viewId,
              device: 9,
              pointerIdentifier: 9,
              change: change,
              buttons: change == ui.PointerChange.down ? 1 : 0,
              timeStamp: landed + _ms * ms,
              physicalX: on.dx,
              physicalY: on.dy,
            ),
          ],
        ),
      );
  hands(ui.PointerChange.add, 0);
  hands(ui.PointerChange.down, 0);
  await tester.pump(_ms * 16);
  hands(ui.PointerChange.up, 16);
  hands(ui.PointerChange.remove, 16);
  await tester.pump(_ms * 16);
  binding.shouldPropagateDevicePointerEvents = before;
}

/// A change on a phone that has heard a finger before (nowhere near a
/// button), its clock [behind] the one that draws.
Future<_Table> _played(
  WidgetTester tester, {
  bool still = false,
  Duration behind = Duration.zero,
}) async {
  final table = _Table(tester, change: TableChanges.dawn, still: still);
  await table.show('last');
  await _finger(
    tester,
    const Offset(100, 100),
    landed: await _now(tester) - behind,
  );
  table.presses.clear();
  await tester.pump(const Duration(seconds: 3));
  await table.goOn();
  return table;
}

Future<_Table> _changed(
  WidgetTester tester, {
  PhaseChange change = TableChanges.dawn,
  bool still = false,
  bool foot = true,
  bool? byHand,
}) async {
  final table = _Table(
    tester,
    change: change,
    still: still,
    foot: foot,
    byHand: byHand,
  );
  await table.show('last');
  await table.goOn();
  return table;
}

void main() {
  for (final change in TableChanges.declared) {
    for (final still in [false, true]) {
      final name = '${change.name}${still ? ', reduce motion' : ''}';
      for (final at in [0, 300, 499]) {
        testWidgets('$name: a press ${at}ms after the change is let go, and '
            'leaves no trace', (tester) async {
          final table = await _changed(tester, change: change, still: still);
          await tester.pump(_ms * at);
          final moving = find.text('last').evaluate().isNotEmpty;
          final finger = await tester.startGesture(
            tester.getCenter(table.button),
          );
          expect(
            find.text('last').evaluate().isNotEmpty,
            moving,
            reason: 'it does not settle the change',
          );
          await tester.pump();
          for (final layer in tester.renderObjectList<RenderPressLayer>(
            find.byType(PressLayer),
          )) {
            expect(layer.isRepaintBoundary, isFalse, reason: 'nothing dips');
          }
          await finger.up();
          await tester.pump();
          expect(table.presses, isEmpty);
        });
      }

      testWidgets('$name: a press half a second after the change is that '
          'button\'s', (tester) async {
        final table = await _changed(tester, change: change, still: still);
        if (change == TableChanges.playAgain && !still) {
          // Its foot stands up only once the last one is down.
          await tester.pump(Motion.homeFoot + Motion.homeFootFor);
        }
        await tester.pump(Motion.footWakes);
        await table.press(tester.getCenter(table.button));
        expect(table.presses, ['next']);
        expect(find.text('last'), findsNothing, reason: 'it settles it');
      });
    }
  }

  testWidgets('a slow phone whose first picture still has the last foot: the '
      'half second starts at the one with the new foot', (tester) async {
    final table = await _changed(tester, change: TableChanges.playAgain);
    await tester.pump(_ms * 100);
    await tester.pump(_ms * 520);
    final button = tester.getCenter(table.button);
    await tester.pump(_ms * 200);
    await table.press(button);
    expect(table.presses, isEmpty);
    await tester.pump(_ms * 180);
    await table.press(button);
    expect(table.presses, isEmpty);
    await tester.pump(_ms * 100);
    await table.press(button);
    expect(table.presses, ['next']);
  });

  testWidgets('a press let go is not the first half of a double tap', (
    tester,
  ) async {
    final table = await _changed(tester);
    await tester.pump(_ms * 400);
    await table.press(tester.getCenter(table.button));
    expect(table.presses, isEmpty);
    await tester.pump(_ms * 20);
    await table.press(tester.getCenter(table.button));
    expect(table.presses, ['next'], reason: 'pressed again, and heard');
    await table.press(tester.getCenter(table.button));
    expect(table.presses, ['next'], reason: 'the double tap is one');
  });

  testWidgets('everything but the foot answers from the first frame', (
    tester,
  ) async {
    final table = await _changed(tester);
    await table.press(const Offset(100, 100));
    expect(table.presses, ['next board']);
  });

  testWidgets('a slow second frame, the first to show the next screen, takes '
      'nothing from the half second', (tester) async {
    final table = _Table(tester, change: TableChanges.nightFalls);
    await table.show('last');
    await table.show('next');
    await tester.pump(_ms * 600);
    await table.press(tester.getCenter(table.button));
    expect(table.presses, isEmpty);
    await tester.pump(_ms * 500);
    await table.press(tester.getCenter(table.button));
    expect(table.presses, ['next']);
  });

  testWidgets('a slow first frame takes nothing from the half second', (
    tester,
  ) async {
    final table = _Table(tester, change: TableChanges.dawn);
    await table.show('last');
    table.slow = _ms * 900;
    await table.goOn();
    expect(table.slow, Duration.zero, reason: 'the frame was slow');
    await tester.pump(_ms * 300);
    await table.press(tester.getCenter(table.button));
    expect(table.presses, isEmpty);
  });

  for (final still in [false, true]) {
    final how = still ? ', reduce motion' : '';
    for (final (landed, heard) in [(0, 510), (300, 700), (450, 1500)]) {
      testWidgets('a finger that landed $landed ms after the change and is '
          'heard at $heard is let go$how', (tester) async {
        final table = await _played(tester, still: still);
        await tester.pump(_ms * landed);
        final at = await _now(tester);
        await tester.pump(_ms * (heard - landed));
        final button = tester.getCenter(table.button);
        await _finger(tester, button, landed: at);
        expect(table.presses, isEmpty);
        await _finger(tester, button, landed: await _now(tester));
        expect(table.presses, ['next'], reason: 'the next one is theirs');
      });
    }

    for (final (stuck, heard) in [(50, 600), (3800, 1600)]) {
      testWidgets('one that landed $stuck ms before the change and is heard '
          '$heard after it is let go$how', (tester) async {
        final table = _Table(tester, change: TableChanges.dawn, still: still);
        await table.show('last');
        const nowhere = Offset(100, 100);
        await _finger(tester, nowhere, landed: await _now(tester));
        await tester.pump(const Duration(seconds: 3));
        final at = await _now(tester);
        await tester.pump(_ms * stuck);
        await table.goOn();
        table.presses.clear();
        await tester.pump(_ms * heard);
        await _finger(tester, tester.getCenter(table.button), landed: at);
        expect(table.presses, isEmpty);
      });
    }

    testWidgets('one that landed after the half second is heard, however '
        'late$how', (tester) async {
      final table = await _played(tester, still: still);
      await tester.pump(_ms * 520);
      final at = await _now(tester);
      await tester.pump(_ms * 700);
      await _finger(tester, tester.getCenter(table.button), landed: at);
      expect(table.presses, ['next']);
    });

    testWidgets('the half second starts when the phone has the first frame '
        'on the glass$how', (tester) async {
      final table = await _played(tester, still: still);
      await tester.pump(_ms * 300);
      tester.binding.platformDispatcher.onReportTimings!([
        ui.FrameTiming(
          vsyncStart: 0,
          buildStart: 0,
          buildFinish: 10000,
          rasterStart: 10000,
          rasterFinish: 310000,
          rasterFinishWallTime: 310000,
          frameNumber: tester.binding.platformDispatcher.frameData.frameNumber,
        ),
      ]);
      final button = tester.getCenter(table.button);
      await tester.pump(_ms * 300);
      await _finger(tester, button, landed: await _now(tester));
      expect(table.presses, isEmpty);
      await tester.pump(_ms * 200);
      await _finger(tester, button, landed: await _now(tester));
      expect(table.presses, ['next']);
    });
  }

  group('a browser that draws behind the app', () {
    /// The browser tells that frame [number] and the one after it are there,
    /// the second only now, [apart] after the first.
    void tells(WidgetTester tester, int number, {int apart = 0}) =>
        tester.binding.platformDispatcher.onReportTimings!([
          for (final (i, there) in [1000000 - apart * 1000, 1000000].indexed)
            ui.FrameTiming(
              vsyncStart: 0,
              buildStart: 0,
              buildFinish: 0,
              rasterStart: 0,
              rasterFinish: there,
              rasterFinishWallTime: there,
              frameNumber: number + i,
            ),
        ]);

    setUp(() {
      FootGuard.drawsBehind = FootGuard.tells = true;
      addTearDown(() => FootGuard.drawsBehind = FootGuard.tells = false);
    });

    for (final still in [false, true]) {
      final how = still ? ', reduce motion' : '';

      testWidgets('the half second starts at the first picture it did draw, '
          'the one before left out$how', (tester) async {
        final table = await _played(tester, still: still);
        final shows = tester.binding.platformDispatcher.frameData.frameNumber;
        final button = tester.getCenter(table.button);
        for (var waited = 0; waited < 1300; waited += 100) {
          await tester.pump(_ms * 100);
        }
        await _finger(tester, button, landed: await _now(tester));
        expect(table.presses, isEmpty, reason: 'nothing on the glass yet');
        tells(tester, shows - 2);
        await _finger(tester, button, landed: await _now(tester));
        expect(table.presses, isEmpty, reason: 'the last screen only');

        tells(tester, shows + 3, apart: 100);
        await tester.pump(_ms * 380);
        await _finger(tester, button, landed: await _now(tester));
        expect(table.presses, isEmpty);
        await tester.pump(_ms * 20);
        await _finger(tester, button, landed: await _now(tester));
        expect(table.presses, ['next']);
      });
    }

    for (final (how, told, sleeps) in [
      (
        'one that never tells of a picture has the half second only',
        false,
        500,
      ),
      ('one that stops telling is waited for four seconds', true, 4000),
    ]) {
      testWidgets(how, (tester) async {
        final table = await _played(tester);
        FootGuard.tells = told;
        final button = tester.getCenter(table.button);
        for (var waited = 0; waited < sleeps - 100; waited += 100) {
          await tester.pump(_ms * 100);
        }
        await _finger(tester, button, landed: await _now(tester));
        expect(table.presses, isEmpty);
        await tester.pump(_ms * 100);
        await _finger(tester, button, landed: await _now(tester));
        expect(table.presses, ['next']);
      });
    }

    testWidgets('a picture that waited for its turn counts from when it is '
        'there', (tester) async {
      final table = await _played(tester);
      final shows = tester.binding.platformDispatcher.frameData.frameNumber;
      final button = tester.getCenter(table.button);
      for (var waited = 0; waited < 1300; waited += 100) {
        await tester.pump(_ms * 100);
      }
      tells(tester, shows);
      await tester.pump(_ms * 480);
      await _finger(tester, button, landed: await _now(tester));
      expect(table.presses, isEmpty);
      await tester.pump(_ms * 20);
      await _finger(tester, button, landed: await _now(tester));
      expect(table.presses, ['next']);
    });

    testWidgets('a browser that keeps up takes the next press after a tap at '
        'once', (tester) async {
      final table = await _changed(tester, byHand: true);
      await table.press(tester.getCenter(table.button));
      expect(table.presses, ['next']);
    });

    for (final after in [0, 100, 180, 220]) {
      testWidgets('a tap answered soon, no picture of the change there yet: a '
          'press $after ms after the new foot is built is let go', (
        tester,
      ) async {
        final table = await _changed(
          tester,
          change: TableChanges.playAgain,
          byHand: true,
        );
        await tester.pump(Motion.homeFoot + Motion.homeFootFor);
        await tester.pump(_ms * after);
        await _finger(
          tester,
          tester.getCenter(table.button),
          landed: await _now(tester),
        );
        expect(table.presses, isEmpty);
      });
    }

    testWidgets('a tap answered soon, a picture of the change there: the new '
        'foot answers as it stands', (tester) async {
      final table = await _changed(
        tester,
        change: TableChanges.playAgain,
        byHand: true,
      );
      tells(tester, tester.binding.platformDispatcher.frameData.frameNumber);
      await tester.pump(Motion.homeFoot + Motion.homeFootFor);
      await tester.pump(_ms * 20);
      await _finger(
        tester,
        tester.getCenter(table.button),
        landed: await _now(tester),
      );
      expect(table.presses, ['next']);
    });

    testWidgets('a tap answered soon but seen late: the half second starts '
        'at the picture', (tester) async {
      final table = await _changed(tester, byHand: true);
      final shows = tester.binding.platformDispatcher.frameData.frameNumber;
      final button = tester.getCenter(table.button);
      for (var waited = 0; waited < 1300; waited += 100) {
        await tester.pump(_ms * 100);
      }
      await table.press(button);
      expect(table.presses, isEmpty, reason: 'nothing on the glass yet');
      tells(tester, shows);
      await tester.pump(_ms * 200);
      await table.press(button);
      expect(table.presses, isEmpty);
      await tester.pump(_ms * 300);
      await table.press(button);
      expect(table.presses, ['next']);
    });

    testWidgets('a screen reader is not held while it has not told', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final table = await _changed(tester, still: true);
      await tester.pump();
      tester.semantics.tap(find.semantics.byLabel('next'));
      expect(table.presses, ['next']);
      semantics.dispose();
    });

    testWidgets('nor is the keyboard', (tester) async {
      final table = await _changed(tester, still: true);
      await tester.pump();
      // Past the board's own button.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(table.presses, ['next']);
    });
  });

  testWidgets('fingers stamped by a clock that runs behind are not late', (
    tester,
  ) async {
    const behind = Duration(seconds: 2);
    final table = await _played(tester, behind: behind);
    await tester.pump(_ms * 520);
    await _finger(
      tester,
      tester.getCenter(table.button),
      landed: await _now(tester) - behind,
    );
    expect(table.presses, ['next']);
  });

  testWidgets('fingers whose clock stood still while the phone slept are not '
      'late', (tester) async {
    const slept = Duration(seconds: 5);
    final table = _Table(tester, change: TableChanges.dawn);
    await table.show('last');
    const nowhere = Offset(100, 100);
    await _finger(tester, nowhere, landed: await _now(tester));
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump(slept);
    await _finger(tester, nowhere, landed: await _now(tester) - slept);
    await table.goOn();
    table.presses.clear();
    await tester.pump(_ms * 520);
    await _finger(
      tester,
      tester.getCenter(table.button),
      landed: await _now(tester) - slept,
    );
    expect(table.presses, ['next']);
  });

  testWidgets('a clock gone wrong never holds the button for good', (
    tester,
  ) async {
    final table = await _played(tester);
    await tester.pump(const Duration(seconds: 10));
    await _finger(
      tester,
      tester.getCenter(table.button),
      landed: Duration.zero,
    );
    expect(table.presses, ['next']);
  });

  testWidgets('after a screen with no button the next one\'s answers at '
      'once', (tester) async {
    final table = await _changed(tester, foot: false);
    await table.press(tester.getCenter(table.button));
    expect(table.presses, ['next']);
  });

  testWidgets('a screen with no button in between does not cut the half '
      'second short', (tester) async {
    final table = _Table(tester, change: TableChanges.dawn, still: true)
      ..footless.add('between');
    await table.show('last');
    await table.show('between');
    await tester.pump(_ms * 200);
    await tester.pump(_ms * 200);
    expect(find.text('last'), findsNothing, reason: 'its button is gone');
    await table.goOn();
    await table.press(tester.getCenter(table.button));
    expect(table.presses, isEmpty);
    await tester.pump(_ms * 100);
    await table.press(tester.getCenter(table.button));
    expect(table.presses, ['next']);
  });

  testWidgets('the end of a night or a vote is never the player\'s, also on a '
      'phone that missed the vote', (tester) async {
    for (final (from, to) in [
      (AppScreen.yourCard, AppScreen.talk),
      (AppScreen.nightBoard, AppScreen.talk),
      (AppScreen.vote, AppScreen.end),
      (AppScreen.talk, AppScreen.end),
    ]) {
      expect(TableChanges.byHand(from, to), isFalse, reason: '$from $to');
    }
  });

  testWidgets('a change the player made on this phone: a second press that '
      'landed before the next screen was there is let go', (tester) async {
    final table = _Table(tester, change: TableChanges.dawn, byHand: true);
    await table.show('last');
    await _finger(tester, const Offset(100, 100), landed: await _now(tester));
    await tester.pump(_ms * 600);
    final at = await _now(tester);
    await tester.pump(_ms * 200);
    await table.goOn();
    table.presses.clear();
    await tester.pump(_ms * 500);
    final button = tester.getCenter(table.button);
    await _finger(tester, button, landed: at);
    expect(table.presses, isEmpty);
    await _finger(tester, button, landed: await _now(tester));
    expect(table.presses, ['next']);
  });

  testWidgets('a change the player made on this phone: it answers at '
      'once', (tester) async {
    final table = await _changed(tester, byHand: true);
    await table.press(tester.getCenter(table.button));
    expect(table.presses, ['next']);
  });

  group('the player\'s own press brought the change', () {
    Future<_Table> own(WidgetTester tester, {required int answered}) async {
      final table = _Table(tester, change: TableChanges.dawn);
      await table.show('last');
      await table.press(tester.getCenter(find.text('last')));
      await tester.pump(_ms * answered);
      await table.goOn();
      expect(table.presses, ['last']);
      table.presses.clear();
      return table;
    }

    testWidgets('and came soon: the next button answers once the double tap is '
        'over', (tester) async {
      final table = await own(tester, answered: 200);
      await tester.pump(_ms * 100);
      await table.press(tester.getCenter(table.button));
      expect(table.presses, ['next']);
    });

    testWidgets('the second half of a double tap is let go', (tester) async {
      final table = await own(tester, answered: 100);
      await table.press(tester.getCenter(table.button));
      expect(table.presses, isEmpty);
      await tester.pump(kDoubleTapTimeout);
      await table.press(tester.getCenter(table.button));
      expect(table.presses, ['next']);
    });

    testWidgets('a change no press ever brings lets it go all the same', (
      tester,
    ) async {
      final table = _Table(tester, change: TableChanges.dawn, byHand: false);
      await table.show('last');
      await table.press(tester.getCenter(find.text('last')));
      await tester.pump(_ms * 400);
      await table.goOn();
      table.presses.clear();
      await table.press(tester.getCenter(table.button));
      expect(table.presses, isEmpty);
    });

    testWidgets('"Try again" is their press, for one change', (tester) async {
      final table = _Table(tester, change: TableChanges.dawn)
        ..tap = ButtonTap.lost;
      await table.show('last');
      await table.press(tester.getCenter(find.byType(PrimaryButton)));
      expect(table.presses, ['last']);
      table.tap = ButtonTap.sendingAgain;
      await table.show('last');
      await tester.pump(_ms * 150);
      await table.goOn();
      await tester.pump(_ms * 150);
      await table.press(tester.getCenter(table.button));
      expect(table.presses, ['last', 'next']);
      await tester.pump(const Duration(seconds: 3));
      table.tap = ButtonTap.rest;
      await table.show('last');
      await table.press(
        tester.getCenter(find.widgetWithText(PrimaryButton, 'last')),
      );
      expect(table.presses, ['last', 'next'], reason: 'this one is not');
    });

    testWidgets('a press on the button held down for a tap on its way adds '
        'nothing to that tap and takes nothing from it', (tester) async {
      final table = _Table(tester, change: TableChanges.dawn);
      await table.show('last');
      await table.press(tester.getCenter(find.byType(PrimaryButton)));
      table.tap = ButtonTap.sending;
      await table.show('last');
      await table.press(tester.getCenter(find.byType(PrimaryButton)));
      expect(table.presses, ['last']);
      await tester.pump(_ms * 150);
      await table.goOn();
      await tester.pump(_ms * 150);
      await table.press(tester.getCenter(table.button));
      expect(table.presses, ['last', 'next']);
    });

    testWidgets('a press on a held button alone brought no change', (
      tester,
    ) async {
      final table = _Table(tester, change: TableChanges.dawn)
        ..tap = ButtonTap.sending;
      await table.show('last');
      await table.press(tester.getCenter(find.byType(PrimaryButton)));
      await tester.pump(_ms * 400);
      await table.goOn();
      await table.press(tester.getCenter(table.button));
      expect(table.presses, isEmpty);
    });

    for (final answered in [300, 600, 2100]) {
      testWidgets('a press $answered ms before the change may be made again '
          'as it comes', (tester) async {
        final table = await own(tester, answered: answered);
        await table.press(tester.getCenter(table.button));
        expect(table.presses, isEmpty);
      });
    }
  });

  testWidgets('a screen reader\'s press is never let go', (tester) async {
    final semantics = tester.ensureSemantics();
    final table = await _changed(tester, still: true);
    await tester.pump();
    tester.semantics.tap(find.semantics.byLabel('next'));
    expect(table.presses, ['next']);
    semantics.dispose();
  });
}
