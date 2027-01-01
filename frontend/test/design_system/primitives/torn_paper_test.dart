import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/press_paint.dart';
import 'package:midnight_village/design_system/primitives/deckle.dart';
import 'package:midnight_village/design_system/primitives/torn_paper.dart';
import 'package:midnight_village/design_system/skin/elevation.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../helpers/amber_rule.dart';
import '../../helpers/contract/server_json.dart' show serverMyTable;
import '../../helpers/frame_pixels.dart';
import '../../helpers/shell_setup.dart';
import 'paper_rules_test.dart' show paperScreens;

// Torn paper is drawn once and shown again from that drawing (`TornPaper`).
// These tests hold what that may not cost: not a pixel (every paper screen,
// two phone widths, two text sizes, kept against drawn call by call), and no
// memory past the screen that drew it.

const _shadows = [
  BoxShadow(color: Color(0xFF1B1626), offset: Offset(1, 4)),
  BoxShadow(color: Color(0x801B1626), offset: Offset(2, 6), blurRadius: 3),
];
const _edge = BorderSide(color: Color(0xFF6E5F4A), width: 1.2);
const _rest = TornPaper(
  color: Color(0xFFE9DFC8),
  shadows: _shadows,
  shape: DeckleBorder(seed: 5, grain: true, side: _edge),
);
const _down = TornPaper(
  color: Color(0xFFE9DFC8),
  shape: DeckleBorder(seed: 5, grain: true, side: _edge),
);

const _piece = ValueKey('piece');

Widget _box(TornPaper paper) => Center(
  child: DecoratedBox(
    key: _piece,
    decoration: paper,
    child: const SizedBox(width: 120, height: 44),
  ),
);

Widget _pressBox(TornPaper paper) => Center(
  child: PressDecoration(
    key: _piece,
    press: const AlwaysStoppedAnimation(0),
    rest: paper,
    down: _down,
    child: const SizedBox(width: 120, height: 44),
  ),
);

extension on TornPaper {
  TornPaper but({
    Color? color,
    DeckleBorder? shape,
    List<BoxShadow>? shadows,
  }) => TornPaper(
    color: color ?? this.color,
    shape: shape ?? this.shape as DeckleBorder,
    shadows: shadows ?? this.shadows,
  );
}

void _paintAllAgain(WidgetTester tester) {
  void visit(RenderObject o) {
    o.markNeedsPaint();
    o.visitChildren(visit);
  }

  tester.binding.renderViews.forEach(visit);
}

/// The frame as it is now, all of it painted again, no time passing.
Future<FramePixels> _again(WidgetTester tester, {required bool kept}) async {
  TornPaper.keeps = kept;
  _paintAllAgain(tester);
  await tester.pump();
  return FramePixels.of(tester);
}

