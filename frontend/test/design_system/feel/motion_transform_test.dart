import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/motion_transform.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/paper_seal.dart';
import 'package:midnight_village/design_system/primitives/sound_board.dart';
import 'package:midnight_village/design_system/teach/lifted_edge.dart';

import '../../helpers/finger.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/still_screen.dart' show recordWork;

class _Level extends ValueNotifier<double> {
  _Level(super.value);

  bool get watched => hasListeners;

  late final animation = Animation<double>.fromValueListenable(this);
}

Rect _spoken(SemanticsNode node) {
  var box = node.rect;
  for (SemanticsNode? n = node; n != null; n = n.parent) {
    if (n.transform case final matrix?) {
      box = MatrixUtils.transformRect(matrix, box);
    }
  }
  return box;
}

void main() {
  testWidgets('the vote stamp, horn and lifted card run without rebuilds', (
    tester,
  ) async {
    final landing = AnimationController(vsync: tester, duration: Motion.press);
    addTearDown(landing.dispose);
    await pumpSkinned(
      tester,
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PaperSeal(size: 27, landing: landing),
          SizedBox.square(
            dimension: 72,
            child: SoundHorn(open: false, swings: true, onTap: () {}),
          ),
          const LiftedEdge(asks: true, child: SizedBox(width: 56, height: 72)),
        ],
      ),
    );
    // Settle the horn's asset before counting animation work.
    final horn = find.descendant(
      of: find.byType(SoundHorn),
      matching: find.byType(Image),
    );
    await tester.runAsync(
      () =>
          precacheImage(tester.widget<Image>(horn).image, tester.element(horn)),
    );
    await tester.pump();
    final stamp = tester.renderObject(
      find.descendant(
        of: find.byType(PaperSeal),
        matching: find.byType(CustomPaint),
      ),
    );
    landing.forward();
    await tester.pump();
    final motion = await recordWork(() async {
      const frame = Duration(milliseconds: 16);
      final duration = LiftedEdge.first + LiftedEdge.lift;
      for (var t = Duration.zero; t < duration; t += frame) {
        await tester.pump(frame);
      }
    });
    expect(motion.rebuilt, isEmpty);
    expect(
      motion.painted.where((o) => o == stamp),
      hasLength(1),
      reason: 'the scalloped wax is painted once while it lands',
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the finger and screen reader follow the moving picture', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final level = _Level(0);
    addTearDown(level.dispose);
    var taps = 0;
    void tap() => taps++;
    const key = ValueKey('moving');
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: MotionTransform(
            animation: level.animation,
            matrix: (t) => Matrix4.translationValues(80 * t, 0, 0),
            child: Semantics(
              key: key,
              container: true,
              label: 'Pick',
              button: true,
              onTap: tap,
              excludeSemantics: true,
              child: GestureDetector(
                onTap: tap,
                behavior: HitTestBehavior.opaque,
                child: const SizedBox.square(dimension: 48),
              ),
            ),
          ),
        ),
      ),
    );
    final part = find.byKey(key);
    final rest = tester.getRect(part);
    level.value = 1;
    await tester.pump();
    final moved = rest.shift(const Offset(80, 0));
    expect(tester.getRect(part), moved);
    expect(_spoken(tester.getSemantics(part)), moved);
    await pressAtLikeAFinger(tester, rest.center);
    expect(taps, 0);
    await pressAtLikeAFinger(tester, moved.center);
    expect(taps, 1);
    tester.semantics.tap(find.semantics.byLabel('Pick'));
    await tester.pump();
    expect(taps, 2);
  });

  testWidgets(
    'changing the animation, matrix or pivot takes effect immediately',
    (tester) async {
      final first = _Level(0.5);
      final second = _Level(0.25);
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      const box = SizedBox.square(dimension: 40);
      Future<void> show(_Level level, double by, Alignment pivot) =>
          tester.pumpWidget(
            Center(
              child: MotionTransform(
                animation: level.animation,
                matrix: (t) => Matrix4.diagonal3Values(t * by, t * by, 1),
                alignment: pivot,
                child: box,
              ),
            ),
          );
      Rect drawn() {
        final child = tester.renderObject<RenderBox>(find.byWidget(box));
        return MatrixUtils.transformRect(
          child.getTransformTo(null),
          Offset.zero & child.size,
        );
      }

      await show(first, 2, Alignment.bottomCenter);
      final rest = drawn();
      await show(first, 1, Alignment.bottomCenter);
      expect(drawn().width, 20);
      expect(drawn().bottomCenter, rest.bottomCenter);
      await show(second, 1, Alignment.bottomCenter);
      expect(first.watched, isFalse);
      expect(second.watched, isTrue);
      expect(drawn().width, 10);
      await show(second, 1, Alignment.topLeft);
      expect(drawn().topLeft, rest.topLeft);
      second.value = 1;
      await tester.pump();
      expect(drawn(), rest);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(second.watched, isFalse);
    },
  );
}
