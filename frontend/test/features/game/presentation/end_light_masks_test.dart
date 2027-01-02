import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/features/game/domain/end_board.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_reveal.dart';

import '../../../helpers/drawn_straight.dart';
import '../../../helpers/end_board_pump.dart';
import '../../../helpers/end_tables.dart';

// On the web a clip by a path that is not convex is a mask drawn on the
// processor, as large as the path, and sent again with nearly every frame.

/// Whether [path] is one outline that only ever turns one way, once round.
bool _convex(Path path) {
  final outlines = [
    for (final PathMetric m in path.computeMetrics())
      if (m.length > 0) m,
  ];
  if (outlines.length != 1) return outlines.isEmpty;
  const steps = 400;
  final outline = outlines.single;
  final angles = [
    for (var i = 0; i < steps; i++)
      outline.getTangentForOffset(outline.length * i / steps)!.vector.direction,
  ];
  var left = 0.0, right = 0.0;
  for (var i = 0; i < steps; i++) {
    var turn = angles[(i + 1) % steps] - angles[i];
    if (turn > math.pi) turn -= 2 * math.pi;
    if (turn < -math.pi) turn += 2 * math.pi;
    if (turn > 0) left += turn;
    if (turn < 0) right -= turn;
  }
  return math.min(left, right) < 0.01 && left + right < 2 * math.pi + 0.01;
}

/// A recording context that paints a coloured layer's contents in place.
class _Flat extends TestRecordingPaintingContext {
  _Flat(super.canvas);

  @override
  ColorFilterLayer pushColorFilter(
    Offset offset,
    ColorFilter colorFilter,
    PaintingContextCallback painter, {
    ColorFilterLayer? oldLayer,
  }) {
    painter(this, offset);
    return ColorFilterLayer();
  }
}

/// The clips by a path beyond convex and larger than [card], in the frame as
/// it stands.
List<String> _masks(WidgetTester tester, Size card) {
  final canvas = TestRecordingCanvas();
  final context = _Flat(canvas);
  final board = tester.renderObject(find.byType(EndBoardView));
  drawnStraight(() => board.paint(context, Offset.zero));
  context.dispose();
  return [
    for (final call in canvas.invocations)
      if (call.invocation case Invocation(
        memberName: #clipPath || #drawPath,
        positionalArguments: [final Path path, ...],
      ))
        if (path.getBounds() case final box
            when box.width * box.height > card.width * card.height * 1.5 &&
                !_convex(path))
          '${call.invocation.memberName} ${box.size}',
    ..._layers(tester, card),
  ];
}

/// The layers the light itself asks for that are larger than two cards.
List<String> _layers(WidgetTester tester, Size card) {
  final canvas = TestRecordingCanvas();
  for (final light in _lights(tester)) {
    light.painter!.paint(canvas, light.size);
  }
  return [
    for (final call in canvas.invocations)
      if (call.invocation case Invocation(
        memberName: #saveLayer,
        positionalArguments: [final Rect? box, ...],
      ))
        if (box == null ||
            box.width * box.height > card.width * card.height * 2)
          'a layer of ${box?.size}',
  ];
}

Iterable<CustomPaint> _lights(WidgetTester tester) => tester.widgetList(
  find.descendant(
    of: find.byType(BoardLight),
    matching: find.byType(CustomPaint),
  ),
);

EndBoardPlan _plan(WidgetTester tester) =>
    tester.widget<EndBoardWindow>(find.byType(EndBoardWindow)).plan;

void main() {
  test('a convex path is told from one that is not', () {
    final card = RRect.fromLTRBR(0, 0, 80, 120, const Radius.circular(4));
    final turned = (Path()..addRRect(card)).transform(
      Matrix4.rotationZ(0.1).storage,
    );
    expect(_convex(turned), isTrue);
    expect(_convex(Path()..addOval(card.outerRect)), isTrue);
    final board = Path()..addRect(const Rect.fromLTRB(-50, -50, 300, 300));
    expect(
      _convex(Path.combine(PathOperation.difference, board, turned)),
      isFalse,
    );
    final seal = Path()..addOval(const Rect.fromLTWH(60, -20, 40, 40));
    expect(_convex(Path.combine(PathOperation.union, turned, seal)), isFalse);
  });

  for (final (n, end) in [
    (5, TableEnd.villageWrong),
    (10, TableEnd.tie),
    (10, TableEnd.hunter),
    (10, TableEnd.nobody),
  ]) {
    testWidgets('$n players, ${end.name}: no mask larger than a card in any '
        'frame of the reveal, nor on the settled board', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final results = tableOf(n, seed: 1, end: end);
      // Read by a hanged player where there is one: the seal is on their card.
      await pumpEndBoardOn(tester, results);
      final hanged = {
        for (final c in _plan(tester).cards)
          if (c.hanged) c.id,
      };
      final viewer = GameOutcome.fromJson(
        results,
      ).seats.indexWhere((s) => hanged.contains(s.id));
      await tester.pumpWidget(const SizedBox());
      await pumpEndBoardOn(
        tester,
        results,
        viewer: math.max(0, viewer),
        reveal: true,
      );
      final plan = _plan(tester);
      expect(
        plan.cards.any((c) => c.hanged && c.sealRect != null),
        viewer >= 0,
      );
      final card = plan.cards
          .map((c) => c.lies.size)
          .reduce((a, b) => a.width * a.height > b.width * b.height ? a : b);
      final driver = tester
          .widget<EndRevealScope>(find.byType(EndRevealScope))
          .driver!;
      final total = driver.reveal!.total;
      final found = <String>{};
      for (var t = Duration.zero; t < total;) {
        found.addAll(_masks(tester, card));
        const step = Duration(milliseconds: 100);
        await tester.pump(step);
        t += step;
      }
      await tester.pump(const Duration(seconds: 1));
      found.addAll(_masks(tester, card));
      expect(found, isEmpty);
    });
  }

  testWidgets('the light is painted again only while a card takes over', (
    tester,
  ) async {
    await pumpEndBoardOn(
      tester,
      tableOf(10, seed: 1, end: TableEnd.tie),
      reveal: true,
    );
    final driver = tester
        .widget<EndRevealScope>(find.byType(EndRevealScope))
        .driver!;
    final painter = _lights(tester).first.painter!;
    var asked = 0, opened = 0, ticks = 0;
    void ask() => asked++;
    painter.addListener(ask);
    List<double> open() => [
      for (final id in driver.reveal!.dead) handOver(driver, id),
    ];
    var last = open();
    void tick() {
      ticks++;
      final now = open();
      if (!listEquals(now, last)) opened++;
      last = now;
    }

    driver.clock.addListener(tick);
    while (driver.clock.isAnimating) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    painter.removeListener(ask);
    driver.clock.removeListener(tick);
    expect(opened, greaterThan(4));
    expect(asked, opened);
    expect(asked, lessThan(ticks ~/ 4));
  });
}