void main() {
  tearDown(() => TornPaper.keeps = true);

  test('a paper and all six layers of its shadow share a single cut', () {
    final shadows = PaperShadow.of(const Offset(1.25, 6), _edge.color);
    expect(shadows, hasLength(6));
    final painter = _rest.but(shadows: shadows).createBoxPainter();
    addTearDown(painter.dispose);
    final recorder = ui.PictureRecorder();
    addTearDown(() => recorder.endRecording().dispose());
    DeckleBorder.forget();
    final before = DeckleBorder.tornCount;
    painter.paint(
      Canvas(recorder),
      const Offset(9.25, 13.5),
      const ImageConfiguration(size: Size(210, 56)),
    );
    expect(DeckleBorder.tornCount - before, 1);
  });

  group('the kept drawing is the drawing, pixel for pixel', () {
    for (final entry in paperScreens.entries) {
      testWidgets(entry.key, (tester) async {
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        await entry.value(tester);
        for (final (width, ratio) in [(360.0, 3.0), (411.0, 2.625)]) {
          for (final text in [1.0, 1.6]) {
            tester.view
              ..devicePixelRatio = ratio
              ..physicalSize = Size(width, 800) * ratio;
            tester.platformDispatcher.textScaleFactorTestValue = text;
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 900));
            while (tester.takeException() != null) {}

            // The new width moved the pieces: drawn straight, then kept,
            // then only shown.
            await _again(tester, kept: true);
            await _again(tester, kept: true);
            final drawn = TornPaper.drawnCount;
            final now = await _again(tester, kept: true);
            expect(TornPaper.drawnCount, drawn, reason: 'nothing drawn again');
            expect(TornPaper.kept, isNotEmpty);
            final was = await _again(tester, kept: false);
            expect(TornPaper.drawnCount, greaterThan(drawn));
            expect(
              now.differFrom(was),
              0,
              reason: '$width wide, text $text: pixels moved',
            );
          }
        }
      });
    }

    testWidgets('the check sees one shade of difference', (tester) async {
      Future<FramePixels> of(int alpha) async {
        await tester.pumpWidget(
          Center(
            child: DecoratedBox(
              decoration: TornPaper(
                color: Color.fromARGB(alpha, 233, 223, 200),
                shape: const DeckleBorder(seed: 5),
              ),
              child: const SizedBox(width: 90, height: 40),
            ),
          ),
        );
        return FramePixels.of(tester);
      }

      expect((await of(255)).differFrom(await of(254)), greaterThan(1000));
    });
  });

  group('a drawing is let go', () {
    for (final entry in paperScreens.entries) {
      testWidgets('when its screen leaves: ${entry.key}', (tester) async {
        expect(TornPaper.kept, isEmpty);
        await entry.value(tester);
        final held = {...TornPaper.kept};
        expect(held, isNotEmpty);
        // One for each piece on screen, two for one a finger presses.
        final boxes = tester.allElements.where(
          (e) => e.widget is DecoratedBox || e.widget is PressDecoration,
        );
        expect(held.length, lessThanOrEqualTo(2 * boxes.length));
        final bytes = held.fold(0, (sum, p) => sum + p.approximateBytesUsed);
        expect(bytes, lessThan(_mostBytes));

        await tester.pumpWidget(const SizedBox());
        expect(TornPaper.kept, isEmpty);
        expect(held.every((p) => p.debugDisposed), isTrue);
      });
    }

    testWidgets('game after game: the table\'s when the deal comes, the '
        'game\'s when the table is back', (tester) async {
      tester.view
        ..physicalSize = const Size(411, 890)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await ShellSetup.pump(tester, recordedMe('me_look_stage'));
      await s.settle(tester);
      final code = s.me['lobby_code'] as String;
      final most = <int>[];
      // Until the change of screen is over and [screen] is off the tree.
      Future<void> gone(Type screen) async {
        final left = find.byType(screen, skipOffstage: false);
        for (var i = 0; i < 100; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (i > 10 && left.evaluate().isEmpty) return;
        }
      }

      for (var game = 0; game < 4; game++) {
        final played = {...TornPaper.kept};
        expect(played, isNotEmpty);
        s.answerLobby(code);
        s.answerTable(
          serverMyTable(
            code: code,
            isHost: true,
            gameId: s.gameId,
            phase: 'results',
          ),
        );
        s.resume();
        await gone(YourCardScreen);
        expect(find.byType(AtTableScreen), findsOneWidget);
        expect(TornPaper.kept.intersection(played), isEmpty);

        final table = {...TornPaper.kept};
        expect(table, isNotEmpty);
        most.add(table.length);
        s
          ..answerMe(recordedMe('me_look_stage'))
          ..resume();
        await gone(AtTableScreen);
        expect(find.byType(YourCardScreen), findsOneWidget);
        expect(TornPaper.kept.intersection(table), isEmpty);
      }
      expect(most.toSet(), hasLength(1), reason: 'held per game: $most');
      await s.close(tester);
      expect(TornPaper.kept, isEmpty);
    });

    testWidgets('when its piece changes', (tester) async {
      Widget piece(Color color) => Center(
        child: DecoratedBox(
          decoration: TornPaper(
            color: color,
            shape: const DeckleBorder(seed: 5),
          ),
          child: const SizedBox(width: 90, height: 40),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pumpWidget(piece(Color(0xFF000000 + i)));
        expect(TornPaper.kept, hasLength(1));
      }
    });
  });

  testWidgets('the amber rule sees an amber piece already kept', (
    tester,
  ) async {
    await tester.pumpWidget(
      Center(
        child: DecoratedBox(
          decoration: TornPaper(
            color: skinAmbers.first,
            shape: const DeckleBorder(seed: 5),
          ),
          child: const SizedBox(width: 90, height: 40),
        ),
      ),
    );
    expect(TornPaper.kept, isNotEmpty);
    expect(amberPainted(skinAmbers), isNotEmpty);
  });

  group('a piece that changes where it lies shows the change', () {
    for (final (what, next) in [
      ('its colour', _rest.but(color: const Color(0xFF9FB4C8))),
      ('its shape', _rest.but(shape: const DeckleBorder(seed: 9, side: _edge))),
      ('its shadow', _rest.but(shadows: [_shadows.last])),
    ]) {
      for (final (where, box) in [
        ('a box', _box),
        ('a pressed box', _pressBox),
      ]) {
        testWidgets('$what, $where', (tester) async {
          await tester.pumpWidget(box(_rest));
          await _again(tester, kept: true);
          final before = await _again(tester, kept: true);
          final render = tester.renderObject(find.byKey(_piece));

          await tester.pumpWidget(box(next));
          // A pressed box moves to its new paper over a few frames.
          for (var frame = 0; frame < 12; frame++) {
            final now = await FramePixels.of(tester);
            final drawn = await _again(tester, kept: false);
            expect(now.differFrom(drawn), 0, reason: 'frame $frame');
            TornPaper.keeps = true;
            _paintAllAgain(tester);
            await tester.pump(const Duration(milliseconds: 16));
          }
          await tester.pumpAndSettle();
          final shown = await _again(tester, kept: true);
          final drawn = await _again(tester, kept: false);
          expect(tester.renderObject(find.byKey(_piece)), same(render));
          expect(shown.differFrom(drawn), 0, reason: 'at rest');
          expect(before.differFrom(drawn), greaterThan(0));
        });
      }
    }
  });

  testWidgets('a press keeps its two ends and nothing between', (tester) async {
    final press = AnimationController(vsync: const TestVSync());
    addTearDown(press.dispose);
    await tester.pumpWidget(
      Center(
        child: PressDecoration(
          press: press,
          rest: _rest,
          down: _down,
          child: const SizedBox(width: 120, height: 44),
        ),
      ),
    );
    expect(TornPaper.kept, hasLength(1));
    for (var i = 1; i < 20; i++) {
      press.value = i / 20;
      await tester.pump();
      expect(TornPaper.kept, hasLength(1), reason: 'at ${press.value}');
    }
    press.value = 1;
    await tester.pump();
    expect(TornPaper.kept, hasLength(2));
    final drawn = TornPaper.drawnCount;
    for (final end in [0.0, 1.0, 0.0]) {
      press.value = end;
      await tester.pump();
    }
    expect(TornPaper.drawnCount, drawn, reason: 'both ends are kept');
  });

  test('a piece on its way is drawn straight and keeps nothing until it '
      'holds still', () {
    final painter = _rest.createBoxPainter(() {});
    addTearDown(painter.dispose);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    addTearDown(() => recorder.endRecording().dispose());
    void at(double y) => painter.paint(
      canvas,
      Offset(0, y),
      const ImageConfiguration(size: Size(120, 44)),
    );

    at(0);
    expect(TornPaper.kept, hasLength(1));
    for (var y = 1; y < 30; y++) {
      at(y.toDouble());
      expect(TornPaper.kept, isEmpty);
    }
    at(29);
    expect(TornPaper.kept, hasLength(1));
    final drawn = TornPaper.drawnCount;
    at(29);
    expect(TornPaper.drawnCount, drawn);
  });
}

/// More than any paper screen's drawings hold together (measured 2026-12: at
/// most 303 KB, 77 pieces, the deck page with a card's sheet open).
const _mostBytes = 1024 * 1024;
