import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/core/perf/field_recorder.dart';
import 'package:midnight_village/core/perf/perf.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/missed_hold.dart';

import '../../helpers/pump_skinned.dart';

const _landed = Duration(seconds: 30);
const _long = Duration(milliseconds: 1500);
const _frame = Duration(milliseconds: 16);

Duration _ms(int ms) => Duration(milliseconds: ms);

/// A finger with its own clock; the app handles its events when the test
/// sends them, however late that is.
class _Finger {
  _Finger(this.tester, {int pointer = 9, this.kind = PointerDeviceKind.touch})
    : _pointer = TestPointer(pointer, kind);

  final WidgetTester tester;
  final PointerDeviceKind kind;
  final TestPointer _pointer;

  Offset get _card => tester.getCenter(find.byType(HoldToReveal));

  Future<void> down({Offset by = Offset.zero, Duration at = Duration.zero}) =>
      tester.sendEventToBinding(
        _pointer.down(_card + by, timeStamp: _landed + at),
      );
  Future<void> move(Offset by, Duration at) => tester.sendEventToBinding(
    _pointer.move(_card + by, timeStamp: _landed + at),
  );
  Future<void> up([Duration at = _long]) =>
      tester.sendEventToBinding(_pointer.up(timeStamp: _landed + at));
  Future<void> cancel([Duration at = _long]) =>
      tester.sendEventToBinding(_pointer.cancel(timeStamp: _landed + at));
}

