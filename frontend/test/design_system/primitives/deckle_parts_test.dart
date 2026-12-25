import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/press_paint.dart';
import 'package:midnight_village/design_system/primitives/deckle.dart';
import 'package:midnight_village/design_system/primitives/deckle_parts.dart';
import 'package:midnight_village/design_system/primitives/paper_grain.dart';
import 'package:midnight_village/design_system/skin/elevation.dart';

import '../../helpers/drawn_straight.dart';
import 'paper_rules_test.dart' show paperScreens;

// Speed: on the web every frame rasterises again every path it draws, in
// software, over the path's whole box. A torn piece is painted in parts
// (`DeckleBorder.inParts`): its plain middle is a rectangle and only thin
// bands along the edge are drawn as paths. These tests hold the promise (no
// torn path drawn over a plain middle, nor cut again, on a second paint)
// and that the player sees what the whole shape gave: every pixel that
// moves is explained (`_unexplained`).

const _ink = Color(0xFF1B1626);
const _paper = Color(0xFFE9DFC8);
const _edge = Color(0xFF6E5F4A);
const _ratios = [1.0, 2.0, 2.625, 3.0];

void main() {
  group('a torn piece painted in parts is the whole piece', () {
    for (final (name, angle, scale, most) in [
      ('flat', 0.0, 1.0, _resting),
      ('tilted', 0.035, 1.0, _resting),
      ('pressed small', 0.0, 0.94, _resting),
      ('flying, turned and small', -0.6, 0.55, _flying),
    ]) {
      for (final ratio in _ratios) {
        testWidgets('$name at $ratio', (tester) async {
          final whole = await _render(tester, false, angle, scale, ratio);
          final parts = await _render(tester, true, angle, scale, ratio);
          expect(whole.length, parts.length);
          final moved = _unexplained(whole, parts, angle, scale, ratio, most);
          expect(
            moved,
            isEmpty,
            reason: '${moved.length} ${moved.take(8).join('\n')}',
          );
        });
      }
    }
  });

  group('no torn path is drawn over a plain middle, painted again', () {
    for (final entry in paperScreens.entries) {
      testWidgets(entry.key, (tester) async {
        await entry.value(tester);
        final torn = _tornPainters(tester);
        expect(torn, isNotEmpty, reason: 'a paper screen has torn paper');
        _overMiddles(torn); // the first paint may cut its edges
        final cut = DeckleBorder.tornCount;
        final faults = _overMiddles(torn);
        expect(faults, isEmpty, reason: faults.join('\n'));
        expect(DeckleBorder.tornCount, cut, reason: 'an edge was cut again');
      });
    }
  });

  test('the check sees a torn piece painted whole', () {
    const shape = DeckleBorder(seed: 3, grain: true);
    const size = Size(300, 200);
    final whole = ShapeDecoration(color: _paper, shape: _Whole(shape));
    final faults = _overMiddles([
      (
        'whole',
        shape,
        [Offset.zero & size],
        (canvas) => whole
            .createBoxPainter(() {})
            .paint(canvas, Offset.zero, const ImageConfiguration(size: size)),
      ),
    ]);
    expect(faults, isNotEmpty);
  });

  test('an edge drawn in parts never makes its whole path', () {
    const rect = Rect.fromLTWH(0, 0, 40, 40);
    final parts = DeckleParts.round(
      () => fail('the whole path was made'),
      [
        for (var i = 0; i < 8; i++) Offset(5.0 * i, 0),
        for (var i = 0; i < 8; i++) Offset(40, 5.0 * i),
        for (var i = 0; i < 8; i++) Offset(40 - 5.0 * i, 40),
        for (var i = 0; i < 8; i++) Offset(0, 40 - 5.0 * i),
      ],
      rect.deflate(4),
      1.6,
      1,
    );
    expect(parts.bands, hasLength(4));
    parts.paint(TestRecordingCanvas(), (fill, line) => line?.call());
    expect(() => parts.whole, throwsA(isA<TestFailure>()));
  });

  test('the grain of a piece is one shader, whatever its bands', () {
    final canvas = TestRecordingCanvas();
    final painter = const ShapeDecoration(
      color: _paper,
      shape: DeckleBorder(seed: 5, grain: true),
    ).createBoxPainter(() {});
    addTearDown(painter.dispose);
    painter.paint(
      canvas,
      Offset.zero,
      const ImageConfiguration(size: Size(120, 44)),
    );
    final shaders = [
      for (final call in canvas.invocations)
        if (call.invocation.memberName == #drawPath)
          ?(call.invocation.positionalArguments[1] as Paint).shader,
    ];
    expect(shaders, hasLength(4));
    expect(shaders.toSet(), hasLength(1));
  });
}

/// A torn piece on screen: its name, its shape, the rects its layers are
/// cut at (the paper's and each shadow's) and a painter of it.
typedef _Torn = (String, DeckleBorder, List<Rect>, void Function(Canvas));

/// Every torn piece on screen, as a painter of its paper alone (a decorated
/// box, a pressed one at rest) or of its clip and what it clips.
List<_Torn> _tornPainters(WidgetTester tester) {
  final found = <_Torn>[];
  void paper(Element e, Decoration d) {
    if (d case ShapeDecoration(shape: final DeckleBorder shape)) {
      final box = e.renderObject! as RenderBox;
      final painter = d.createBoxPainter(() {});
      final rect = Offset.zero & box.size;
      found.add((
        '${e.widget.runtimeType} ${box.size}',
        shape,
        [
          rect,
          for (final s in d.shadows ?? const <BoxShadow>[])
            rect.shift(s.offset).inflate(s.spreadRadius),
        ],
        (canvas) => painter.paint(
          canvas,
          Offset.zero,
          ImageConfiguration(size: box.size),
        ),
      ));
    }
  }

  for (final e in tester.allElements) {
    switch (e.widget) {
      case DecoratedBox(:final decoration):
        paper(e, decoration);
      case PressDecoration(:final rest):
        paper(e, rest);
      case DeckleClip(:final shape):
        final render = e.renderObject! as RenderBox;
        found.add((
          'DeckleClip ${render.size}',
          shape,
          [Offset.zero & render.size],
          (canvas) => render.paint(_Flat(canvas), Offset.zero),
        ));
    }
  }
  return found;
}

/// The torn pieces that rasterise their torn path (a fill, a clip, a line)
/// over their plain middle, where a rectangle would do, or that have no
/// middle though they are thick enough for one: measured where it is drawn,
/// within the clips round it.
List<String> _overMiddles(List<_Torn> torn) {
  final faults = <String>[];
  for (final (name, shape, rects, paint) in torn) {
    final middles = <Path, Rect>{};
    for (final rect in rects) {
      final middle = shape.plainMiddle(rect);
      if (middle == null &&
          !shape.blob &&
          rect.shortestSide > 4 * shape.reach) {
        faults.add('$name: no plain middle at $rect');
      }
      for (final path in shape.partPaths(rect)) {
        middles[path] = middle ?? Rect.zero;
      }
    }
    final canvas = TestRecordingCanvas();
    drawnStraight(() => paint(canvas));
    var at = Matrix4.identity();
    var clips = <(Matrix4, Rect, bool)>[];
    final saved = <(Matrix4, List<(Matrix4, Rect, bool)>)>[];
    for (final call in canvas.invocations) {
      final i = call.invocation;
      final args = i.positionalArguments;
      switch (i.memberName) {
        case #save || #saveLayer:
          saved.add((at.clone(), [...clips]));
        case #restore:
          (at, clips) = saved.removeLast();
        case #translate:
          at.translateByDouble(args[0] as double, args[1] as double, 0, 1);
        case #scale:
          final x = args[0] as double;
          final y = args.length > 1 ? args[1] as double? : null;
          at.scaleByDouble(x, y ?? x, 1, 1);
        case #rotate:
          at.rotateZ(args[0] as double);
        case #transform:
          at.multiply(Matrix4.fromFloat64List(args[0] as Float64List));
        case #clipRect:
          final away = i.namedArguments[#clipOp] == ui.ClipOp.difference;
          clips.add((at.clone(), args[0] as Rect, away));
        case #drawPath || #clipPath:
          final path = args[0] as Path;
          final back = Matrix4.inverted(at);
          final middle = middles[path];
          if (middle != null) {
            var box = middle.intersect(path.getBounds());
            for (final (m, r, away) in clips) {
              final clip = MatrixUtils.transformRect(back * m, r);
              box = away ? _without(box, clip) : box.intersect(clip);
            }
            if (box.width > _slack && box.height > _slack) {
              faults.add('$name: ${i.memberName} over a middle ${box.size}');
            }
          }
          if (i.memberName == #clipPath) {
            clips.add((at.clone(), path.getBounds(), false));
          }
      }
    }
  }
  return faults;
}

/// [box] less what [cut] takes from it: all of it where [cut] spans it one
/// way and reaches past an end the other way, else none.
Rect _without(Rect box, Rect cut) {
  if (!box.overlaps(cut)) return box;
  final across = cut.left <= box.left && cut.right >= box.right;
  final down = cut.top <= box.top && cut.bottom >= box.bottom;
  if (across && down) return Rect.zero;
  if (across && cut.top <= box.top) {
    return Rect.fromLTRB(box.left, cut.bottom, box.right, box.bottom);
  }
  if (across && cut.bottom >= box.bottom) {
    return Rect.fromLTRB(box.left, box.top, box.right, cut.top);
  }
  if (down && cut.left <= box.left) {
    return Rect.fromLTRB(cut.right, box.top, box.right, box.bottom);
  }
  if (down && cut.right >= box.right) {
    return Rect.fromLTRB(box.left, box.top, cut.left, box.bottom);
  }
  return box;
}

/// How far a clip may seem to reach into a middle, rounding a turn.
const _slack = 0.01;

/// The pixels that moved and are not explained, of a sheet painted whole
/// and in parts at [ratio], turned by [angle] and drawn at [scale].
///
/// A pixel on a torn band (within reach of a piece's edge, its shadows' or
/// its clip's) may move by up to [most] of 255: a soft edge pixel, its
/// coverage rounded another way when the rasteriser draws the edge inside a
/// small hard clip (the whole outline drawn inside the bands' clips moves
/// the same pixels by the same amounts, so it is the clip, not the short
/// outlines), the rounding added up through a piece's seven layers (fill,
/// shadow copies, grain, line). Measured, 2026-12: at rest at most 14 flat,
/// 22 pressed small, 31 tilted; in flight 75, at one sharp corner of a
/// line.
///
/// A pixel in a plain middle may not move, so no seam shows where the parts
/// meet; only on a turned sheet may a few lone ones ([_lone]) in the grain
/// or the art, images sampled through a hard clip there instead of the
/// edge's soft one, round to a neighbouring shade.
List<String> _unexplained(
  Uint8List whole,
  Uint8List parts,
  double angle,
  double scale,
  double ratio,
  int most,
) {
  final width = (_sheet.width * ratio).round();
  final centre = _sheet.center(Offset.zero);
  final turn = Matrix4.rotationZ(-angle);
  final px = 1 / (ratio * scale);
  final out = <String>[];
  final middle = <int>{};
  for (var i = 0; i < whole.length ~/ 4; i++) {
    var nudge = 0;
    for (var c = 0; c < 4; c++) {
      nudge = math.max(nudge, (whole[4 * i + c] - parts[4 * i + c]).abs());
    }
    if (nudge == 0) continue;
    final device = Offset(
      (i % width + 0.5) / ratio,
      (i ~/ width + 0.5) / ratio,
    );
    final at =
        MatrixUtils.transformPoint(turn, device - centre) / scale + centre;
    final band = [
      for (final (rect, shape, clips) in _pieces)
        for (final cut in [
          for (final s in [Offset.zero, ..._drop.map((s) => s.offset)])
            rect.shift(s),
          if (clips) rect.deflate(_inset),
        ])
          if (cut.inflate(shape.reach + px).contains(at) &&
              !(shape.plainMiddle(cut)?.contains(at) ?? false))
            true,
    ].isNotEmpty;
    if (!band) {
      middle.add(i);
    } else if (nudge > most) {
      out.add('$at on a band moved by $nudge');
    }
  }
  final alone = [
    for (final i in middle)
      if (![1, -1, width, -width].any((step) => middle.contains(i + step))) i,
  ];
  if (angle == 0 || alone.length < middle.length || middle.length > _lone) {
    out.addAll([
      for (final i in middle)
        'a pixel off the bands moved at ${Offset((i % width) / ratio, (i ~/ width) / ratio)}',
    ]);
  }
  return out;
}

/// The most a band's pixel may move, of 255, on a piece at rest and on one
/// in flight (turned, small and at a ratio its edge no longer lies square
/// on).
const _resting = 32;
const _flying = 80;

/// How many lone pixels off the bands may move on a turned sheet.
const _lone = 4;

final _key = GlobalKey();

const _sheet = Size(400, 540);

/// How far in a piece's art is clipped.
const _inset = 5.3;

final _drop = Elevation([
  const HardShadow.edge(Offset(0, 3), _edge),
  const HardShadow.drop(Offset(0, 6), _ink),
]).boxShadowsLeaning(0.3);

const _line = BorderSide(color: _edge, width: 1.2);

/// Pieces of several sizes at uneven places: where, the shape, and whether
/// it clips art inside it.
const _pieces = [
  (
    Rect.fromLTWH(12.4, 10.25, 250.3, 160.7),
    DeckleBorder(seed: 11, side: _line),
    false,
  ),
  (
    Rect.fromLTWH(280.6, 14.1, 96, 44.5),
    DeckleBorder(seed: 12, side: _line),
    false,
  ),
  (
    Rect.fromLTWH(20.2, 200.6, 340, 64.3),
    DeckleBorder(seed: 13, depth: 7, step: 16, torn: true),
    false,
  ),
  (Rect.fromLTWH(30.7, 290.9, 150.2, 220.4), DeckleBorder(seed: 14), true),
  (
    Rect.fromLTWH(210.1, 300.3, 14.6, 180),
    DeckleBorder(seed: 15, side: _line),
    false,
  ),
  (
    Rect.fromLTWH(250.5, 330.5, 22, 18.8),
    DeckleBorder(seed: 16, side: _line),
    false,
  ),
  (
    Rect.fromLTWH(290.3, 80.7, 80.4, 96.1),
    DeckleBorder(seed: 17, round: true, side: _line),
    false,
  ),
  (
    Rect.fromLTWH(230.6, 400.2, 126.1, 126.1),
    DeckleBorder(seed: 18, round: true, depth: 3),
    true,
  ),
];

/// A sheet of torn pieces of several sizes at uneven places, painted whole
/// (as a decoration with its own image and one path per layer) or in parts,
/// at [ratio] device pixels to the logical one, turned by [angle] and drawn
/// at [scale].
Future<Uint8List> _render(
  WidgetTester tester,
  bool parts,
  double angle,
  double scale,
  double ratio,
) async {
  tester.view.physicalSize = const Size(420, 560) * ratio;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
  Widget piece(Rect at, DeckleBorder shape, {Widget? clipped}) {
    final grained = DeckleBorder(
      seed: shape.seed,
      depth: shape.depth,
      step: shape.step,
      torn: shape.torn,
      round: shape.round,
      blob: shape.blob,
      side: shape.side,
      grain: true,
    );
    return Positioned.fromRect(
      rect: at,
      child: DecoratedBox(
        decoration: parts
            ? ShapeDecoration(color: _paper, shape: grained, shadows: _drop)
            : ShapeDecoration(
                color: _paper,
                image: PaperGrain.image,
                shape: _Whole(shape),
                shadows: _drop,
              ),
        child: clipped == null
            ? null
            : Padding(
                padding: const EdgeInsets.all(_inset),
                child: parts
                    ? DeckleClip(shape: shape, child: clipped)
                    : ClipPath(
                        clipper: ShapeBorderClipper(shape: shape),
                        child: clipped,
                      ),
              ),
      ),
    );
  }

  final art = DecoratedBox(
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Color(0xFF8A2D2D), _ink]),
      image: PaperGrain.image,
    ),
  );
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: RepaintBoundary(
          key: _key,
          child: SizedBox.fromSize(
            size: _sheet,
            child: ColoredBox(
              color: const Color(0xFF2A3345),
              child: Transform.rotate(
                angle: angle,
                child: Transform.scale(
                  scale: scale,
                  child: Stack(
                    children: [
                      for (final (at, shape, clips) in _pieces)
                        piece(at, shape, clipped: clips ? art : null),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  final boundary =
      _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  return bytes!;
}

/// A recording context that paints a layer's contents in place.
class _Flat extends TestRecordingPaintingContext {
  _Flat(super.canvas);

  @override
  ColorFilterLayer pushColorFilter(
    Offset offset,
    ColorFilter colorFilter,
    PaintingContextCallback painter, {
    ColorFilterLayer? oldLayer,
  }) {
    canvas.saveLayer(null, Paint()..colorFilter = colorFilter);
    painter(this, offset);
    canvas.restore();
    return oldLayer ?? ColorFilterLayer();
  }
}

/// The torn shape as it was painted before it had parts: one path per layer,
/// its grain a decoration's image clipped by the whole edge.
class _Whole extends ShapeBorder {
  const _Whole(this.shape);

  final DeckleBorder shape;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      shape.getOuterPath(rect);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      shape.getOuterPath(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final side = shape.side;
    if (side.style == BorderStyle.none || side.width <= 0) return;
    canvas.drawPath(
      shape.getOuterPath(rect),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = side.width
        ..color = side.color,
    );
  }

  @override
  ShapeBorder scale(double t) => this;
}
