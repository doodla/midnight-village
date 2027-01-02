import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/leaving.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/busy_glow.dart';
import 'package:midnight_village/design_system/primitives/hanging_lantern.dart';
import 'package:midnight_village/design_system/primitives/notice.dart';
import 'package:midnight_village/design_system/primitives/paper_lantern.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/design_system/primitives/screen_lantern.dart';
import 'package:midnight_village/design_system/primitives/waiting_sign.dart';

import '../../helpers/pump_skinned.dart';
import '../../helpers/finger.dart';
import '../../helpers/said.dart';

void main() {
  double drop(WidgetTester tester, [Finder? within]) => tester
      .widget<SlideTransition>(
        find.descendant(
          of: within ?? find.byType(HangingLantern),
          matching: find.byType(SlideTransition, skipOffstage: false),
          skipOffstage: false,
        ),
      )
      .position
      .value
      .dy;

  double lit(WidgetTester tester) =>
      tester.widget<PaperLantern>(find.byType(PaperLantern)).lit;

  double swing(WidgetTester tester) {
    final turn = tester
        .renderObject<RenderBox>(find.byType(PaperLantern))
        .getTransformTo(tester.renderObject(find.byType(HangingLantern)));
    return math.atan2(turn.entry(1, 0), turn.entry(0, 0)) / (2 * math.pi);
  }

  testWidgets('shows no lantern when the answer comes within the first '
      'moment, so a quick load never flashes one', (tester) async {
    await pumpSkinned(tester, const Waiting());
    expect(drop(tester), -1, reason: 'still up behind its edge');
    expect(find.byType(PaperLantern), findsNothing, reason: 'nor drawn');
    await tester.pump(Motion.signAfter - const Duration(milliseconds: 1));
    expect(drop(tester), -1);
    expect(find.byType(PaperLantern), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a wait that is leaving lets no lantern down, and once it stays '
      'after all the lantern comes', (tester) async {
    late StateSetter change;
    var leaving = false;
    await pumpSkinned(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          change = setState;
          return LeavingScope(leaving: leaving, child: const Waiting());
        },
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    change(() => leaving = true);
    await tester.pump();
    await tester.pump(Motion.signAfter);
    await tester.pump(Motion.settle);
    expect(drop(tester), -1);
    expect(find.byType(PaperLantern), findsNothing);
    change(() => leaving = false);
    await tester.pump();
    await tester.pump(Motion.settle);
    await tester.pump(Motion.settle);
    expect(drop(tester), 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('one lantern is let down after the first moment, lit, and '
      'swings while the wait lasts', (tester) async {
    await pumpSkinned(tester, const Waiting());
    await tester.pump(Motion.signAfter);
    await tester.pump(Motion.settle);
    await tester.pump(Motion.settle);
    expect(drop(tester), 0);
    expect(find.byType(HangingLantern), findsOneWidget);
    expect(lit(tester), 1);
    final angles = <double>{};
    for (var ms = 0; ms < Motion.swing.inMilliseconds; ms += 100) {
      await tester.pump(const Duration(milliseconds: 100));
      angles.add(swing(tester));
    }
    expect(angles.length, greaterThan(5), reason: 'it swings');
    expect(
      angles.every((a) => a.abs() <= HangingLantern.reach / 6),
      isTrue,
      reason: 'gently',
    );
    await tester.pump(const Duration(seconds: 6));
    expect(
      find.byType(Text),
      findsNothing,
      reason: 'a long wait adds no words',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the wait ending takes its swing with it: nothing ticks after', (
    tester,
  ) async {
    await pumpSkinned(tester, const Waiting());
    await tester.pump(Motion.signAfter);
    await tester.pump(Motion.settle);
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await pumpSkinned(tester, const SizedBox());
    await tester.pump();
    expect(find.byType(HangingLantern), findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a failing fetch puts the lantern out beside "Try again", in no '
      'other words, and it settles still', (tester) async {
    final semantics = tester.ensureSemantics();
    var tried = 0;
    await pumpSkinned(tester, Waiting(failing: true, onRetry: () => tried++));
    await tester.pump(Motion.smoke);
    await tester.pump(Motion.smoke);
    expect(lit(tester), 0);
    expect(find.text(BannerCopy.offline), findsNothing);
    expect(find.bySemanticsLabel(RegExp(BannerCopy.offline)), findsOneWidget);
    semantics.dispose();
    expect(find.text(BannerCopy.tryAgain), findsOneWidget);
    await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
    expect(tried, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'out is still');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('"Try again" never shows beside a lit lantern: it comes the '
      'frame the light goes out, with no wait', (tester) async {
    await pumpSkinned(tester, Waiting(onRetry: () {}));
    await tester.pump(Motion.signAfter);
    await tester.pump(Motion.settle);
    expect(lit(tester), 1);
    expect(find.text(BannerCopy.tryAgain), findsNothing);
    await pumpSkinned(tester, Waiting(failing: true, onRetry: () {}));
    expect(find.text(BannerCopy.tryAgain), findsOneWidget);
    expect(lit(tester), 0);
    await pumpSkinned(tester, Waiting(onRetry: () {}));
    expect(find.text(BannerCopy.tryAgain), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the fetch back, the same lantern relights and swings again', (
    tester,
  ) async {
    await pumpSkinned(tester, const Waiting(failing: true));
    await tester.pump(Motion.smoke);
    expect(lit(tester), 0);
    await pumpSkinned(tester, const Waiting());
    await tester.pump(Motion.quick);
    await tester.pump(Motion.quick);
    expect(lit(tester), 1);
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with reduce motion the lantern hangs still, lit or out', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpSkinned(tester, const Waiting());
    await tester.pump(Motion.signAfter);
    await tester.pump();
    expect(drop(tester), 0, reason: 'cut in');
    await tester.pump(Motion.swing);
    expect(swing(tester), 0);
    expect(
      tester.binding.hasScheduledFrame,
      isFalse,
      reason: 'nothing swings, so no frame is asked for',
    );
    await pumpSkinned(tester, const Waiting(failing: true));
    await tester.pump();
    expect(lit(tester), 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a busy control\'s light breathes for as long as the tap is on '
      'its way: no rest that would read as stuck', (tester) async {
    await pumpSkinned(
      tester,
      const SizedBox(width: 200, height: 56, child: BusyGlow()),
    );
    for (var t = Duration.zero; t < Motion.restMost * 2; t += Motion.settle) {
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await tester.pump(Motion.settle);
    }
    await tester.pumpWidget(const SizedBox());
  });

  group('a screen\'s lantern', () {
    Widget hooked(Widget child) => SizedBox(
      width: 300,
      height: 400,
      child: ScreenLantern(
        child: Column(
          children: [
            const LanternEdge(child: SizedBox(width: 300, height: 100)),
            child,
          ],
        ),
      ),
    );

    final hook = find.byType(ScreenLantern);
    Finder lantern() =>
        find.descendant(of: hook, matching: find.byType(HangingLantern));

    testWidgets('a tap not sent: no words, the lantern is let down out beside '
        '"Try again", and "Try again" sends again', (tester) async {
      var tried = 0;
      await pumpSkinned(
        tester,
        hooked(
          Notice(
            message: BannerCopy.notSent,
            action: BannerCopy.tryAgain,
            onAction: () => tried++,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(Motion.settle);
      await tester.pump(Motion.settle);
      await tester.pump(Motion.smoke);
      expect(find.byType(HangingLantern), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(LostSign),
          matching: find.byType(HangingLantern),
        ),
        findsOneWidget,
        reason: 'the sign hangs its own, and the screen none',
      );
      expect(drop(tester), 0);
      expect(lit(tester), 0);
      final beside =
          tester.getRect(find.byType(PaperScrap)).left -
          tester.getRect(find.byType(HangingLantern)).right;
      expect(beside, inInclusiveRange(0, Space.md), reason: 'one sign');
      expect(
        tester.getSize(find.byType(LostSign)).height,
        lessThanOrEqualTo(PaperScrap.touchHeight),
        reason: 'no taller than the line it stands for: nothing above shrinks',
      );
      expect(find.text(BannerCopy.notSent), findsNothing);
      await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
      expect(tried, 1);
      await tester.pump(const Duration(seconds: 2));
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a screen reader presses "Try again" as the scrap itself, '
        'not the whole row the sign takes', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpSkinned(
        tester,
        hooked(
          Notice(
            message: BannerCopy.notSent,
            action: BannerCopy.tryAgain,
            onAction: () {},
          ),
        ),
      );
      await tester.pump();
      final scrap = find.byType(PaperScrap);
      final node = tester.getSemantics(scrap);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(node.rect.size, tester.getSize(scrap));
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the server back, it relights and is drawn up', (tester) async {
      await pumpSkinned(
        tester,
        hooked(const Notice(message: BannerCopy.offline)),
      );
      await tester.pump();
      await tester.pump(Motion.settle);
      await tester.pump(Motion.smoke);
      expect(lit(tester), 0);
      expect(find.text(BannerCopy.offline), findsNothing);
      await pumpSkinned(tester, hooked(const SizedBox()));
      await tester.pump();
      await tester.pump(Motion.quick);
      expect(lit(tester), 1);
      await tester.pump(Motion.quick);
      await tester.pump(Motion.settle);
      await tester.pump(Motion.settle);
      expect(lantern(), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('with reduce motion the server back takes it up at once', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await pumpSkinned(
        tester,
        hooked(const Notice(message: BannerCopy.offline)),
      );
      await tester.pump();
      await tester.pump(Motion.settle);
      await tester.pump(Motion.settle);
      expect(lit(tester), 0);
      await pumpSkinned(tester, hooked(const SizedBox()));
      await tester.pump();
      await tester.pump(Motion.settle);
      await tester.pump(Motion.settle);
      expect(tester.takeException(), isNull);
      expect(lantern(), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
      'a lost sign with no lantern of its own is shown by the screen\'s',
      (tester) async {
        await pumpSkinned(
          tester,
          Stack(
            children: [
              hooked(const SizedBox()),
              const Notice(message: BannerCopy.offline),
            ],
          ),
        );
        await tester.pump();
        await tester.pump(Motion.settle);
        expect(lantern(), findsOneWidget);
        expect(said(BannerCopy.offline), findsOneWidget, reason: 'heard');
        await pumpSkinned(tester, hooked(const SizedBox()));
        await tester.pump();
        await tester.pump(Motion.quick);
        await tester.pump(Motion.settle);
        await tester.pump(Motion.settle);
        expect(lantern(), findsNothing);
        expect(said(BannerCopy.offline), findsNothing);
        expect(ScreenLantern.lost.value, isEmpty);
        expect(ScreenLantern.owned.value, 0);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets('a screen that waits keeps its one lantern: the frame hangs '
        'none beside it', (tester) async {
      await pumpSkinned(
        tester,
        hooked(
          const Column(
            children: [
              Waiting(failing: true),
              Notice(message: BannerCopy.offline),
            ],
          ),
        ),
      );
      await tester.pump();
      await tester.pump(Motion.settle);
      expect(find.byType(HangingLantern), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a lit wait on a screen that has lost the server goes out '
        'with it, and says so', (tester) async {
      await pumpSkinned(
        tester,
        hooked(
          const Column(
            children: [
              Waiting(centred: true),
              Notice(message: BannerCopy.offline),
            ],
          ),
        ),
      );
      await tester.pump(Motion.signAfter);
      await tester.pump(Motion.settle);
      await tester.pump(Motion.smoke);
      final lanterns = tester.widgetList<HangingLantern>(
        find.byType(HangingLantern),
      );
      expect(lanterns.where((l) => !l.lit), isNotEmpty, reason: 'one out');
      expect(lanterns.where((l) => l.lit), isEmpty, reason: 'none lit');
      expect(find.byType(PaperScrap), findsNothing);
      expect(said(BannerCopy.offline), findsOneWidget);
      await pumpSkinned(
        tester,
        hooked(const Column(children: [Waiting(centred: true), SizedBox()])),
      );
      await tester.pump();
      await tester.pump();
      expect(
        tester.widgetList<HangingLantern>(find.byType(HangingLantern)),
        everyElement(predicate<HangingLantern>((l) => l.lit)),
        reason: 'the server back, it relights',
      );
      await tester.pumpWidget(const SizedBox());
    });

    Rect body(WidgetTester tester) => tester.getRect(
      find.descendant(of: hook, matching: find.byType(PaperLantern)),
    );

    testWidgets('lost, the screen\'s lantern hangs at the top in the middle, '
        'at its one size, on the phone\'s inset, and nothing moves', (
      tester,
    ) async {
      const name = Text('Ben');
      Widget inset(Widget child) => MediaQuery(
        data: const MediaQueryData(padding: EdgeInsets.only(top: Space.xl)),
        child: child,
      );
      await pumpSkinned(tester, inset(hooked(name)));
      final before = tester.getRect(find.text('Ben'));
      await pumpSkinned(
        tester,
        inset(
          Stack(
            children: [
              hooked(name),
              const Notice(message: BannerCopy.offline),
            ],
          ),
        ),
      );
      await tester.pump();
      await tester.pump(Motion.settle);
      expect(tester.getRect(find.text('Ben')), before);
      final screen = tester.getRect(hook);
      final lantern = body(tester);
      expect(lantern.width, ScreenLantern.size);
      expect(lantern.center.dx, moreOrLessEquals(screen.center.dx));
      expect(lantern.top, moreOrLessEquals(screen.top));
      expect(
        tester.widget<PaperLantern>(find.byType(PaperLantern)).cord,
        Space.xl,
        reason: 'its cord is the inset, from the very top',
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a screen reader hears it from a node of its own, as large '
        'as the lantern hung, before a pixel of it is drawn', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpSkinned(
        tester,
        Stack(
          children: [
            hooked(const SizedBox()),
            const Notice(message: BannerCopy.offline),
          ],
        ),
      );
      await tester.pump();
      expect(drop(tester, hook), -1, reason: 'not let down yet: none drawn');
      final node = tester.getSemantics(said(BannerCopy.offline));
      expect(node.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
      expect(
        node.rect.size,
        Size(
          ScreenLantern.size,
          HangingLantern.heightOn(0, size: ScreenLantern.size),
        ),
      );
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('a still lantern draws nothing again', () {
    Future<List<RenderObject>> painted(
      WidgetTester tester,
      Widget lantern,
    ) async {
      final ticking = AnimationController(
        vsync: tester,
        duration: Motion.settle * 3,
      )..repeat();
      addTearDown(ticking.dispose);
      await pumpSkinned(
        tester,
        Column(
          children: [
            lantern,
            RepaintBoundary(
              child: CustomPaint(
                size: const Size.square(Space.xl),
                painter: _Ticking(ticking),
              ),
            ),
          ],
        ),
      );
      await tester.pump(Motion.settle * 4);
      await tester.pump(Motion.smoke);
      final drawn = <RenderObject>[];
      debugProfilePaintsEnabled = true;
      debugOnProfilePaint = drawn.add;
      try {
        for (var i = 0; i < 4; i++) {
          await tester.pump(Motion.settle);
        }
      } finally {
        debugProfilePaintsEnabled = false;
        debugOnProfilePaint = null;
        ticking.stop();
      }
      expect(drawn, isNotEmpty, reason: 'the neighbour drew every frame');
      final mine = tester.renderObject(find.byType(HangingLantern));
      bool inside(RenderObject r) {
        for (RenderObject? p = r; p != null; p = p.parent) {
          if (identical(p, mine)) return true;
        }
        return false;
      }

      return drawn.where(inside).toList();
    }

    testWidgets('out and settled, while a neighbour ticks', (tester) async {
      expect(await painted(tester, const HangingLantern(lit: false)), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('lit and still, while a neighbour ticks', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      expect(await painted(tester, const HangingLantern(lit: true)), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  });
}

/// Draws on every tick of [tick], so a frame is drawn beside what is tested.
class _Ticking extends CustomPainter {
  _Ticking(this.tick) : super(repaint: tick);

  final Animation<double> tick;

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawRect(Offset.zero & size * tick.value, Paint());

  @override
  bool shouldRepaint(_Ticking old) => false;
}
