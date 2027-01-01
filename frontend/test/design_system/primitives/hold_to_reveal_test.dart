import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

import '../../helpers/pump_skinned.dart';
import '../../helpers/sheet/sheet_data.dart';
import '../../helpers/finger.dart';

final _seer = FaceContent.roleText(RoleId.seer);

/// The recorded Seer's My night: two pages.
final _myNight = Viewer.seer.myNight;
const _cover = 'Face down';
const _ms1 = Duration(milliseconds: 1);

/// The line the Seer's face shows first.
String get _secret => _seer.pages.first.lines.first;

class _Harness {
  _Harness({FaceContent? face}) : face = face ?? _seer;

  final FaceContent face;
  final changes = <bool>[];
  var revealed = 0;

  Widget build({bool inPlace = false, bool open = false}) => MaterialApp(
    theme: skinTheme(skinsUnderTest.values.first),
    builder: (context, child) =>
        GroundScope(ground: GroundKind.night, child: child!),
    home: Scaffold(
      body: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          HoldToReveal(
            target: 'Your card',
            face: face,
            inPlace: inPlace,
            open: open,
            onRevealChanged: changes.add,
            onRevealed: () => revealed++,
            cover: SizedBox.square(dimension: 200, child: const Text(_cover)),
          ),
          // Somewhere else for the keyboard's focus to go.
          TextButton(onPressed: () {}, child: const Text('Elsewhere')),
          const SizedBox(height: 40),
        ],
      ),
    ),
  );
}

Finder get _card => find.byType(HoldToReveal);
Finder get _face => find.byType(HeldFace);

/// The card as read out.
final _label = RegExp('^Your card');

Future<TestGesture> _press(WidgetTester tester) =>
    tester.startGesture(tester.getCenter(_card));

Future<void> _activate(WidgetTester tester) async {
  tester.semantics.tap(find.semantics.byLabel(_label));
  await tester.pump();
}

