import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/glide.dart';
import 'package:midnight_village/design_system/layout/space.dart';

import '../../helpers/finger.dart';

/// Two boxes that glide, under a gap whose height the table changes; [across]
/// puts them side by side, under another parent.
class _Page extends StatelessWidget {
  const _Page({
    this.gap = 0,
    this.tall = 100,
    this.across = false,
    this.still = false,
    this.width = 400,
    this.names = const ['a', 'b'],
    this.onTap,
  });

  final double gap, tall, width;
  final bool across, still;
  final List<String> names;
  final ValueChanged<String>? onTap;

  @override
  Widget build(BuildContext context) {
    final boxes = [
      for (final name in names)
        Glide(
          id: name,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap?.call(name),
            child: SizedBox(
              width: across ? 50 : 100,
              height: across ? 50 : tall,
              child: CustomPaint(painter: _Spot(name)),
            ),
          ),
        ),
    ];
    return MediaQuery(
      data: MediaQueryData(disableAnimations: still),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: SingleChildScrollView(
              child: GlideGround(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(height: gap),
                    if (across) Row(children: boxes) else ...boxes,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Notes where the box named [name] is drawn.
class _Spot extends CustomPainter {
  _Spot(this.name);

  final String name;

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawRect(Offset.zero & size, Paint());

  @override
  bool shouldRepaint(_Spot old) => false;
}

/// Where each box is on the glass, read from the layers (the paint, not the
/// layout).
Rect _drawn(WidgetTester tester, String name) {
  final glide = tester.renderObject(
    find.byWidgetPredicate((w) => w is Glide && w.id == name),
  );
  final inside = tester.renderObject<RenderBox>(
    find.descendant(
      of: find.byWidgetPredicate((w) => w is Glide && w.id == name),
      matching: find.byType(RepaintBoundary),
    ),
  );
  // ignore: invalid_use_of_protected_member
  final picture = inside.debugLayer!;
  final to = Matrix4.identity();
  final chain = <ContainerLayer>[];
  // ignore: invalid_use_of_protected_member
  final root = glide.debugLayer!;
  for (
    ContainerLayer? layer = picture;
    layer != null && layer != root;
    layer = layer.parent
  ) {
    chain.add(layer);
  }
  for (final layer in chain.reversed) {
    layer.applyTransform(layer.firstChild, to);
  }
  final place = (glide as RenderBox).getTransformTo(null)..multiply(to);
  return MatrixUtils.transformRect(place, Offset.zero & inside.size);
}

void main() {
  testWidgets('pushed down, it leaves from where it was and lands in one '
      'settle', (tester) async {
    await tester.pumpWidget(const _Page());
    await tester.pumpWidget(const _Page(gap: 90));
    expect(_drawn(tester, 'a').top, 0, reason: 'no jump in the first frame');
    var last = 0.0;
    for (var t = 0; t < Motion.settle.inMilliseconds; t += 20) {
      await tester.pump(const Duration(milliseconds: 20));
      final top = _drawn(tester, 'a').top;
      expect(top, inInclusiveRange(last, 90.0));
      last = top;
    }
    await tester.pump(const Duration(milliseconds: 20));
    expect(_drawn(tester, 'a').top, 90);
    expect(tester.hasRunningAnimations, isFalse);
  });

  for (final tall in [160.0, 40.0]) {
    testWidgets('it is $tall high at once: no jump in the first frame, and on '
        'from where its top is', (tester) async {
      await tester.pumpWidget(const _Page());
      await tester.pumpWidget(_Page(gap: 90, tall: tall));
      expect(_drawn(tester, 'a').topLeft, Offset.zero);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final at = _drawn(tester, 'a').top;
      await tester.pumpWidget(const _Page());
      expect(_drawn(tester, 'a').top, closeTo(at, 0.01));
      await tester.pumpAndSettle();
      expect(_drawn(tester, 'a').top, 0);
    });
  }

  testWidgets('motion turned off on its way: it is drawn in its place', (
    tester,
  ) async {
    await tester.pumpWidget(const _Page());
    await tester.pumpWidget(const _Page(gap: 90));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pumpWidget(const _Page(gap: 90.2, still: true));
    expect(_drawn(tester, 'a').top, closeTo(90.2, 0.01));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('to another row and another size: the same thing goes, at one '
      'even size', (tester) async {
    await tester.pumpWidget(const _Page());
    await tester.pumpWidget(const _Page(across: true));
    expect(_drawn(tester, 'b'), const Rect.fromLTWH(0, 100, 100, 100));
    await tester.pump(const Duration(milliseconds: 100));
    final half = _drawn(tester, 'b');
    expect(half.width, closeTo(half.height, 0.01));
    expect(half.width, allOf(greaterThan(50), lessThan(100)));
    await tester.pump(Motion.settle);
    expect(_drawn(tester, 'b'), const Rect.fromLTWH(50, 0, 50, 50));
  });

  testWidgets('changed again on its way: on from where it is drawn', (
    tester,
  ) async {
    await tester.pumpWidget(const _Page());
    await tester.pumpWidget(const _Page(gap: 90));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final at = _drawn(tester, 'a').top;
    expect(at, allOf(greaterThan(10), lessThan(80)));
    await tester.pumpWidget(const _Page());
    expect(_drawn(tester, 'a').top, closeTo(at, 0.01));
    await tester.pumpAndSettle();
    expect(_drawn(tester, 'a').top, 0);
  });

  testWidgets('a finger meets it where it is drawn, also on its way', (
    tester,
  ) async {
    final taps = <String>[];
    await tester.pumpWidget(_Page(onTap: taps.add));
    await tester.pumpWidget(_Page(gap: 90, onTap: taps.add));
    await tester.pump();
    await pressAtLikeAFinger(
      tester,
      const Offset(50, 30),
    ); // the gap by now; a is seen
    expect(taps, ['a']);
    await tester.pumpAndSettle();
    await pressAtLikeAFinger(tester, const Offset(50, 30));
    expect(taps, ['a']);
    await pressAtLikeAFinger(tester, const Offset(50, 120));
    expect(taps, ['a', 'a']);
  });

  testWidgets('one just come stands in its place; the others go', (
    tester,
  ) async {
    await tester.pumpWidget(const _Page(names: ['b']));
    await tester.pumpWidget(const _Page());
    expect(_drawn(tester, 'a').top, 0);
    expect(_drawn(tester, 'b').top, 0);
    await tester.pumpAndSettle();
    expect(_drawn(tester, 'b').top, 100);
  });

  testWidgets('a finger down on one while another comes above it: its tap '
      'still lands', (tester) async {
    final taps = <String>[];
    await tester.pumpWidget(_Page(names: const ['b'], onTap: taps.add));
    final finger = await tester.startGesture(const Offset(50, 50));
    await tester.pumpWidget(_Page(onTap: taps.add));
    await finger.up();
    await tester.pumpAndSettle();
    expect(taps, ['b']);
  });

  testWidgets('one just come shows only in the room already made, also when '
      'they are changed again', (tester) async {
    // What of 'a' is seen: its height, from its top.
    double seen() {
      final box = tester.renderObject(
        find.byWidgetPredicate((w) => w is Glide && w.id == 'a'),
      );
      // ignore: invalid_use_of_protected_member
      final first = box.debugLayer!.firstChild;
      return first is ClipRectLayer ? first.clipRect!.height : 100;
    }

    await tester.pumpWidget(const _Page(names: ['b']));
    await tester.pumpWidget(const _Page());
    expect(seen(), 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(seen(), allOf(greaterThan(5), lessThan(95)));
    expect(seen(), closeTo(_drawn(tester, 'b').top, 0.01));
    await tester.pumpWidget(const _Page(names: ['a', 'b', 'c']));
    expect(seen(), closeTo(_drawn(tester, 'b').top, 0.01));
    await tester.pumpWidget(const _Page(names: ['a', 'b', 'c'], tall: 120));
    expect(seen(), lessThan(100), reason: 'still new, on the second change');
    await tester.pumpAndSettle();
    expect(seen(), 100);
  });

  for (final (what, page) in [
    ('reduced motion', const _Page(gap: 90, still: true)),
    ('another width', const _Page(gap: 90, width: 300)),
  ]) {
    testWidgets('$what: in its new place at once', (tester) async {
      await tester.pumpWidget(_Page(still: page.still));
      await tester.pumpWidget(page);
      expect(_drawn(tester, 'a').top, 90);
      expect(tester.hasRunningAnimations, isFalse);
    });
  }

  testWidgets('a scroll is no move, also on the way', (tester) async {
    const tall = _Page(names: ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']);
    await tester.pumpWidget(tall);
    await tester.drag(find.byType(Scrollable), const Offset(0, -60));
    await tester.pumpAndSettle();
    final at = _drawn(tester, 'b').top;
    expect(at, lessThan(100));
    await tester.pumpWidget(
      const _Page(gap: 40, names: ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']),
    );
    expect(_drawn(tester, 'b').top, closeTo(at, 0.01));
    await tester.pumpAndSettle();
    expect(_drawn(tester, 'b').top, closeTo(at + 40, 0.01));
  });
}
