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
  double opacity = 1,
}) => RepaintBoundary(
  key: _screen,
  child: ColoredBox(
    color: const Color(0xffd1bc93),
    child: Stack(
      children: [
        for (final Offset(:dx, :dy) in at)
          Positioned(
            left: dx,
            top: dy,
            child: Opacity(opacity: opacity, child: sign),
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

Widget _list(ScrollController list) => RepaintBoundary(
  key: _screen,
  child: ListView(
    controller: list,
    children: const [
      SizedBox(height: 60),
      Align(alignment: Alignment.centerLeft, child: WaitingMark(size: 24)),
      SizedBox(height: 400),
    ],
  ),
);

/// Two drawings this close look the same: what rounding colours and edges to
/// whole steps leaves.
const _same = 3;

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

  // None on a tie: at some places (10.9, 90.2 at 2.625) a move of a
  // hundred-thousandth of a dot changes the shapes' own drawing by 55.
  const places = [
    Offset(10, 10),
    Offset(50.5, 10),
    Offset(90.25, 11.125),
    Offset(130.37, 60.81),
    Offset(11.3, 91.7),
  ];

  for (final ratio in [1.0, 2.0, 2.625, 3.0]) {
    for (final (name, sign, opacity) in const [
      ('an hourglass', WaitingMark(size: 21.6), 1.0),
      ('a fading hourglass', WaitingMark(size: 21.6), 0.5),
      ('a tick', PaperMark(size: 24), 1.0),
      ('a rope', CoiledRope(size: 31.3), 1.0),
    ]) {
      testWidgets('at $ratio $name looks as its shapes do', (tester) async {
        _phone(tester, ratio);
        final signs = _signs(places, sign: sign, opacity: opacity);
        final shapes = await _asShapes(tester, signs);
        await pumpSkinned(tester, signs);
        expect(SharedSign.held, greaterThan(0));
        final apart = _apart(await _dots(tester), shapes);
        debugPrint('$ratio, $name: at most $apart of 255 apart');
        expect(apart, lessThanOrEqualTo(_same));
      });
    }
  }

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

  testWidgets('a list stopped between two dots shows its signs as sharp as '
      'their shapes', (tester) async {
    _phone(tester, 2);
    final list = ScrollController();
    addTearDown(list.dispose);
    await pumpSkinned(tester, _list(list));
    list.jumpTo(20.25);
    await tester.pumpAndSettle();
    final shared = await _dots(tester);
    final shapes = await _asShapes(tester, _list(list));
    PaperSurface.enabled = false;
    await pumpSkinned(tester, _list(list));
    list.jumpTo(20.25);
    await tester.pumpAndSettle();
    final drawn = await _dots(tester);
    expect(_apart(drawn, shapes), greaterThan(20), reason: 'it scrolled');
    expect(_apart(shared, drawn), lessThanOrEqualTo(_same));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a sign that came to rest is painted for its new place also '
      'while something else goes on moving', (tester) async {
    _phone(tester, 2);
    final list = ScrollController();
    addTearDown(list.dispose);
    final endless = AnimationController(
      vsync: tester,
      duration: const Duration(seconds: 1),
    )..repeat();
    await pumpSkinned(
      tester,
      Stack(
        children: [
          RotationTransition(
            turns: endless,
            child: const SizedBox.square(dimension: 9),
          ),
          _list(list),
        ],
      ),
    );
    final before = await _dots(tester);
    list.jumpTo(0.25);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    final rested = await _dots(tester);
    expect(_apart(rested, before), greaterThan(20), reason: 'it scrolled');
    PaperSurface.enabled = false;
    await tester.pumpWidget(const SizedBox());
    await pumpSkinned(tester, _list(list));
    list.jumpTo(0.25);
    await tester.pump();
    expect(_apart(rested, await _dots(tester)), lessThanOrEqualTo(_same));
    await tester.pumpWidget(const SizedBox());
    endless.dispose();
  });

  testWidgets('a sign lying turned is drawn from its shapes once it rests, '
      'and asks for no more pictures', (tester) async {
    _phone(tester, 2);
    await pumpSkinned(
      tester,
      Center(
        child: Transform.rotate(angle: 0.2, child: const WaitingMark(size: 24)),
      ),
    );
    final pictures = await tester.pumpAndSettle();
    expect(pictures, lessThan(4));
    expect(SharedSign.held, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('under memory pressure the signs stay, from their shapes', (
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
}
