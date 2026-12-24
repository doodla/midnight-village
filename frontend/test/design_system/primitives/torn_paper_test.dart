import 'dart:math' as math;
import 'dart:typed_data';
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

/// One paper by its own drawing, or by the framework's.
Decoration _dressed(int seed, List<BoxShadow> shadows, {required bool plain}) {
  const color = Color(0xFFE9DFC8);
  final shape = DeckleBorder(seed: seed, grain: true, side: _edge);
  return plain
      ? ShapeDecoration(color: color, shadows: shadows, shape: shape)
      : TornPaper(color: color, shadows: shadows, shape: shape);
}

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

  group('its own drawing is a plain ShapeDecoration\'s, but for a shade at '
      'the edge', () {
    const ink = Color(0xFF1B1626);
    for (final lean in [-1.0, -0.45, 0.0, 0.2, 0.8]) {
      for (final (what, drop) in [
        ('pressed', 1.0),
        ('lying', 8.0),
        ('lifted', 18.0),
      ]) {
        testWidgets('$what, light at $lean', (tester) async {
          addTearDown(tester.view.reset);
          final shadows = Elevation([
            const HardShadow.edge(Offset(0, 3), Color(0xFF6E5F4A)),
            HardShadow.drop(Offset(0, drop), ink),
          ]).boxShadowsLeaning(lean);
          for (final ratio in [1.0, 2.0, 2.625, 3.0]) {
            tester.view
              ..devicePixelRatio = ratio
              ..physicalSize = const Size(320, 260) * ratio;
            Future<FramePixels> of({required bool plain}) async {
              final pieces = [
                for (final (seed, width, tilt) in [
                  (3, 130.0, 0.0),
                  (4, 211.3, -0.035),
                  (5, 64.5, 0.05),
                ])
                  Transform.rotate(
                    angle: tilt,
                    child: DecoratedBox(
                      decoration: _dressed(seed, shadows, plain: plain),
                      child: SizedBox(width: width, height: 44.4),
                    ),
                  ),
              ];
              await tester.pumpWidget(
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: ColoredBox(
                    color: const Color(0xFF9FB4C8),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: pieces,
                    ),
                  ),
                ),
              );
              return FramePixels.of(tester);
            }

            final plain = await of(plain: true);
            final own = await of(plain: false);
            final (many, most) = own.shadesFrom(plain);
            printOnFailure('$ratio: $many pixels, by $most at most');
            expect(most, lessThanOrEqualTo(_edgeShades), reason: '$ratio');
          }
        });
      }
    }
  });

  test('a turned shadow is whole: its parts leave no pixel out and paint none '
      'twice', () async {
    const see = Color(0x66FFFFFF);
    final random = math.Random(7);
    var wrong = 0;
    for (var i = 0; i < 1500; i++) {
      final rect =
          Offset(50 + random.nextDouble() * 5, 105 + random.nextDouble() * 5) &
          Size(100 + random.nextDouble() * 105, 44.4);
      final tilt = (random.nextDouble() - 0.5) * 0.12;
      final fall = Offset(
        (random.nextDouble() * 2 - 1) * 28.8,
        3 + random.nextDouble() * 33,
      );
      final shape = DeckleBorder(seed: i);
      final Offset(:dx, :dy) = rect.center;
      void turn(Canvas canvas) => canvas
        ..translate(dx, dy)
        ..rotate(tilt)
        ..translate(-dx, -dy);
      final whole = await _drawn((canvas) {
        turn(canvas);
        canvas
          ..drawPath(shape.getOuterPath(rect).shift(fall), Paint()..color = see)
          ..drawPath(shape.getOuterPath(rect), Paint());
      });
      final own = await _drawn((canvas) {
        turn(canvas);
        shape.paintPaper(canvas, rect, const Color(0xFF000000), [
          FlatShadow(color: see, offset: fall),
        ]);
      });
      for (var p = 0; p < own.length; p += 4) {
        // Half a layer: far more than two smoothings of one edge differ by.
        if ((own[p] - whole[p]).abs() > 50) wrong++;
      }
    }
    expect(wrong, 0);
  });

  test('a size between two numbers of tears keeps the shadow it had', () async {
    // Seven nibbles and a half: where the piece lies decides how the sum of
    // its shadow's height rounds, so the shadow may have another number.
    const size = Size(120, 45);
    const drops = [Offset(1, 4), Offset(-3, 9.6)];
    int tears(Rect rect) => (rect.height / 6).round();
    var found = 0;
    for (var y = 0; y < 2400 && found < 12; y++) {
      final rect = Offset(20, 30 + y / 2.625) & size;
      if (drops.every((d) => tears(rect.shift(d)) == tears(rect))) continue;
      found++;
      final shadows = [
        for (final offset in drops)
          FlatShadow(color: const Color(0xFF1B1626), offset: offset),
      ];
      Future<Uint8List> of({required bool plain}) => _drawn((canvas) {
        canvas
          ..drawColor(const Color(0xFF9FB4C8), BlendMode.src)
          ..translate(0, 40 - rect.top);
        final painter = _dressed(
          found,
          shadows,
          plain: plain,
        ).createBoxPainter(() {});
        painter.paint(
          canvas,
          rect.topLeft,
          const ImageConfiguration(size: size),
        );
        painter.dispose();
      });
      final plain = await of(plain: true);
      final own = await of(plain: false);
      var most = 0;
      for (var i = 0; i < own.length; i++) {
        most = math.max(most, (own[i] - plain[i]).abs());
      }
      // Smoothing here is under ten shades, a shadow torn otherwise over 100.
      expect(most, lessThan(40), reason: '$rect');
    }
    expect(found, greaterThan(0), reason: 'no such place was tried');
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

Future<Uint8List> _drawn(void Function(Canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  final picture = recorder.endRecording();
  final image = await picture.toImage(320, 260);
  final bytes = await image.toByteData();
  picture.dispose();
  image.dispose();
  return bytes!.buffer.asUint8List();
}

/// How far a pixel on a torn edge may be from the framework's, in shades of
/// 255: paper and grain are smoothed once there, not one after the other, and
/// Skia smooths a short outline a little otherwise than a long one.
const _edgeShades = 6;

/// More than any paper screen's drawings hold together (measured 2026-12: at
/// most 303 KB, 77 pieces, the deck page with a card's sheet open).
const _mostBytes = 1024 * 1024;
