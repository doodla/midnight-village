import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/ambient.dart';
import 'package:midnight_village/design_system/feel/paint_moved.dart';
import 'package:midnight_village/design_system/layout/space.dart' show Motion;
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

const _by = Offset(3, -8);
const _grow = 0.06;

Widget _moved(Animation<double> at) =>
    PaintMoved(at: at, by: _by, grow: _grow, child: _piece);

Future<List<int>> _pixels(WidgetTester tester) async =>
    (await FramePixels.of(tester)).all.toList();

/// The frame a tree built for the first time shows with [_moved] at [share].
Future<List<int>> _fresh(WidgetTester tester, double share) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(_under(_moved(AlwaysStoppedAnimation(share))));
  final pixels = await _pixels(tester);
  await tester.pumpWidget(const SizedBox());
  return pixels;
}

/// How often a [RenderPaintMoved] is painted while [run] plays.
Future<int> _paints(Future<void> Function() run) async {
  var paints = 0;
  debugOnProfilePaint = (o) {
    if (o is RenderPaintMoved) paints++;
  };
  await run();
  debugOnProfilePaint = null;
  return paints;
}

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

  testWidgets('a tick draws what a tree built at that moment draws', (
    tester,
  ) async {
    const shares = [0.13, 0.5, 1.0, 0.5, 0.0, 0.87];
    final fresh = {
      for (final share in {...shares}) share: await _fresh(tester, share),
    };
    expect(listEquals(fresh[0.0], fresh[0.5]), isFalse);
    final at = _Heard();
    addTearDown(at.dispose);
    await tester.pumpWidget(_under(_moved(at)));
    for (final share in shares) {
      at.value = share;
      await tester.pump();
      expect(
        listEquals(await _pixels(tester), fresh[share]),
        isTrue,
        reason: 'at $share',
      );
    }
  });

  testWidgets(
    'another animation in the middle of a run is the one it follows',
    (tester) async {
      final fresh = {
        for (final share in [0.2, 0.7, 0.9]) share: await _fresh(tester, share),
      };
      final (first, second) = (_Heard(), _Heard());
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      Future<void> shows(double share, String when) async => expect(
        listEquals(await _pixels(tester), fresh[share]),
        isTrue,
        reason: when,
      );

      first.value = 0.5;
      second.value = 0.2;
      await tester.pumpWidget(_under(_moved(first)));
      await tester.pumpWidget(_under(_moved(second)));
      await shows(0.2, 'the second, from the frame it is given');
      expect((first.listeners, second.listeners), (0, 1));

      second.value = 0.7;
      await tester.pump();
      await shows(0.7, 'a tick of the second');

      first.value = 0.9;
      await tester.pumpWidget(_under(_moved(first)));
      await shows(0.9, 'the first again, moved in the meantime');
      expect((first.listeners, second.listeners), (1, 0));
    },
  );

  testWidgets('taken off the tree and put back, it is drawn where it is now', (
    tester,
  ) async {
    final fresh = {
      for (final share in [0.3, 0.8]) share: await _fresh(tester, share),
    };
    final at = _Heard();
    addTearDown(at.dispose);
    final kept = GlobalKey();
    await tester.pumpWidget(
      _under(RepaintBoundary(key: kept, child: _moved(at))),
    );
    final layer = tester.renderObject<RenderRepaintBoundary>(find.byKey(kept));
    final above = layer.parent! as RenderRepaintBoundary;

    above.child = null;
    expect(at.listeners, 0);
    at.value = 0.8;
    above.child = layer;
    expect(at.listeners, 1);
    await tester.pump();
    expect(
      listEquals(await _pixels(tester), fresh[0.8]),
      isTrue,
      reason: 'its kept layer is from before it moved',
    );

    at.value = 0.3;
    await tester.pump();
    expect(listEquals(await _pixels(tester), fresh[0.3]), isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(at.listeners, 0);
  });

  testWidgets('a finger that ends a breath leaves it drawn at rest', (
    tester,
  ) async {
    final rest = await _fresh(tester, 0);
    final cue = AmbientCue();
    addTearDown(cue.dispose);
    const leg = Duration(milliseconds: 400);
    await tester.pumpWidget(
      _under(
        Ambient(
          id: 'breath',
          still: 0,
          period: leg,
          cue: cue,
          builder: (context, breath, child) => _moved(breath),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(leg ~/ 2);
    expect(listEquals(await _pixels(tester), rest), isFalse);

    final finger = await tester.startGesture(const Offset(5, 5));
    await tester.pump();
    expect(listEquals(await _pixels(tester), rest), isTrue);
    await finger.up();
    await tester.pump(Motion.settle);
    await tester.pump(leg ~/ 2);
    expect(listEquals(await _pixels(tester), rest), isTrue);
  });

  testWidgets('a card waiting its turn in the wave is not painted', (
    tester,
  ) async {
    const index = 3;
    await tester.pumpWidget(
      _under(
        const CueWave(
          play: true,
          index: index,
          distance: CueWave.boardLift,
          child: _Target(),
        ),
      ),
    );
    await tester.pump();
    const frame = Duration(milliseconds: 15);
    final waiting = CueWave.stagger * index;
    expect(
      await _paints(() async {
        for (var t = frame; t < waiting; t += frame) {
          await tester.pump(frame);
        }
      }),
      0,
    );
    expect(
      await _paints(() async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(frame);
        }
      }),
      greaterThan(2),
      reason: 'its turn',
    );
    await tester.pump(CueWave.each);
  });

  testWidgets('a screen reader finds a card at rest after the wave, though it '
      'was rebuilt while lifted', (tester) async {
    Widget card(String name, {required bool play}) => _under(
      CueWave(
        play: play,
        index: 0,
        distance: CueWave.boardLift,
        child: Semantics(container: true, label: name, child: const _Target()),
      ),
    );
    Rect found(String name) {
      SemanticsNode? node = tester.getSemantics(find.bySemanticsLabel(name));
      var rect = node.rect;
      while (node != null) {
        if (node.transform case final to?) {
          rect = MatrixUtils.transformRect(to, rect);
        }
        node = node.parent;
      }
      return rect;
    }

    await tester.pumpWidget(card('Ana', play: false));
    final rest = found('Ana');
    await tester.pumpWidget(card('Ana', play: true));
    await tester.pump();
    await tester.pump(CueWave.each ~/ 2);
    await tester.pumpWidget(card('Ben', play: true));
    expect(found('Ben').top, lessThan(rest.top), reason: 'it is lifted');
    await tester.pump(CueWave.each);
    await tester.pump();
    expect(found('Ben'), rest);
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

    // Once as it is built, then once a tick.
    var round = -1;
    expect(
      await _paints(() async {
        round = await outside(PaintMoved(at: at, grow: 1, child: _piece));
      }),
      1 + 10,
    );
    expect(round, 0);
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

/// A controller that counts who listens to it.
class _Heard extends AnimationController {
  _Heard() : super(vsync: const TestVSync());

  int listeners = 0;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    listeners++;
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    listeners--;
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
