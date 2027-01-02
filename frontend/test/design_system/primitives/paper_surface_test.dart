import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/art_memory.dart';
import 'package:midnight_village/design_system/feel/press_paint.dart';
import 'package:midnight_village/design_system/primitives/deckle.dart';
import 'package:midnight_village/design_system/primitives/paper_surface.dart';
import 'package:midnight_village/design_system/primitives/torn_paper.dart';
import 'package:midnight_village/design_system/skin/elevation.dart';

import '../../helpers/drawn_shapes.dart';

const _box = Size(166, 58);
const _at = Offset(25.375, 11.125);
final _paper = TornPaper(
  color: const Color(0xffd1bc93),
  shape: const DeckleBorder(
    seed: 503,
    grain: true,
    side: BorderSide(width: 1.3),
  ),
  shadows: PaperShadow.of(const Offset(-3, 7), const Color(0xff1d1322)),
);

ui.Picture _frame(
  BoxPainter painter, {
  double ratio = 2,
  Size size = _box,
  Offset at = _at,
}) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(ratio);
  painter.paint(
    canvas,
    at,
    ImageConfiguration(size: size, devicePixelRatio: ratio),
  );
  return recorder.endRecording();
}

Future<Uint8List> _capture(ui.Picture picture) async {
  try {
    final image = await picture.toImage(610, 280);
    try {
      final data = await image.toByteData();
      return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

/// Has its papers painted again at each tick.
class _Ticking extends CustomPainter {
  _Ticking(Listenable tick) : super(repaint: tick);

  @override
  void paint(Canvas canvas, Size size) {}

  @override
  bool shouldRepaint(_Ticking old) => false;
}

void main() {
  final normally = PaperSurface.enabled;
  final originalEdge = DeckleBorder.whole;
  setUp(() {
    DeckleBorder.forget();
    DeckleBorder.whole = true;
    PaperSurface.enabled = true;
  });
  tearDown(() {
    DeckleBorder.forget();
    DeckleBorder.whole = originalEdge;
    PaperSurface.enabled = normally;
    expect(PaperSurface.pixels, 0, reason: 'outlived its mounted decoration');
  });

  test('no hard clip joins across web paper at fractional offsets', () {
    for (final round in [false, true]) {
      final shape = DeckleBorder(
        seed: round ? 2 : 16,
        round: round,
        depth: round ? 1.6 : 2.8,
        side: const BorderSide(width: 1.8),
        grain: true,
      );
      final bounds = round
          ? const Rect.fromLTWH(73.25, 155.5, 32.5, 32.5)
          : const Rect.fromLTWH(36.5, 663.2, 324.25, 44.75);
      expect(shape.partPaths(bounds), hasLength(1));
    }
  });

  test('one size per painter, until movement or memory pressure', () {
    final box = _paper.createBoxPainter();
    addTearDown(box.dispose);
    _frame(box).dispose();
    final first = PaperSurface.pixels;
    expect(first, greaterThan(0));
    _frame(box).dispose();
    expect(PaperSurface.pixels, first);
    _frame(box, ratio: 3).dispose();
    final larger = PaperSurface.pixels;
    expect(larger, inInclusiveRange(2 * first, 3 * first));
    _frame(box, at: Offset.zero).dispose();
    expect(PaperSurface.pixels, 0);
    _frame(box, at: Offset.zero).dispose();
    expect(PaperSurface.pixels, greaterThan(0));
    ArtMemory().didHaveMemoryPressure();
    expect(PaperSurface.pixels, 0);
    _frame(box, at: Offset.zero).dispose();
    expect(PaperSurface.pixels, 0, reason: 'do not refill under pressure');
  });

  group('a paper that changes size', () {
    // The paper's width follows [width]; the blink beside it asks for pictures
    // that do not paint the paper.
    Future<void> show(
      WidgetTester tester,
      ValueNotifier<double> width, {
      Listenable? blink,
    }) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            if (blink != null)
              RepaintBoundary(child: CustomPaint(painter: _Ticking(blink))),
            RepaintBoundary(
              child: ValueListenableBuilder(
                valueListenable: width,
                builder: (context, width, _) => DecoratedBox(
                  decoration: _paper,
                  child: SizedBox(width: width, height: 58),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    late int images;
    setUp(() {
      images = 0;
      final created = ui.Image.onCreate;
      ui.Image.onCreate = (image) {
        created?.call(image);
        images++;
      };
      addTearDown(() => ui.Image.onCreate = created);
    });

    testWidgets('once is kept again in the same picture', (tester) async {
      final width = ValueNotifier(166.0);
      final blink = ValueNotifier(0);
      addTearDown(width.dispose);
      addTearDown(blink.dispose);
      await show(tester, width, blink: blink);
      final small = PaperSurface.pixels;
      expect(small, greaterThan(0));

      width.value = 180;
      await tester.pump();
      expect(images, 2, reason: 'the old size and the new');
      expect(PaperSurface.pixels, greaterThan(small));
      expect(tester.binding.hasScheduledFrame, isFalse);

      // A while later, after pictures that had no cause to paint it.
      for (var i = 0; i < 3; i++) {
        blink.value++;
        await tester.pump(const Duration(milliseconds: 16));
      }
      width.value = 166;
      await tester.pump();
      expect(images, 3);
      expect(PaperSurface.pixels, small);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(PaperSurface.pixels, 0);
      expect(TornPaper.kept, isEmpty);
    });

    test('is, pixel for pixel, as if it had always had its size', () async {
      for (final ratio in [1.0, 2.0, 2.625, 3.0]) {
        final resized = _paper.createBoxPainter();
        addTearDown(resized.dispose);
        _frame(resized, ratio: ratio, size: const Size(163, 55.7)).dispose();
        final now = await _capture(_frame(resized, ratio: ratio));
        expect(PaperSurface.pixels, greaterThan(0));
        final always = _paper.createBoxPainter();
        addTearDown(always.dispose);
        expect(
          now,
          await _capture(_frame(always, ratio: ratio)),
          reason: 'at $ratio',
        );
      }
    });

    testWidgets('in every picture is drawn straight until it stops, then kept '
        'in the next picture there is', (tester) async {
      final width = ValueNotifier(166.0);
      final blink = ValueNotifier(0);
      addTearDown(width.dispose);
      addTearDown(blink.dispose);
      await show(tester, width, blink: blink);
      for (var i = 1; i <= 30; i++) {
        width.value = 166 + i / 2;
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(images, 2, reason: 'none is made while it changes');
      expect(PaperSurface.pixels, 0);

      // It stands still, and no picture is asked for to keep it.
      expect(tester.binding.hasScheduledFrame, isFalse);

      blink.value++;
      await tester.pump(const Duration(milliseconds: 16));
      expect(images, 3);
      expect(PaperSurface.pixels, greaterThan(0));
      expect(tester.binding.hasScheduledFrame, isFalse);

      final drawn = TornPaper.drawnCount;
      for (var i = 0; i < 5; i++) {
        blink.value++;
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(images, 3, reason: 'kept once');
      expect(TornPaper.drawnCount, drawn);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(PaperSurface.pixels, 0);
      expect(TornPaper.kept, isEmpty);
    });

    testWidgets('and leaves the screen while it changes keeps nothing', (
      tester,
    ) async {
      final width = ValueNotifier(166.0);
      addTearDown(width.dispose);
      await show(tester, width);
      for (var i = 1; i <= 3; i++) {
        width.value = 166.0 + i;
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 16));
      expect(images, 2);
      expect(PaperSurface.pixels, 0);
      expect(TornPaper.kept, isEmpty);
      expect(tester.binding.transientCallbackCount, 0);
    });
  });

  testWidgets('a settled press returns only its pressed pixels', (
    tester,
  ) async {
    final press = AnimationController(vsync: const TestVSync());
    addTearDown(press.dispose);
    await tester.pumpWidget(
      Center(
        child: PressDecoration(
          press: press,
          rest: _paper,
          down: const TornPaper(
            color: Color(0xffbc935a),
            shape: DeckleBorder(seed: 503, grain: true),
          ),
          child: SizedBox.fromSize(size: _box),
        ),
      ),
    );
    final rest = PaperSurface.pixels;
    expect(rest, greaterThan(0));
    final created = ui.Image.onCreate;
    final images = <ui.Image>[];
    ui.Image.onCreate = (image) {
      created?.call(image);
      images.add(image);
    };
    addTearDown(() {
      ui.Image.onCreate = created;
    });

    Future<void> paint(double value) async {
      press.value = value;
      await tester.pump();
    }

    await paint(1);
    final both = PaperSurface.pixels;
    final drawn = TornPaper.drawnCount;
    expect(both, greaterThan(rest));
    await paint(0.5);
    press.value = 0; // Pressed again before a resting frame.
    await paint(1);
    expect(images.single.debugDisposed, isFalse);
    await paint(0);
    expect(images.single.debugDisposed, isTrue);
    expect(PaperSurface.pixels, rest);

    await paint(1);
    expect(PaperSurface.pixels, both);
    expect(TornPaper.drawnCount, drawn, reason: 'both drawings were kept');
    await paint(0);
    expect(PaperSurface.pixels, rest);
    ArtMemory().didHaveMemoryPressure();
    await paint(1);
    expect(PaperSurface.pixels, 0, reason: 'the idle plan was invalidated');
    await tester.pumpWidget(const SizedBox.shrink());
    expect(TornPaper.kept, isEmpty);
  });

  group('the outline is drawn once for all steps of its shadow', () {
    late List<int Function()> counts;
    setUp(() {
      counts = [];
      TornPaper.watch = (canvas) {
        final (canvas: watched, :count) = countingCanvas(canvas);
        counts.add(count);
        return watched;
      };
      addTearDown(() => TornPaper.watch = null);
    });

    // The drawings made for the kept picture, past the one in shapes that
    // each paper has beside it.
    int shapes() => counts.skip(1).fold(0, (sum, count) => sum + count());

    test('when its picture is made', () {
      expect(_paper.shadows, hasLength(6));
      final box = _paper.createBoxPainter();
      addTearDown(box.dispose);
      _frame(box).dispose();
      expect(PaperSurface.pixels, greaterThan(0));
      // The outline for the steps, the fill, the grain and the edge line.
      expect(shapes(), 4, reason: 'of ${counts.first()} in shapes');
      final made = counts.length;
      _frame(box).dispose();
      expect(counts, hasLength(made), reason: 'and nothing when it is shown');
    });

    test('when it takes another size, and after a press let it go', () {
      final box = _paper.createBoxPainter();
      addTearDown(box.dispose);
      _frame(box).dispose();
      counts.clear();
      _frame(box, size: const Size(180, 58)).dispose();
      expect(shapes(), 4);
      TornPaper.releaseSurface(box);
      expect(PaperSurface.pixels, 0);
      final made = shapes();
      _frame(box, size: const Size(180, 58)).dispose();
      expect(PaperSurface.pixels, greaterThan(0));
      expect(shapes() - made, 4);
    });

    test('and is not tried again in every picture where there is no room', () {
      final usual = PaperSurface.limit;
      addTearDown(() => PaperSurface.limit = usual);
      final box = _paper.createBoxPainter();
      addTearDown(box.dispose);
      final other = _paper.createBoxPainter();
      addTearDown(other.dispose);
      _frame(other).dispose();
      PaperSurface.limit = PaperSurface.pixels * 3 ~/ 2;
      _frame(box).dispose();
      final made = counts.length;
      for (var i = 0; i < 5; i++) {
        _frame(box).dispose();
      }
      expect(counts, hasLength(made));
    });
  });

  test('all mounted screens share the same pixel budget', () {
    const large = Size(600, 600);
    final sheets = List.generate(4, (_) => _paper.createBoxPainter());
    for (final sheet in sheets) {
      _frame(sheet, size: large).dispose();
    }
    final used = PaperSurface.pixels;
    expect(used, greaterThan(0));
    expect(used, lessThanOrEqualTo(3 * 1024 * 1024));
    for (final sheet in sheets) {
      sheet.dispose();
    }
    expect(PaperSurface.pixels, 0);
    final oversize = _paper.createBoxPainter();
    addTearDown(oversize.dispose);
    _frame(oversize, size: const Size(2200, 10)).dispose();
    expect(PaperSurface.pixels, 0);
  });

  test('paper can use room left by the outgoing screen on its next paint', () {
    const large = Size(700, 700);
    final leaving = _paper.createBoxPainter();
    final arriving = _paper.createBoxPainter();
    final waiting = _paper.createBoxPainter();
    addTearDown(arriving.dispose);
    addTearDown(waiting.dispose);
    _frame(leaving, size: large).dispose();
    final one = PaperSurface.pixels;
    expect(one, greaterThan(3 * 1024 * 1024 ~/ 2));
    _frame(arriving, size: large).dispose();
    expect(PaperSurface.pixels, one, reason: 'no room for two');
    leaving.dispose();
    expect(PaperSurface.pixels, 0);
    final drawings = TornPaper.drawnCount;
    _frame(arriving, size: large).dispose();
    expect(PaperSurface.pixels, one);
    expect(TornPaper.drawnCount, drawings, reason: 'reuse the recorded paths');
    _frame(waiting, size: large).dispose();
    ArtMemory().didHaveMemoryPressure();
    _frame(waiting, size: large).dispose();
    expect(PaperSurface.pixels, 0, reason: 'pressure cancels pending images');
  });

  test('a phone with little memory keeps less paper', () {
    const mib = 1024 * 1024 ~/ 4;
    for (final gb in [null, 0.25, 1.0, 2.0]) {
      expect(PaperSurface.limitFor(gb), 12 * mib, reason: '$gb GB');
    }
    for (final gb in [4.0, 8.0, 32.0]) {
      expect(PaperSurface.limitFor(gb), 48 * mib, reason: '$gb GB');
    }
  });

  testWidgets('papers on a full screen never push each other out in turns', (
    tester,
  ) async {
    final usual = PaperSurface.limit;
    PaperSurface.limit = 300 * 1000; // Room for two or three of the eight.
    final created = ui.Image.onCreate;
    var images = 0;
    ui.Image.onCreate = (image) {
      created?.call(image);
      images++;
    };
    addTearDown(() {
      PaperSurface.limit = usual;
      ui.Image.onCreate = created;
    });
    final tick = ValueNotifier(0);
    addTearDown(tick.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            for (var i = 0; i < 8; i++)
              CustomPaint(
                painter: _Ticking(tick),
                child: DecoratedBox(
                  decoration: _paper,
                  child: SizedBox.fromSize(size: _box),
                ),
              ),
          ],
        ),
      ),
    );
    final kept = PaperSurface.pixels;
    final first = images;
    final drawn = TornPaper.drawnCount;
    expect(first, inInclusiveRange(1, 7), reason: 'some are refused');
    for (var i = 1; i <= 30; i++) {
      tick.value = i;
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(images, first, reason: 'nothing is made again');
    expect(PaperSurface.pixels, kept, reason: 'and nothing is let go');
    expect(TornPaper.drawnCount, drawn, reason: 'the shapes are kept too');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('a soft shadow is always painted directly', () {
    final box = const TornPaper(
      color: Color(0xffaa9922),
      shape: DeckleBorder(seed: 3),
      shadows: [BoxShadow(blurRadius: 6)],
    ).createBoxPainter();
    addTearDown(box.dispose);
    _frame(box).dispose();
    expect(PaperSurface.pixels, 0);
  });

  test(
    'fractional placement retains grain, ink and the outermost shadow',
    () async {
      for (final ratio in [
        1.0,
        1.1,
        1.25,
        1.5,
        1.75,
        2.0,
        2.25,
        2.5,
        2.625,
        2.75,
        3.0,
      ]) {
        final sheet = _paper.createBoxPainter();
        final pixels = await _capture(_frame(sheet, ratio: ratio));
        expect(PaperSurface.pixels, greaterThan(0));
        ArtMemory().didHaveMemoryPressure();
        final vector = await _capture(_frame(sheet, ratio: ratio));
        sheet.dispose();
        expect(vector.any((c) => c != 0), isTrue);
        var changed = 0;
        var max = 0;
        for (var i = 0; i < vector.length; i++) {
          final delta = (pixels[i] - vector[i]).abs();
          if (delta > 0) changed++;
          if (delta > max) max = delta;
        }
        // The additional device-space translation can round the coverage
        // of a few antialiased edge pixels differently.
        expect(changed, lessThanOrEqualTo(32), reason: 'at $ratio');
        expect(max, lessThanOrEqualTo(5), reason: 'at $ratio');
      }
    },
  );
}
