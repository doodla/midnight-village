import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/press_paint.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/deckle.dart';
import 'package:midnight_village/design_system/teach/hold_cue.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../../helpers/contract/server_json.dart' show serverMyTable;
import '../../../helpers/frame_pixels.dart';
import '../../../helpers/shell_setup.dart';

// What the deal costs to draw (02 to 04, then the hold ring's three breaths
// on the card): a frame paints what moves and nothing else, and what is kept
// from frame to frame is what drawing it all again would show.

const _frame = Duration(milliseconds: 16);

Future<void> _dealt(WidgetTester tester, {double textScale = 1}) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_look_stage'),
    textScale: textScale,
  );
  await s.settle(tester);
  final code = s.me['lobby_code'] as String;
  s.answerLobby(code);
  s.answerTable(
    serverMyTable(code: code, isHost: true, gameId: s.gameId, phase: 'results'),
  );
  s.resume();
  await s.settle(tester);
  await s.settle(tester);
  expect(find.byType(AtTableScreen), findsOneWidget);
  await _loadPictures(tester);
  s
    ..answerMe(recordedMe('me_look_stage'))
    ..resume();
}

/// The torn paper on 04.
Iterable<RenderObject> _paper(WidgetTester tester) => [
  for (final e
      in find
          .descendant(
            of: find.byType(YourCardScreen),
            matching: find.byWidgetPredicate(
              (w) => switch (w) {
                DecoratedBox(decoration: ShapeDecoration(:final shape)) ||
                PressDecoration(
                  rest: ShapeDecoration(:final shape),
                ) => shape is DeckleBorder,
                _ => false,
              },
            ),
          )
          .evaluate())
    e.renderObject!,
];

/// Lets every picture being decoded land, and those asked for after it, so
/// none lands between two readings. The test clock does not move.
Future<void> _loadPictures(WidgetTester tester) async {
  for (var i = 0, idle = 0; i < 400 && idle < 4; i++) {
    idle = imageCache.pendingImageCount == 0 ? idle + 1 : 0;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
}

void _paintAllAgain(WidgetTester tester) {
  void visit(RenderObject o) {
    o.markNeedsPaint();
    o.visitChildren(visit);
  }

  tester.binding.renderViews.forEach(visit);
}

void main() {
  testWidgets('while the ring breathes, a frame paints the ring and none of '
      "the card's paper", (tester) async {
    tester.view
      ..physicalSize = const Size(411, 890)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _dealt(tester);
    for (var t = Duration.zero; t < Motion.nightfall * 1.5; t += _frame) {
      await tester.pump(_frame);
    }
    expect(find.byType(AtTableScreen, skipOffstage: false), findsNothing);
    final paper = _paper(tester);
    expect(paper.length, greaterThan(3));
    final ring = tester.renderObject(
      find
          .descendant(
            of: find.byType(HoldCue),
            matching: find.byType(RepaintBoundary),
          )
          .at(1),
    );

    final painted = <RenderObject, int>{};
    debugOnProfilePaint = (o) =>
        painted.update(o, (n) => n + 1, ifAbsent: () => 1);
    const frames = 40;
    for (var i = 0; i < frames; i++) {
      await tester.pump(_frame);
    }
    debugOnProfilePaint = null;
    expect(painted[ring], frames, reason: 'the disc, moved each frame');
    expect({for (final p in paper) painted[p] ?? 0}, {0});
    expect(
      painted.values.fold(0, (a, b) => a + b),
      lessThanOrEqualTo(3 * frames),
      reason: 'the ring, moved as one layer',
    );
  });

  for (final width in [360.0, 411.0]) {
    for (final text in [1.0, 1.6]) {
      testWidgets('every frame is what drawing it all again shows: '
          '$width wide, text $text', (tester) async {
        tester.view
          ..physicalSize = Size(width, 800)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await _dealt(tester, textScale: text);
        bool same(FramePixels a, FramePixels b) =>
            listEquals(a.all.toList(), b.all.toList());
        var moved = 0;
        FramePixels? last;
        for (var i = 0; i < 24; i++) {
          for (var f = 0; f < 15; f++) {
            await tester.pump(_frame);
          }
          await _loadPictures(tester);
          final kept = await FramePixels.of(tester);
          _paintAllAgain(tester);
          await tester.pump();
          final again = await FramePixels.of(tester);
          expect(same(kept, again), isTrue, reason: 'frame ${(i + 1) * 15}');
          if (last != null && !same(last, kept)) moved++;
          last = kept;
        }
        expect(moved, greaterThan(12), reason: 'the deal was playing');
        expect(find.byType(YourCardScreen), findsOneWidget);
      });
    }
  }
}
