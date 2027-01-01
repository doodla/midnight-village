import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';

const _fold = PhaseChange(
  'fold',
  beats: [
    Beat.leave(
      length: Duration(seconds: 1),
      parts: [Marked()],
      move: PartMove.fold,
    ),
  ],
);

/// A branch shared by all the rows, counting the work of moving them.
class _Branch extends SingleChildRenderObjectWidget {
  const _Branch({required super.child});

  @override
  _Count createRenderObject(BuildContext context) => _Count();
}

class _Count extends RenderProxyBox {
  int transforms = 0;
  int layouts = 0;
  int paints = 0;

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    transforms++;
    super.applyPaintTransform(child, transform);
  }

  @override
  void performLayout() {
    layouts++;
    super.performLayout();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    paints++;
    super.paint(context, offset);
  }
}

Widget _screen(Animation<double> clock, Widget child) => PartedScreen(
  change: _fold,
  clock: clock,
  leaving: true,
  child: Align(alignment: Alignment.topLeft, child: child),
);

Widget _rows(int count) => Column(
  mainAxisSize: MainAxisSize.min,
  children: [
    for (var i = 0; i < count; i++)
      ChangePart(name: i, child: const SizedBox(width: 160, height: 40)),
  ],
);

void main() {
  testWidgets('eight folding rows read their shared transform once per frame', (
    tester,
  ) async {
    final clock = AnimationController(vsync: tester, value: 0.1);
    addTearDown(clock.dispose);
    var builds = 0;
    await tester.pumpWidget(
      _screen(
        clock,
        _Branch(
          child: Builder(
            builder: (context) {
              builds++;
              return _rows(8);
            },
          ),
        ),
      ),
    );
    final branch = tester.renderObject<_Count>(find.byType(_Branch));
    final screen = tester.renderObject<RenderPartedScreen>(
      find.byType(PartedScreen),
    );
    expect(screen.drawnParts, hasLength(8));
    final before = (builds, branch.layouts, branch.paints);
    for (var i = 2; i <= 8; i++) {
      branch.transforms = 0;
      clock.value = i / 10;
      await tester.pump();
      expect(screen.drawnParts, hasLength(8));
      expect(branch.transforms, 1, reason: 'at frame $i');
      expect((builds, branch.layouts, branch.paints), before);
    }
  });

  testWidgets(
    'nested clips keep their own coordinates and opacity changes are live',
    (tester) async {
      final clock = AnimationController(vsync: tester, value: 0.1);
      final opacity = AnimationController(vsync: tester, value: 0.5);
      addTearDown(clock.dispose);
      addTearDown(opacity.dispose);
      // Each clip cuts one row in its own coordinates. Only the rows
      // that remain are doubled and then moved by (10, 20).
      Widget upOne(Widget child) => ClipRect(
        child: Transform.translate(offset: const Offset(0, -40), child: child),
      );
      await tester.pumpWidget(
        _screen(
          clock,
          Transform.translate(
            offset: const Offset(10, 20),
            child: Transform.scale(
              scale: 2,
              alignment: Alignment.topLeft,
              child: FadeTransition(
                opacity: opacity,
                child: upOne(upOne(_rows(4))),
              ),
            ),
          ),
        ),
      );
      final screen = tester.renderObject<RenderPartedScreen>(
        find.byType(PartedScreen),
      );
      for (final t in [0.25, 0.5, 0.75]) {
        opacity.value = t;
        clock.value = t;
        await tester.pump();
        expect(screen.drawnParts, [
          (2, const Rect.fromLTWH(10, 20, 320, 80), t),
          (3, const Rect.fromLTWH(10, 100, 320, 80), t),
        ]);
      }
    },
  );
}
