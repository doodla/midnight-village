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

  /// Where a press that is no repeat of the one before lands: each time on
  /// another spot of the button.
  Offset get aim =>
      tester.getCenter(button) + Offset((_aimed = !_aimed) ? 60 : -60, 0);
  var _aimed = false;
}

/// The phone's own clock now, as it stamps a frame and a finger.
Future<Duration> _now(WidgetTester tester) async {
  tester.binding.scheduleFrame();
  await tester.pump();
  return SchedulerBinding.instance.currentSystemFrameTimeStamp;
}

/// A quick tap that landed on [at] when the phone's clock said [landed], heard
/// by the app only now: a phone busy drawing hands its fingers over late. It
/// was [lifted] as long after, and that is [heard] as long after this.
Future<void> _finger(
  WidgetTester tester,
  Offset at, {
  required Duration landed,
  int lifted = 16,
  int heard = 16,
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
  await tester.pump(_ms * heard);
  hands(ui.PointerChange.up, lifted);
  hands(ui.PointerChange.remove, lifted);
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

  /// Taps on [at] one after the other until [until], each soon after the last.
  Future<void> tapOn(
    WidgetTester tester,
    Offset at, {
    required Duration until,
  }) async {
    final clock = tester.binding.clock.stopwatch()..start();
    while (clock.elapsed < until) {
      await pressAtLikeAFinger(tester, at);
      await tester.pump(_ms * 120);
    }
  }

  group('a finger that taps on and on', () {
    for (final change in TableChanges.declared) {
      for (final still in [false, true]) {
        testWidgets('${change.name}${still ? ', reduce motion' : ''}: presses '
            'nothing for 1.5 s, then it does', (tester) async {
          final table = await _changed(tester, change: change, still: still);
          final button = tester.getCenter(table.button);
          final end = Motion.tapsRunOn - _ms * 220;
          await tapOn(tester, button, until: end);
          expect(table.presses, isEmpty);
          await tapOn(tester, button, until: _ms * 440);
          expect(table.presses, isNotEmpty);
        });
      }
    }

    testWidgets('after the player\'s own tap too', (tester) async {
      final table = _Table(tester, change: TableChanges.dawn, byHand: true);
      await table.show('last');
      await table.press(
        tester.getCenter(find.widgetWithText(PrimaryButton, 'last')),
      );
      await table.goOn();
      expect(table.presses, ['last']);
      final button = tester.getCenter(table.button);
      await tapOn(tester, button, until: _ms * 1200);
      expect(table.presses, ['last']);
    });

    for (final apart in const [30.0, 60.0, 90.0]) {
      testWidgets('so do two that drum in turn, $apart apart', (tester) async {
        final table = await _changed(tester);
        final button = tester.getCenter(table.button);
        // Each finger about four times a second.
        final clock = tester.binding.clock.stopwatch()..start();
        for (var i = 0; clock.elapsed < Motion.tapsRunOn - _ms * 220; i++) {
          final side = i.isEven ? -apart / 2 : apart / 2;
          await table.press(button + Offset(side, 0));
          await tester.pump(_ms * 100);
          expect(table.presses, isEmpty, reason: 'tap ${i + 1}');
        }
      });
    }

    testWidgets('so do two that sway as they drum', (tester) async {
      final table = await _changed(tester);
      final button = tester.getCenter(table.button);
      final clock = tester.binding.clock.stopwatch()..start();
      const sway = [-20.0, 20.0, -30.0, 20.0];
      for (var i = 0; clock.elapsed < Motion.tapsRunOn - _ms * 220; i++) {
        await table.press(button + Offset(sway[i % sway.length], 0));
        await tester.pump(_ms * 100);
        expect(table.presses, isEmpty, reason: 'tap ${i + 1}');
      }
    });

    testWidgets('is heard a thumb further on', (tester) async {
      final table = await _changed(tester);
      final button = tester.getCenter(table.button);
      await tester.pump(_ms * 400);
      await table.press(button - const Offset(40, 0));
      expect(table.presses, isEmpty);
      await tester.pump(_ms * 20);
      await table.press(button + const Offset(40, 0));
      expect(table.presses, ['next']);
    });

    /// The phone takes the finger away before it lifts.
    Future<void> takenAway(WidgetTester tester, Offset at) async {
      final finger = await tester.startGesture(at);
      await tester.pump(fingerFrame);
      await finger.cancel();
      await tester.pump();
    }

    testWidgets('is heard after a tap elsewhere, as long after its own', (
      tester,
    ) async {
      final table = await _changed(tester);
      final button = tester.getCenter(table.button);
      await tester.pump(_ms * 200);
      await table.press(button);
      await tester.pump(_ms * 400);
      await table.press(const Offset(400, 100));
      await tester.pump(_ms * 150);
      await table.press(button);
      expect(table.presses, ['next board', 'next']);
    });

    testWidgets('is heard after the phone took the finger away', (
      tester,
    ) async {
      final table = await _changed(tester);
      final button = tester.getCenter(table.button);
      await tester.pump(_ms * 200);
      await takenAway(tester, button);
      await tester.pump(kDoubleTapTimeout);
      await table.press(button);
      expect(table.presses, ['next']);
    });

    for (final away in [false, true]) {
      testWidgets('is forgotten by the next change'
          '${away ? ', the phone took the finger away' : ''}', (tester) async {
        final table = await _changed(tester);
        final button = tester.getCenter(table.button);
        await tester.pump(_ms * 200);
        await (away ? takenAway(tester, button) : table.press(button));
        await tester.pump(const Duration(seconds: 10));
        await table.show('last');
        await tester.pump(fingerFrame);
        await tester.pump(_ms * 600);
        if (!away) await table.press(const Offset(400, 100));
        await tester.pump(_ms * 150);
        await table.press(
          tester.getCenter(find.widgetWithText(PrimaryButton, 'last')),
        );
        expect(table.presses, [if (!away) 'last board', 'last']);
      });
    }

    testWidgets('is heard after a pause whose lift was heard late', (
      tester,
    ) async {
      final table = await _played(tester);
      final button = tester.getCenter(table.button);
      await tester.pump(_ms * 200);
      final landed = await _now(tester);
      await _finger(tester, button, landed: landed, lifted: 50, heard: 600);
      await _finger(tester, button, landed: landed + _ms * 550);
      expect(table.presses, ['next']);
    });

    testWidgets('is heard after a pause', (tester) async {
      final table = await _changed(tester);
      final button = tester.getCenter(table.button);
      await tester.pump(_ms * 200);
      await table.press(button);
      await tester.pump(kDoubleTapTimeout);
      await table.press(button);
      expect(table.presses, ['next']);
    });
  });

  testWidgets('a slow phone whose first picture still has the last foot: the '
      'half second starts at the one with the new foot', (tester) async {
    final table = await _changed(tester, change: TableChanges.playAgain);
    await tester.pump(_ms * 100);
    await tester.pump(_ms * 520);
    await tester.pump(_ms * 200);
    await table.press(table.aim);
    expect(table.presses, isEmpty);
    await tester.pump(_ms * 180);
    await table.press(table.aim);
    expect(table.presses, isEmpty);
    await tester.pump(_ms * 100);
    await table.press(table.aim);
    expect(table.presses, ['next']);
  });

  testWidgets('a press let go is not the first half of a double tap', (
    tester,
  ) async {
    final table = await _changed(tester);
    await tester.pump(_ms * 400);
    await table.press(table.aim);
    expect(table.presses, isEmpty);
    await tester.pump(_ms * 20);
    final again = table.aim;
    await table.press(again);
    expect(table.presses, ['next'], reason: 'pressed again, and heard');
    await table.press(again);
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
        await _finger(tester, table.aim, landed: at);
        expect(table.presses, isEmpty);
        await _finger(tester, table.aim, landed: await _now(tester));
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
      await tester.pump(_ms * 300);
      await _finger(tester, table.aim, landed: await _now(tester));
      expect(table.presses, isEmpty);
      await tester.pump(_ms * 200);
      await _finger(tester, table.aim, landed: await _now(tester));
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

    /// The change goes on being drawn for [time].
    Future<void> draws(WidgetTester tester, int time) async {
      for (var t = 0; t < time; t += 20) {
        tester.binding.scheduleFrame();
        await tester.pump(_ms * 20);
      }
      tester.binding.scheduleFrame();
    }

    Future<List<String>> pressed(WidgetTester tester, _Table table) async {
      final landed = SchedulerBinding.instance.currentSystemFrameTimeStamp;
      await _finger(tester, table.aim, landed: landed);
      return table.presses;
    }

    testWidgets('the half second starts at the first picture it did draw, '
        'the one before left out', (tester) async {
      final table = await _played(tester);
      final shows = tester.binding.platformDispatcher.frameData.frameNumber;
      await draws(tester, 300);
      tells(tester, shows - 2);
      expect(await pressed(tester, table), isEmpty, reason: 'the last screen');
      tells(tester, shows + 3);
      await draws(tester, 400);
      expect(await pressed(tester, table), isEmpty);
      await draws(tester, 100);
      expect(await pressed(tester, table), ['next']);
    });

    for (final (how, told, sleeps) in [
      ('never told has the half second only', false, 500),
      ('stops telling is waited for one second', true, 1000),
    ]) {
      testWidgets('one that $how', (tester) async {
        final table = await _played(tester);
        FootGuard.tells = told;
        await draws(tester, sleeps - 100);
        expect(await pressed(tester, table), isEmpty);
        await draws(tester, 100);
        expect(await pressed(tester, table), ['next']);
      });
    }

    testWidgets('one that tells late never holds the button past the second', (
      tester,
    ) async {
      final table = await _played(tester);
      final shows = tester.binding.platformDispatcher.frameData.frameNumber;
      await draws(tester, 900);
      tells(tester, shows);
      expect(await pressed(tester, table), isEmpty, reason: 'just there');
      await draws(tester, 100);
      expect(await pressed(tester, table), ['next']);
    });

    for (final byHand in [false, true]) {
      testWidgets('no picture is asked of it, and a screen that stands still '
          'waits for none${byHand ? ', after a tap' : ''}', (tester) async {
        final table = await _changed(tester, still: true, byHand: byHand);
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
        await tester.pump(Motion.footWakes);
        expect(tester.binding.hasScheduledFrame, isFalse);
        await table.press(tester.getCenter(table.button));
        expect(table.presses, ['next']);
      });
    }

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

    testWidgets('a tap answered soon but seen late: let go until the second '
        'is over', (tester) async {
      final table = await _changed(tester, byHand: true);
      await draws(tester, 800);
      expect(await pressed(tester, table), isEmpty, reason: 'nothing there');
      await draws(tester, 200);
      expect(await pressed(tester, table), ['next']);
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
    await table.press(table.aim);
    expect(table.presses, isEmpty);
    await tester.pump(_ms * 100);
    await table.press(table.aim);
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
    await _finger(tester, table.aim, landed: at);
    expect(table.presses, isEmpty);
    await _finger(tester, table.aim, landed: await _now(tester));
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