void main() {
  group('open: up by itself', () {
    testWidgets('shows when set, counts and learns nothing, hides when '
        'cleared; a hold after it shows it again', (tester) async {
      var open = false;
      var revealed = 0;
      final changes = <bool>[];
      late StateSetter set;
      await tester.pumpWidget(
        MaterialApp(
          theme: skinTheme(skinsUnderTest.values.first),
          builder: (context, child) =>
              GroundScope(ground: GroundKind.night, child: child!),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                set = setState;
                return Center(
                  child: HoldToReveal(
                    target: 'You',
                    face: _seer,
                    open: open,
                    onRevealChanged: changes.add,
                    onRevealed: () => revealed++,
                    cover: const SizedBox.square(dimension: 100),
                  ),
                );
              },
            ),
          ),
        ),
      );
      expect(_face, findsNothing);
      set(() => open = true);
      await tester.pump();
      await tester.pump();
      expect(_face, findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(revealed, 0, reason: 'opening is not a reveal');
      set(() => open = false);
      await tester.pump();
      expect(_face, findsNothing);
      expect(changes, [true, false]);
      final hold = await _press(tester);
      await tester.pump(HoldToReveal.holdDelay);
      expect(_face, findsOneWidget);
      await hold.up();
    });
  });

  group('timing', () {
    testWidgets('the face shows 120 ms after the press, not before, and '
        'hides on release', (tester) async {
      final h = _Harness();
      await tester.pumpWidget(h.build());
      final hold = await _press(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_face, findsNothing);
      await tester.pump(const Duration(milliseconds: 20));
      expect(_face, findsOneWidget);
      expect(find.text(_secret), findsOneWidget);

      await hold.up();
      await tester.pump();
      expect(_face, findsNothing);
      expect(h.changes, [true, false]);
    });

    testWidgets('a reveal counts the moment the face shows, once per '
        'showing', (tester) async {
      final h = _Harness();
      await tester.pumpWidget(h.build());
      final hold = await _press(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(h.revealed, 0);
      await tester.pump(const Duration(milliseconds: 20));
      expect(_face, findsOneWidget);
      expect(h.revealed, 1);
      await tester.pump(const Duration(seconds: 3));
      expect(h.revealed, 1);
      await hold.up();

      final glance = await _press(tester);
      await tester.pump(HoldToReveal.holdDelay);
      await glance.up();
      await tester.pump(const Duration(seconds: 1));
      expect(h.revealed, 2);
    });

    group('timed from the finger, on a phone too busy for its timers', () {
      /// The finger down and up by its own clock, [held] apart, while the
      /// app has [handled] of time between handling the two.
      Future<void> busyHold(
        WidgetTester tester, {
        required Duration held,
        Duration handled = Duration.zero,
      }) async {
        const landed = Duration(seconds: 30);
        final finger = TestPointer(9);
        await tester.sendEventToBinding(
          finger.down(tester.getCenter(_card), timeStamp: landed),
        );
        await tester.pump(handled);
        await tester.sendEventToBinding(finger.up(timeStamp: landed + held));
        await tester.pump();
      }

      testWidgets('held 1.6 s, both handled at once: it counts, and the face '
          'is not left up', (tester) async {
        final h = _Harness();
        await tester.pumpWidget(h.build());
        await busyHold(tester, held: const Duration(milliseconds: 1600));
        expect(h.revealed, 1);
        expect(_face, findsOneWidget, reason: 'drawn once, so it was seen');
        await tester.pump(HoldToReveal.flip - _ms1);
        expect(_face, findsOneWidget, reason: 'a look, not a flash');
        await tester.pump(_ms1);
        expect(_face, findsNothing);
        expect(h.changes, [true, false]);
        await tester.pump(const Duration(seconds: 2));
        expect(h.revealed, 1, reason: 'once');
      });

      testWidgets('the face up late: the lift counts it by the finger', (
        tester,
      ) async {
        final h = _Harness();
        await tester.pumpWidget(h.build());
        // The face showed (its timer ran) but the app saw only 300 ms of
        // the finger's 1.2 s.
        await busyHold(
          tester,
          held: const Duration(milliseconds: 1200),
          handled: const Duration(milliseconds: 300),
        );
        expect(h.revealed, 1);
        expect(h.changes, [true, false]);
      });

      testWidgets('a glance of 0.3 s counts; a tap shows nothing and '
          'counts nothing', (tester) async {
        final h = _Harness();
        await tester.pumpWidget(h.build());
        await busyHold(tester, held: const Duration(milliseconds: 80));
        await tester.pump(const Duration(seconds: 1));
        expect(h.revealed, 0);
        expect(h.changes, isEmpty);
        await busyHold(tester, held: const Duration(milliseconds: 300));
        expect(h.revealed, 1);
        await tester.pump(HoldToReveal.flip);
        expect(_face, findsNothing);
      });

      testWidgets('turned in place, both handled at once: the card is drawn '
          'face up once, then goes back', (tester) async {
        final h = _Harness();
        await tester.pumpWidget(h.build(inPlace: true));
        await busyHold(tester, held: const Duration(milliseconds: 1600));
        // The next frame of a phone this slow.
        await tester.pump(const Duration(milliseconds: 500));
        expect(_face, findsOneWidget, reason: 'face up, not offstage');
        expect(h.changes, [true]);
        await tester.pump(HoldToReveal.flip * 2);
        await tester.pumpAndSettle();
        expect(h.changes, [true, false]);
        expect(_face, findsNothing);
      });

      testWidgets('turned in place on a phone quick again: up for a whole turn '
          'after it has landed', (tester) async {
        final h = _Harness();
        await tester.pumpWidget(h.build(inPlace: true));
        await busyHold(tester, held: const Duration(milliseconds: 1600));
        const frame = Duration(milliseconds: 16);
        for (var t = frame; t < HoldToReveal.flip * 2; t += frame) {
          await tester.pump(frame);
          expect(h.changes, [true], reason: '$t after the first frame');
        }
        expect(_face, findsOneWidget);
        await tester.pump(frame * 2);
        await tester.pumpAndSettle();
        expect(h.changes, [true, false]);
        expect(_face, findsNothing);
      });

      testWidgets('turned in place with reduced motion: face up at once, one '
          'whole look, then gone', (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        final h = _Harness();
        await tester.pumpWidget(h.build(inPlace: true));
        await busyHold(tester, held: const Duration(milliseconds: 1600));
        expect(_face, findsOneWidget, reason: 'the first frame is the face');
        await tester.pump(HoldToReveal.flip - _ms1);
        expect(h.changes, [true], reason: 'a look, not a flash');
        await tester.pump(_ms1);
        expect(h.changes, [true, false]);
        await tester.pump();
        expect(_face, findsNothing);
      });

      testWidgets('a dialog over the screen in a late face\'s last moment: '
          'gone at once, told once, and not back after it', (tester) async {
        final h = _Harness();
        await tester.pumpWidget(h.build());
        await busyHold(tester, held: const Duration(milliseconds: 1600));
        expect(_face, findsOneWidget);
        showDialog<void>(
          context: tester.element(find.text('Elsewhere')),
          builder: (_) => const Text('A dialog'),
        );
        await tester.pump();
        expect(_face, findsNothing);
        await tester.pump(const Duration(seconds: 1));
        Navigator.of(tester.element(find.text('A dialog'))).pop();
        await tester.pumpAndSettle();
        expect(_face, findsNothing);
        expect(h.changes, [true, false]);
        expect(h.revealed, 1);
      });

      testWidgets('a result that opens by itself in a late face\'s last moment '
          'stays up', (tester) async {
        final h = _Harness();
        await tester.pumpWidget(h.build());
        await busyHold(tester, held: const Duration(milliseconds: 1600));
        await tester.pumpWidget(h.build(open: true));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(_face, findsOneWidget);
        expect(h.changes, [true]);
      });

      testWidgets('read out in a late face\'s last moment: it stays up', (
        tester,
      ) async {
        final h = _Harness();
        await tester.pumpWidget(h.build());
        await busyHold(tester, held: const Duration(milliseconds: 1600));
        await _activate(tester);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(_face, findsOneWidget);
        expect(h.changes, [true]);
      });

      testWidgets('taken for a hold by the timer, and the lift says it was a '
          'tap: gone at once', (tester) async {
        final h = _Harness();
        await tester.pumpWidget(h.build(inPlace: true));
        await busyHold(
          tester,
          held: const Duration(milliseconds: 80),
          handled: const Duration(milliseconds: 300),
        );
        expect(h.changes, [true, false]);
      });

      testWidgets('handled when the app is no longer in front: not left up', (
        tester,
      ) async {
        final h = _Harness();
        await tester.pumpWidget(h.build());
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        addTearDown(
          () => tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          ),
        );
        await busyHold(tester, held: const Duration(milliseconds: 1600));
        expect(h.changes, [true, false]);
        expect(_face, findsNothing);
      });

      for (final slid in [false, true]) {
        testWidgets('the card leaves the screen under a finger '
            '${slid ? 'slid off it' : 'just down'}, which lifts after: '
            'nothing breaks', (tester) async {
          await tester.pumpWidget(_Harness().build(inPlace: true));
          final finger = await _press(tester);
          await tester.pump(const Duration(milliseconds: 40));
          if (slid) {
            await finger.moveBy(const Offset(0, 60));
            await tester.pump();
          }
          await tester.pumpWidget(const SizedBox());
          await finger.up();
          await tester.pump();
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('taken off the screen in a late face\'s last moment: '
          'nothing is left to run', (tester) async {
        final h = _Harness();
        await tester.pumpWidget(h.build());
        await busyHold(tester, held: const Duration(milliseconds: 1600));
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
      });

      testWidgets('held again before the last face has gone: it stays while '
          'the finger does', (tester) async {
        final h = _Harness();
        await tester.pumpWidget(h.build(inPlace: true));
        await busyHold(tester, held: const Duration(milliseconds: 1600));
        // Drawn face up: its last moment has begun.
        await tester.pump(_ms1);
        const landed = Duration(seconds: 40);
        final finger = TestPointer(11);
        await tester.sendEventToBinding(
          finger.down(tester.getCenter(_card), timeStamp: landed),
        );
        await tester.sendEventToBinding(
          finger.move(
            tester.getCenter(_card),
            timeStamp: landed + const Duration(milliseconds: 200),
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(seconds: 2));
        expect(_face, findsOneWidget);
        await tester.sendEventToBinding(
          finger.up(timeStamp: landed + const Duration(seconds: 3)),
        );
        await tester.pumpAndSettle();
        expect(_face, findsNothing);
      });

      testWidgets('held 1.2 s and the browser takes the finger back (a '
          'cancel, not a lift): it counted as the face showed', (tester) async {
        final h = _Harness();
        await tester.pumpWidget(h.build());
        const landed = Duration(seconds: 30);
        final finger = TestPointer(9);
        await tester.sendEventToBinding(
          finger.down(tester.getCenter(_card), timeStamp: landed),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(_face, findsOneWidget);
        await tester.sendEventToBinding(
          finger.cancel(timeStamp: landed + const Duration(milliseconds: 1200)),
        );
        await tester.pump();
        expect(h.revealed, 1);
        expect(_face, findsNothing);
        await tester.pump(const Duration(seconds: 2));
        expect(h.revealed, 1, reason: 'once');
      });

      testWidgets('a finger taken back before the face shows counts '
          'nothing', (tester) async {
        final h = _Harness();
        await tester.pumpWidget(h.build());
        const landed = Duration(seconds: 30);
        final finger = TestPointer(9);
        await tester.sendEventToBinding(
          finger.down(tester.getCenter(_card), timeStamp: landed),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.sendEventToBinding(
          finger.cancel(timeStamp: landed + const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(h.revealed, 0);
      });
    });

    testWidgets('another finger touching the card while it is held does not '
        'end the hold or start its time again', (tester) async {
      final h = _Harness();
      await tester.pumpWidget(h.build());
      const landed = Duration(seconds: 30);
      final thumb = TestPointer(9);
      final other = TestPointer(10);
      final centre = tester.getCenter(_card);
      await tester.sendEventToBinding(thumb.down(centre, timeStamp: landed));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.sendEventToBinding(
        other.down(
          centre + const Offset(40, 40),
          timeStamp: landed + const Duration(milliseconds: 300),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.sendEventToBinding(
        other.up(timeStamp: landed + const Duration(milliseconds: 400)),
      );
      await tester.pump();
      expect(_face, findsOneWidget);
      await tester.sendEventToBinding(
        thumb.up(timeStamp: landed + const Duration(milliseconds: 1000)),
      );
      await tester.pump();
      expect(h.revealed, 1);
      expect(_face, findsNothing);
    });

    testWidgets('it stays as long as it is held: no cap', (tester) async {
      await tester.pumpWidget(_Harness().build());
      final longHold = await _press(tester);
      await tester.pump(const Duration(seconds: 30));
      expect(_face, findsOneWidget);
      await longHold.up();
    });

    testWidgets('a quick tap does not flash the face', (tester) async {
      final h = _Harness();
      await tester.pumpWidget(h.build());
      await pressLikeAFinger(tester, _card);
      await tester.pump(const Duration(milliseconds: 500));
      expect(_face, findsNothing);
      expect(h.changes, isEmpty);
    });

    testWidgets('two quick taps are taps, not a reveal: nothing waits for a '
        'second', (tester) async {
      final h = _Harness();
      await tester.pumpWidget(h.build());
      await pressLikeAFinger(tester, _card);
      await tester.pump(const Duration(milliseconds: 50));
      await pressLikeAFinger(tester, _card);
      await tester.pump();
      expect(_face, findsNothing);
      expect(h.revealed, 0);
    });
  });

  group('the face', () {
    testWidgets('is drawn above the touch point, never under the thumb', (
      tester,
    ) async {
      await tester.pumpWidget(_Harness().build());
      final hold = await _press(tester);
      await tester.pump(HoldToReveal.holdDelay);
      final face = tester.getRect(_face);
      expect(face.bottom, lessThanOrEqualTo(tester.getCenter(_card).dy));
      await hold.up();
    });

    testWidgets('follows the held card when the screen changes under the '
        'finger, and stays whole on it', (tester) async {
      // Opened on a tall phone, then the screen shrinks while held (a
      // browser's bar, a turned phone): the card moves up, the face with it.
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_Harness().build());
      final hold = await _press(tester);
      await tester.pump(HoldToReveal.holdDelay);
      for (final size in const [Size(360, 640), Size(360, 780)]) {
        tester.view.physicalSize = size;
        await tester.pump();
        final face = tester.getRect(_face);
        final screen = Offset.zero & size;
        expect(screen.contains(face.topLeft), isTrue, reason: '$size $face');
        expect(screen.contains(face.bottomRight), isTrue, reason: '$size');
        expect(
          face.bottom,
          lessThanOrEqualTo(tester.getCenter(_card).dy - HoldToReveal.gap),
          reason: 'never under the thumb at $size',
        );
      }
      await hold.up();
    });

    testWidgets('every showing shows every page at once, stacked: nothing '
        'waits behind a second hold', (tester) async {
      await tester.pumpWidget(_Harness(face: _myNight).build());
      final lines = [for (final page in _myNight.pages) ...page.lines];
      expect(lines, hasLength(greaterThan(1)));
      for (var i = 0; i < 2; i++) {
        final hold = await _press(tester);
        await tester.pump(HoldToReveal.holdDelay);
        for (final line in lines) {
          expect(find.text(line), findsOneWidget, reason: 'showing $i: $line');
        }
        await hold.up();
        await tester.pump();
      }
    });
  });

  group('it hides by itself', () {
    testWidgets('when the app leaves the foreground, and stays hidden', (
      tester,
    ) async {
      await tester.pumpWidget(_Harness().build());
      await _press(tester);
      await tester.pump(HoldToReveal.holdDelay);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(_face, findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(_face, findsNothing);
    });

    testWidgets('when the keyboard\'s focus moves away', (tester) async {
      await tester.pumpWidget(_Harness().build());
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(_face, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_face, findsNothing);
    });

    testWidgets('when another route covers the screen, and it cannot be '
        'shown while covered', (tester) async {
      final semantics = tester.ensureSemantics();
      final h = _Harness();
      await tester.pumpWidget(h.build());
      await _activate(tester);
      expect(_face, findsOneWidget);
      showDialog<void>(
        context: tester.element(find.text('Elsewhere')),
        builder: (_) => const Text('A dialog'),
      );
      await tester.pump();
      expect(_face, findsNothing);
      expect(h.changes, [true, false]);

      // The handler a screen reader would call, behind the dialog.
      tester
          .widget<Semantics>(
            find.descendant(of: _card, matching: find.byType(Semantics)).first,
          )
          .properties
          .onTap
          ?.call();
      await tester.pump();
      expect(_face, findsNothing);
      semantics.dispose();
    });
  });

  group('the accessible way', () {
    testWidgets('until shown it is a button, "{target}, hidden. Activate to '
        'show.", and the face is not read', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_Harness().build());
      final node = tester.getSemantics(_card);
      // The label, then the cover's own words ("Face down" here).
      expect(node.label, startsWith('Your card, hidden. Activate to show.'));
      expect(node, isSemantics(isButton: true, hasTapAction: true));
      expect(find.bySemanticsLabel(RegExp(_secret)), findsNothing);
      semantics.dispose();
    });

    testWidgets('activating shows the face, reads it aloud and counts, '
        'until activated again', (tester) async {
      final semantics = tester.ensureSemantics();
      final h = _Harness();
      await tester.pumpWidget(h.build());
      await _activate(tester);
      expect(_face, findsOneWidget);
      expect(h.revealed, 1);
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(_secret))),
        findsOneWidget,
      );
      await tester.pump(const Duration(minutes: 1));
      expect(_face, findsOneWidget);
      await _activate(tester);
      expect(_face, findsNothing);
      semantics.dispose();
    });

    testWidgets('a held face is never read out', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_Harness().build());
      await _press(tester);
      await tester.pump(HoldToReveal.holdDelay);
      expect(_face, findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(_secret))),
        findsNothing,
      );
      semantics.dispose();
    });

    testWidgets('a keyboard or switch activates it, with a focus ring', (
      tester,
    ) async {
      await tester.pumpWidget(_Harness().build());
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final ring = tester.widget<Container>(
        find.descendant(of: _card, matching: find.byType(Container)).first,
      );
      expect(ring.foregroundDecoration, isNotNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(_face, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(_face, findsNothing);
    });
  });

  group('nothing about the hidden state depends on the secret', () {
    testWidgets('its size is the cover\'s; the face is the one frame\'s size '
        'whatever it says', (tester) async {
      final covers = <Size>{};
      Future<Size> held(FaceContent face) async {
        await tester.pumpWidget(_Harness(face: face).build());
        covers.add(tester.getSize(_card));
        final hold = await _press(tester);
        await tester.pump(HoldToReveal.holdDelay);
        covers.add(tester.getSize(_card));
        final size = tester.getSize(_face);
        await hold.up();
        await tester.pumpWidget(const SizedBox());
        return size;
      }

      // One screen has one kind of face: every phone a role's card (04, 06)
      // or every phone My night (08).
      final cards = {
        for (final role in RoleId.values)
          await held(FaceContent.roleText(role)),
      };
      final nights = {
        for (final viewer in [Viewer.villager, Viewer.seer])
          await held(viewer.myNight),
      };
      expect(covers, {const Size.square(200)});
      expect(cards, hasLength(1));
      expect(nights, hasLength(1));
    });

    testWidgets('what is read out, and what is built, until it is shown', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final read = <String>{};
      for (final role in [RoleId.seer, RoleId.werewolf]) {
        await tester.pumpWidget(
          _Harness(face: FaceContent.roleText(role)).build(),
        );
        final node = tester.getSemantics(_card);
        read.add('${node.label}|${node.hint}|${node.value}');
        expect(_face, findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
      expect(read, hasLength(1));
      semantics.dispose();
    });
  });

  testWidgets('its text is capped at 1.6 times larger', (tester) async {
    // With the room for it: a short screen sets a role's card smaller still.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 1600);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(_Harness().build());
    await _press(tester);
    await tester.pump(HoldToReveal.holdDelay);
    final paragraph = tester.renderObject<RenderParagraph>(find.text(_secret));
    expect(paragraph.textScaler.scale(10), 16);
  });
}
