import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/ambient.dart';
import 'package:midnight_village/design_system/feel/paint_moved.dart';
import 'package:midnight_village/design_system/teach/cue_wave.dart';

import '../../helpers/frame_pixels.dart';
import '../primitives/paper_rules_test.dart' show paperScreens;

// `PaintMoved` draws what a `ScaleTransition` and a `Transform.translate`
// draw, and costs what neither does: under a `LayoutBuilder` it builds and
// lays out nothing, so the paper round it is not painted again.

const _ink = Color(0xFFE0B050);

Widget _under(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: LayoutBuilder(
      builder: (context, _) => RepaintBoundary(child: child),
    ),
  ),
);

const _piece = RepaintBoundary(
  child: DecoratedBox(
    decoration: BoxDecoration(
      color: _ink,
      borderRadius: BorderRadius.all(Radius.circular(17)),
    ),
    child: SizedBox(width: 91, height: 53),
  ),
);

void main() {
  testWidgets('it draws what a scale and a slide draw, pixel for pixel', (
    tester,
  ) async {
    final at = AnimationController(vsync: const TestVSync());
    addTearDown(at.dispose);
    const slide = Offset(3, -8);
    for (final value in [0.0, 0.13, 0.5, 0.87, 1.0]) {
      at.value = value;
      for (final (ours, theirs) in [
        (
          PaintMoved(at: at, grow: 0.06, child: _piece),
          ScaleTransition(
            scale: at.drive(Tween(begin: 1, end: 1.06)),
            child: _piece,
          ),
        ),
        (
          PaintMoved(at: at, by: slide, child: _piece),
          Transform.translate(offset: slide * value, child: _piece),
        ),
      ]) {
        await tester.pumpWidget(_under(theirs));
        final was = await FramePixels.of(tester);
        await tester.pumpWidget(_under(ours));
        final now = await FramePixels.of(tester);
        expect(
          listEquals(now.all.toList(), was.all.toList()),
          isTrue,
          reason: '${theirs.runtimeType} $value',
        );
      }
    }
  });

  testWidgets('a tick paints it and nothing round it', (tester) async {
    final at = AnimationController(vsync: const TestVSync());
    addTearDown(at.dispose);
    Future<int> outside(Widget moving) async {
      var painted = 0;
      at.value = 0;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: CustomPaint(
            painter: _Counted(() => painted++),
            child: _under(moving),
          ),
        ),
      );
      painted = 0;
      for (var i = 1; i <= 10; i++) {
        at.value = i / 10;
        await tester.pump();
      }
      return painted;
    }

    expect(await outside(PaintMoved(at: at, grow: 1, child: _piece)), 0);
    expect(
      await outside(ScaleTransition(scale: at, child: _piece)),
      10,
      reason: 'what it is there for',
    );
  });

  testWidgets('it is placed where it is drawn', (tester) async {
    await tester.pumpWidget(
      _under(
        const PaintMoved(
          at: AlwaysStoppedAnimation(0.5),
          by: Offset(0, 10),
          grow: 1,
          child: _piece,
        ),
      ),
    );
    final rest = tester.getRect(find.byType(PaintMoved));
    final drawn = tester.getRect(find.byType(DecoratedBox));
    expect(drawn.size, rest.size * 1.5);
    expect(drawn.center, rest.center + const Offset(0, 5));
  });

  testWidgets('it is hit exactly where a scale and a slide are hit', (
    tester,
  ) async {
    /// Where on the piece each touch of a grid over and round it lands.
    Future<Map<Offset, Offset?>> hits(Widget Function(Widget) moving) async {
      await tester.pumpWidget(
        _under(moving(const RepaintBoundary(child: _Target()))),
      );
      final target = tester.renderObject(find.byType(_Target));
      final rest = tester.getRect(find.byType(LayoutBuilder)).inflate(15);
      return {
        for (var x = rest.left; x <= rest.right; x += 2)
          for (var y = rest.top; y <= rest.bottom; y += 2)
            Offset(x, y): [
              for (final hit in tester.hitTestOnBinding(Offset(x, y)).path)
                if (hit is BoxHitTestEntry && hit.target == target)
                  hit.localPosition,
            ].firstOrNull,
      };
    }

    final still = await hits((child) => child);
    for (final share in [0.0, 0.5, 1.0]) {
      final at = AlwaysStoppedAnimation(share);
      final slid = await hits(
        (child) =>
            Transform.translate(offset: Offset(0, -8 * share), child: child),
      );
      expect(
        await hits(
          (child) => PaintMoved(at: at, by: const Offset(0, -8), child: child),
        ),
        slid,
      );
      final grown = await hits(
        (child) => ScaleTransition(
          scale: at.drive(Tween(begin: 1, end: 1.06)),
          child: child,
        ),
      );
      expect(
        await hits((child) => PaintMoved(at: at, grow: 0.06, child: child)),
        grown,
      );
      if (share > 0) {
        expect(slid, isNot(still));
        expect(grown, isNot(still));
      }
    }
  });

  testWidgets('a card the teaching wave has lifted is hit where it is drawn', (
    tester,
  ) async {
    await tester.pumpWidget(
      _under(
        const CueWave(
          play: true,
          index: 0,
          distance: CueWave.boardLift,
          child: _Target(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(CueWave.each ~/ 2);
    final target = tester.renderObject(find.byType(_Target));
    bool hit(Offset at) =>
        tester.hitTestOnBinding(at).path.any((e) => e.target == target);
    final rest = tester.getRect(find.byType(CueWave));
    final drawn = tester.getRect(find.byType(_Target));
    expect(drawn.top, closeTo(rest.top - CueWave.boardLift, 0.01));
    expect(hit(drawn.bottomCenter - const Offset(0, 1)), isTrue);
    expect(hit(drawn.bottomCenter + const Offset(0, 1)), isFalse);
  });

  for (final entry in paperScreens.entries) {
    testWidgets('no loop rebuilds a thing as it ticks: ${entry.key}', (
      tester,
    ) async {
      await entry.value(tester);
      final rebuilt = <String>{};
      debugOnRebuildDirtyWidget = (element, _) {
        element.visitAncestorElements((above) {
          if (above.widget is! Ambient) return true;
          rebuilt.add('${element.widget.runtimeType}');
          return false;
        });
      };
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 17));
      }
      debugOnRebuildDirtyWidget = null;
      expect(rebuilt, isEmpty);
    });
  }
}

class _Target extends StatelessWidget {
  const _Target();

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(color: _ink, child: SizedBox(width: 91, height: 53));
}

class _Counted extends CustomPainter {
  _Counted(this.painted);

  final VoidCallback painted;

  @override
  void paint(Canvas canvas, Size size) => painted();

  @override
  bool shouldRepaint(_Counted old) => false;
}
