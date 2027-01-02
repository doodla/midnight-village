import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/art_memory.dart';
import 'package:midnight_village/design_system/primitives/coiled_rope.dart';
import 'package:midnight_village/design_system/primitives/paper_mark.dart';
import 'package:midnight_village/design_system/primitives/paper_surface.dart';
import 'package:midnight_village/design_system/primitives/shared_sign.dart';

import '../../helpers/pump_skinned.dart';

final _screen = GlobalKey();

/// Signs at [at] on a paper-coloured ground that fills the screen.
Widget _signs(
  List<Offset> at, {
  Widget sign = const WaitingMark(size: 21.6),
  List<Widget>? signs,
  double opacity = 1,
}) => RepaintBoundary(
  key: _screen,
  child: ColoredBox(
    color: const Color(0xffd1bc93),
    child: Stack(
      children: [
        for (final (i, Offset(:dx, :dy)) in at.indexed)
          Positioned(
            left: dx,
            top: dy,
            child: Opacity(opacity: opacity, child: signs?[i] ?? sign),
          ),
      ],
    ),
  ),
);

Future<Uint8List> _dots(WidgetTester tester) async {
  final screen =
      _screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await tester.runAsync(() async {
    final image = await screen.toImage(
      pixelRatio: tester.view.devicePixelRatio,
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return bytes!.buffer.asUint8List();
  }))!;
}

/// The largest step between two drawings in any colour of any dot.
int _apart(Uint8List a, Uint8List b) {
  expect(a.length, b.length);
  var most = 0;
  for (var i = 0; i < a.length; i++) {
    most = math.max(most, (a[i] - b[i]).abs());
  }
  return most;
}

/// What the signs on the screen look like drawn from their shapes.
Future<Uint8List> _asShapes(WidgetTester tester, Widget signs) async {
  PaperSurface.enabled = false;
  await tester.pumpWidget(const SizedBox());
  await pumpSkinned(tester, signs);
  final dots = await _dots(tester);
  PaperSurface.enabled = true;
  await tester.pumpWidget(const SizedBox());
  return dots;
}

/// Two drawings this close look the same: what rounding colours and edges to
/// whole steps leaves.
const _same = 3;

/// How far past the dots beside it a dot may go: the twists of the rope are
/// thinner than a dot, and half a dot further on they come out 24 lighter. A
/// sign that lay two dots off, or lost an edge, is past 100.
const _soft = 32;

/// How far [shown] is from this: every dot of it lies between the lightest and
/// the darkest of the dots that touch it in [shapes]. An edge is then at most
/// one dot softer, and nothing moved, went missing or was added.
int _softer(WidgetTester tester, Uint8List shown, Uint8List shapes) {
  expect(shown.length, shapes.length);
  final wide = tester.view.physicalSize.width.round();
  final high = tester.view.physicalSize.height.round();
  var most = 0;
  for (var y = 1; y < high - 1; y++) {
    for (var x = 1; x < wide - 1; x++) {
      for (var c = 0; c < 4; c++) {
        final at = (y * wide + x) * 4 + c;
        var low = 255, top = 0;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            final near = shapes[at + (dy * wide + dx) * 4];
            low = math.min(low, near);
            top = math.max(top, near);
          }
        }
        most = math.max(most, math.max(low - shown[at], shown[at] - top));
      }
    }
  }
  return most;
}