void main() {
  late FieldRecorder recorder;

  setUp(() {
    recorder = FieldRecorder(now: () => 0, controlAt: (_, _) => null);
    Perf.recorder = recorder;
  });
  tearDown(() => Perf.recorder = const PerfOff());

  Future<void> pumpCard(
    WidgetTester tester, {
    bool inPlace = false,
    bool away = false,
    bool open = false,
    bool still = false,
  }) => pumpSkinned(
    tester,
    Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: HoldToReveal(
          target: 'Your card',
          face: FaceContent.roleText(RoleId.seer),
          inPlace: inPlace,
          away: away,
          open: open,
          cover: const SizedBox(width: 200, height: 280),
        ),
      ),
    ),
  );

  /// The same finger, both its events handled with no frame between: a hold
  /// that is missed unless something in between excuses it.
  Future<void> missOne(WidgetTester tester) async {
    final finger = _Finger(tester, pointer: 90);
    await finger.down();
    await finger.up();
    await tester.pumpAndSettle();
  }

  for (final (name, inPlace, away) in [
    ('drawn above the finger', false, false),
    ('turned in place', true, false),
    ('drawn elsewhere by the screen', false, true),
  ]) {
    group('a face $name', () {
      testWidgets('that never got a frame counts one', (tester) async {
        await pumpCard(tester, inPlace: inPlace, away: away);
        await missOne(tester);
        expect(recorder.missedHolds, 1);
      });

      testWidgets('that showed tells nothing', (tester) async {
        await pumpCard(tester, inPlace: inPlace, away: away);
        final finger = _Finger(tester);
        await finger.down();
        for (var i = 0; i < 40; i++) {
          await tester.pump(_frame);
        }
        await finger.up();
        await tester.pumpAndSettle();
        expect(recorder.missedHolds, 0);
      });
    });
  }

  testWidgets('a card in place whose only frames still showed its back counts '
      'one', (tester) async {
    await pumpCard(tester, inPlace: true);
    final finger = _Finger(tester);
    await finger.down();
    await tester.pump(HoldToReveal.holdDelay);
    expect(find.byType(HeldFace, skipOffstage: false), findsOneWidget);
    expect(find.byType(HeldFace), findsNothing, reason: 'not past its edge');
    await finger.up();
    await tester.pumpAndSettle();
    expect(recorder.missedHolds, 1);
  });

  testWidgets('a finger that lands while the card turns back is not owed the '
      'face still going away', (tester) async {
    await pumpCard(tester, inPlace: true);
    final first = _Finger(tester);
    await first.down();
    for (var i = 0; i < 40; i++) {
      await tester.pump(_frame);
    }
    await first.up();
    await tester.pump(_frame);

    final second = _Finger(tester, pointer: 10);
    await second.down();
    await tester.pump(_frame);
    expect(find.byType(HeldFace), findsOneWidget, reason: 'still going away');
    await second.up();
    await tester.pumpAndSettle();
    expect(recorder.missedHolds, 1);
  });

  testWidgets('with reduced motion a face shown tells nothing, one that never '
      'got a frame counts one', (tester) async {
    await pumpCard(tester, inPlace: true, still: true);
    final finger = _Finger(tester);
    await finger.down();
    await tester.pump(HoldToReveal.holdDelay);
    expect(find.byType(HeldFace), findsOneWidget, reason: 'up at once');
    await finger.up();
    await tester.pumpAndSettle();
    expect(recorder.missedHolds, 0);
    await missOne(tester);
    expect(recorder.missedHolds, 1);
  });

  testWidgets('a lift that never came is forgotten once the page left the '
      'front: every miss after it counts', (tester) async {
    await pumpCard(tester);
    void page(AppLifecycleState state) =>
        tester.binding.handleAppLifecycleStateChanged(state);
    addTearDown(() => page(AppLifecycleState.resumed));

    await _Finger(tester).down();
    await tester.pump(HoldToReveal.holdDelay);
    expect(find.byType(HeldFace), findsOneWidget);
    page(AppLifecycleState.inactive);
    page(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    for (var n = 1; n <= 3; n++) {
      final finger = _Finger(tester, pointer: 20 + n);
      await finger.down();
      await finger.up();
      await tester.pumpAndSettle();
      expect(recorder.missedHolds, n);
    }
  });

  testWidgets('two missed one after the other, no frame between, count two', (
    tester,
  ) async {
    await pumpCard(tester);
    final finger = _Finger(tester);
    await finger.down();
    await finger.up();
    await finger.down();
    await tester.pump(_frame);
    await finger.up();
    await tester.pumpAndSettle();
    expect(recorder.missedHolds, 2);
  });

  testWidgets('a face drawn in one frame only, just before the lift, tells '
      'nothing', (tester) async {
    await pumpCard(tester);
    final finger = _Finger(tester);
    await finger.down();
    await tester.pump(HoldToReveal.holdDelay);
    expect(find.byType(HeldFace), findsOneWidget);
    await finger.up();
    await tester.pumpAndSettle();
    expect(recorder.missedHolds, 0);
  });

  testWidgets('a slow tap is not a missed hold until the finger was down for '
      '500 ms by its own times', (tester) async {
    await pumpCard(tester);
    for (final (held, missed) in [(_ms(499), 0), (_ms(500), 1)]) {
      final finger = _Finger(tester);
      await finger.down();
      await finger.up(held);
      await tester.pumpAndSettle();
      expect(recorder.missedHolds, missed, reason: '$held');
    }
  });

  group('not a missed hold:', () {
    testWidgets('the browser took the touch back', (tester) async {
      await pumpCard(tester);
      final finger = _Finger(tester);
      await finger.down();
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(recorder.missedHolds, 0);
      await missOne(tester);
      expect(recorder.missedHolds, 1, reason: 'the next one still counts');
    });

    testWidgets('the finger slid away, seen as it moved or only as it lifted; '
        'one that trembled is still a hold', (tester) async {
      await pumpCard(tester);
      Future<void> slide(Offset to, {Offset? back}) async {
        final finger = _Finger(tester);
        await finger.down();
        await finger.move(to, _ms(60));
        if (back != null) await finger.move(back, _ms(90));
        await finger.up();
        await tester.pumpAndSettle();
      }

      await slide(const Offset(0, kTouchSlop + 1));
      await slide(const Offset(0, kTouchSlop + 1), back: Offset.zero);
      expect(recorder.missedHolds, 0);
      await slide(const Offset(0, kTouchSlop - 1));
      expect(recorder.missedHolds, 1);
    });

    testWidgets('a second finger is on the card, whichever lifts first', (
      tester,
    ) async {
      await pumpCard(tester);
      for (final firstLeavesFirst in [true, false]) {
        final one = _Finger(tester);
        final two = _Finger(tester, pointer: 10);
        await one.down();
        await two.down(by: const Offset(40, 40));
        for (final finger in firstLeavesFirst ? [one, two] : [two, one]) {
          await finger.up();
        }
        await tester.pumpAndSettle();
        expect(recorder.missedHolds, 0);
      }
      await missOne(tester);
      expect(recorder.missedHolds, 1, reason: 'alone again');
    });

    testWidgets('a finger that lands while another stays on the card', (
      tester,
    ) async {
      await pumpCard(tester);
      final stays = _Finger(tester);
      final two = _Finger(tester, pointer: 10);
      await stays.down();
      await two.down(by: const Offset(40, 40));
      await two.up();
      final three = _Finger(tester, pointer: 11);
      await three.down(by: const Offset(40, 40));
      await three.up();
      expect(recorder.missedHolds, 0);
      await stays.up();
      await tester.pumpAndSettle();
    });

    testWidgets('a mouse', (tester) async {
      await pumpCard(tester);
      final mouse = _Finger(tester, kind: PointerDeviceKind.mouse);
      await mouse.down();
      await mouse.up();
      await tester.pumpAndSettle();
      expect(recorder.missedHolds, 0);
    });

    testWidgets('the page was not in front as the finger landed, or left the '
        'front under it', (tester) async {
      await pumpCard(tester);
      void page(AppLifecycleState state) =>
          tester.binding.handleAppLifecycleStateChanged(state);
      addTearDown(() => page(AppLifecycleState.resumed));

      page(AppLifecycleState.inactive);
      final finger = _Finger(tester);
      await finger.down();
      page(AppLifecycleState.resumed);
      await finger.up();
      expect(recorder.missedHolds, 0, reason: 'landed on a page behind');

      await finger.down();
      page(AppLifecycleState.inactive);
      page(AppLifecycleState.resumed);
      await finger.up();
      expect(recorder.missedHolds, 0, reason: 'left the front and came back');
      await tester.pumpAndSettle();
      await missOne(tester);
      expect(recorder.missedHolds, 1);
    });

    testWidgets('another route is over the card as the finger lifts, or came '
        'and went under it', (tester) async {
      late StateSetter set;
      var covered = false;
      final card = MaterialPage<void>(
        child: Center(
          child: HoldToReveal(
            target: 'Your card',
            face: FaceContent.roleText(RoleId.seer),
            cover: const SizedBox(width: 200, height: 280),
          ),
        ),
      );
      await pumpSkinned(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return Navigator(
              pages: [
                card,
                if (covered) const MaterialPage<void>(child: SizedBox()),
              ],
              onDidRemovePage: (_) {},
            );
          },
        ),
      );
      Future<void> cover(bool now) async {
        set(() => covered = now);
        await tester.pump();
      }

      final finger = _Finger(tester);
      await finger.down();
      await cover(true);
      await finger.up();
      expect(recorder.missedHolds, 0, reason: 'over it');
      await cover(false);
      await tester.pumpAndSettle();

      await finger.down();
      await cover(true);
      await cover(false);
      await finger.up();
      expect(recorder.missedHolds, 0, reason: 'came and went');
      await tester.pumpAndSettle();
      await missOne(tester);
      expect(recorder.missedHolds, 1);
    });

    testWidgets('another route was opened in the frame the finger lifts', (
      tester,
    ) async {
      await pumpCard(tester);
      final finger = _Finger(tester);
      await finger.down();
      showDialog<void>(
        context: tester.element(find.byType(HoldToReveal)),
        builder: (_) => const SizedBox(),
      );
      await finger.up();
      await tester.pumpAndSettle();
      expect(recorder.missedHolds, 0);
    });

    testWidgets('the card went away under the finger', (tester) async {
      await pumpCard(tester);
      final finger = _Finger(tester);
      await finger.down();
      await tester.pumpWidget(const SizedBox());
      await finger.up();
      expect(recorder.missedHolds, 0);
    });

    testWidgets('the face was up already, or came up by itself', (
      tester,
    ) async {
      await pumpCard(tester);
      final finger = _Finger(tester);
      await finger.down();
      await pumpCard(tester, open: true);
      await finger.up();
      await tester.pumpAndSettle();
      expect(recorder.missedHolds, 0, reason: 'came up by itself');

      await pumpCard(tester);
      await pumpCard(tester, open: true);
      await tester.pumpAndSettle();
      expect(find.byType(HeldFace), findsOneWidget);
      await finger.down();
      await finger.up();
      expect(recorder.missedHolds, 0, reason: 'up already');
    });
  });

  testWidgets('watching asks for no frame: a missed hold leaves none behind '
      'that the hold itself did not ask for', (tester) async {
    final watch = MissedHold();
    const down = PointerDownEvent(timeStamp: _landed);
    watch
      ..landed(down)
      ..left(PointerUpEvent(timeStamp: _landed + _long));
    expect(recorder.missedHolds, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