void _phone(WidgetTester tester, double ratio) {
  tester.view
    ..physicalSize = const Size(200, 160) * ratio
    ..devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(() => PaperSurface.enabled = true);
  tearDown(() {
    PaperSurface.enabled = false;
    expect(SharedSign.held, 0, reason: 'a picture outlived its last sign');
    expect(PaperSurface.pixels, 0);
  });

  /// In dots of the screen: on them, and the furthest from them.
  const onDots = [Offset(26, 26), Offset(131, 26), Offset(236, 160)];
  const between = [Offset(26.5, 26.5), Offset(131.5, 26), Offset(236, 160.5)];

  for (final ratio in [2.0, 2.625, 3.0]) {
    for (final (name, sign, opacity) in const [
      ('an hourglass', WaitingMark(size: 21.6), 1.0),
      ('a fading hourglass', WaitingMark(size: 21.6), 0.5),
      ('a tick', PaperMark(size: 24), 1.0),
      ('a rope', CoiledRope(size: 31.3), 1.0),
    ]) {
      testWidgets('at $ratio $name looks as its shapes do, between two dots '
          'at most one dot softer', (tester) async {
        _phone(tester, ratio);
        Future<(Uint8List, Uint8List)> drawn(List<Offset> places) async {
          final signs = _signs(
            [for (final place in places) place / ratio],
            sign: sign,
            opacity: opacity,
          );
          final shapes = await _asShapes(tester, signs);
          await pumpSkinned(tester, signs);
          expect(SharedSign.held, 1);
          return (await _dots(tester), shapes);
        }

        final (on, onShapes) = await drawn(onDots);
        expect(_apart(on, onShapes), lessThanOrEqualTo(_same));
        final (off, offShapes) = await drawn(between);
        final softer = _softer(tester, off, offShapes);
        debugPrint('$ratio, $name: $softer of 255 past the dots beside');
        expect(softer, lessThanOrEqualTo(_soft));
      });
    }
  }

  testWidgets('a sign two dots off its place is past the bound', (
    tester,
  ) async {
    _phone(tester, 2.625);
    final there = await _asShapes(tester, _signs(const [Offset(20, 20)]));
    final off = await _asShapes(
      tester,
      _signs(const [Offset(20 + 2 / 2.625, 20)]),
    );
    expect(_softer(tester, off, there), greaterThan(100));
  });

  testWidgets('on a coarse screen a sign is drawn from its shapes', (
    tester,
  ) async {
    _phone(tester, 1);
    final signs = _signs(const [Offset(10.5, 10.5)]);
    final shapes = await _asShapes(tester, signs);
    await pumpSkinned(tester, signs);
    expect(SharedSign.held, 0);
    expect(_apart(await _dots(tester), shapes), 0);
  });

  testWidgets('ten players wear one picture, gone with the last of them', (
    tester,
  ) async {
    _phone(tester, 2);
    List<Offset> places(int count) => [
      for (var i = 0; i < count; i++) Offset(i % 5 * 30, i ~/ 5 * 40),
    ];
    await pumpSkinned(tester, _signs(places(1)));
    final one = PaperSurface.pixels;
    expect(one, greaterThan(0));
    await pumpSkinned(tester, _signs(places(10)));
    expect(SharedSign.held, 1);
    expect(PaperSurface.pixels, one);
    await pumpSkinned(tester, _signs(places(3)));
    expect(SharedSign.held, 1);
    await pumpSkinned(tester, _signs(const []));
    expect(SharedSign.held, 0);
  });

  testWidgets(
    'signs lying turned, each its own way, show the same one picture',
    (tester) async {
      _phone(tester, 2.625);
      Widget turned() => _signs(
        const [Offset(20, 20), Offset(60, 20), Offset(100, 20)],
        signs: [
          for (final angle in const [-0.08, 0.03, 0.2])
            Transform.rotate(angle: angle, child: const PaperMark(size: 24)),
        ],
      );
      final shapes = await _asShapes(tester, turned());
      await pumpSkinned(tester, turned());
      expect(SharedSign.held, 1);
      expect(
        _softer(tester, await _dots(tester), shapes),
        lessThanOrEqualTo(_soft),
      );
    },
  );

  testWidgets('under memory pressure the signs stay as they look', (
    tester,
  ) async {
    _phone(tester, 2);
    await pumpSkinned(tester, _signs(const [Offset(10, 10)]));
    final before = await _dots(tester);
    ArtMemory().didHaveMemoryPressure();
    expect(PaperSurface.pixels, 0);
    await pumpSkinned(tester, _signs(const [Offset(10, 10), Offset(50, 10)]));
    await pumpSkinned(tester, _signs(const [Offset(10, 10)]));
    expect(_apart(await _dots(tester), before), lessThanOrEqualTo(_same));
  });

  testWidgets('after memory pressure a new sign gets a picture again', (
    tester,
  ) async {
    _phone(tester, 2);
    await pumpSkinned(tester, _signs(const [Offset(10, 10)]));
    final one = PaperSurface.pixels;
    ArtMemory().didHaveMemoryPressure();
    await pumpSkinned(tester, _signs(const [Offset(10, 10), Offset(50, 10)]));
    expect(SharedSign.held, 1);
    expect(PaperSurface.pixels, one);
  });
}
