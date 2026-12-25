import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'lab.dart';
import 'paper_hand.dart';
import 'paper_picture.dart';
import 'paper_sheet.dart';

/// Draws the card in the hand: its shadow and its paper as one mesh from one
/// picture, one draw call a frame.
class PaperPainter extends CustomPainter {
  PaperPainter(this.hand, this.picture) : super(repaint: hand);

  final PaperHand hand;
  final PaperPicture picture;

  static const _n = PaperSheet.points;
  static const _across = PaperSheet.across;
  static const _down = PaperSheet.down;
  static const _cells = (_across - 1) * (_down - 1);

  // the shadow is a patch of 4 by 4 points: soft rim, dark inside
  static const _patch = 16;

  // three nets of points in one: the shadow, the back, the face
  final _place = Float32List((_patch + _n * 2) * 2);
  final _from = Float32List((_patch + _n * 2) * 2);
  final _light = Int32List(_patch + _n * 2);
  final _order = Uint16List(9 * 6 + _cells * 6);
  final _depth = Float32List(_cells * 2);
  final _sorted = List<int>.generate(_cells * 2, (i) => i);
  final _corners = Uint16List(_cells * 2 * 3);
  final _paint = Paint();
  ui.Vertices? _last;
  bool _ready = false;

  void _prepare() {
    _ready = true;
    var t = 0;
    for (var j = 0; j < _down - 1; j++) {
      for (var i = 0; i < _across - 1; i++) {
        final a = j * _across + i;
        for (final k in [
          a, a + _across, a + 1, //
          a + 1, a + _across, a + _across + 1,
        ]) {
          _corners[t++] = k;
        }
      }
    }
    t = 0;
    for (var j = 0; j < 3; j++) {
      for (var i = 0; i < 3; i++) {
        final a = j * 4 + i;
        for (final k in [a, a + 4, a + 1, a + 1, a + 4, a + 5]) {
          _order[t++] = k;
        }
      }
    }
    _paint.shader = picture.shader;
  }

  @override
  void paint(Canvas canvas, Size size) {
    // once before a finger needs it, unseen: the picture is sent up then
    final unseen = !hand.awake;
    if (unseen && (_ready || noDraw || empty)) return;
    if (empty) {
      canvas.drawRect(hand.at & const Size(9, 9), Paint());
      part(tStep, nStep, 0, 0, 0, 0);
      tStep = nStep = 0;
      return;
    }
    final t0 = now();
    if (!_ready) _prepare();
    final s = hand.sheet, p = s.at, n = s.facing;
    final x0 = hand.at.dx, y0 = hand.at.dy, scale = hand.scale;
    final wide = PaperPicture.wide, high = picture.high;
    final front = hand.whole ? picture.face : picture.fold;
    for (var j = 0, k = 0; j < _down; j++) {
      final v = j / (_down - 1);
      for (var i = 0; i < _across; i++, k++) {
        final u = i / (_across - 1);
        final x = p[k * 3], y = p[k * 3 + 1], z = p[k * 3 + 2];
        final near = 1500 / (1500 - z) * scale;
        final back = (_patch + k) * 2, face = back + _n * 2;
        _place[back] = _place[face] = x0 + x * near;
        _place[back + 1] = _place[face + 1] = y0 + y * near;
        _from[back] = picture.back.dx + u * wide;
        _from[back + 1] = v * high;
        // turned over its top or bottom, so its face stands on its head
        _from[face] = front.dx + u * wide;
        _from[face + 1] = (hand.whole ? 1 - v : v) * high;
        final lit =
            (-.42 * n[k * 3] - .62 * n[k * 3 + 1] + n[k * 3 + 2]) / 1.251 / .8;
        _light[_patch + k] = _grey(.34 + .68 * math.max(lit, 0));
        _light[_patch + _n + k] = _grey(
          .34 + .68 * (.45 + .6 * math.max(-lit, 0)),
        );
      }
    }
    _shade(p);
    final t1 = now();
    _stack(p);
    if (unseen) _light.fillRange(0, _light.length, 0x01FFFFFF);
    final t2 = now();
    final mesh = ui.Vertices.raw(
      VertexMode.triangles,
      _place,
      textureCoordinates: _from,
      colors: _light,
      indices: _order,
    );
    final t3 = now();
    canvas.drawVertices(mesh, BlendMode.modulate, _paint);
    _last?.dispose();
    _last = mesh;
    part(tStep, nStep, t1 - t0, t2 - t1, t3 - t2, now() - t3);
    tStep = nStep = 0;
  }

  void dispose() {
    _last?.dispose();
    _last = null;
  }

  static int _grey(double light) {
    final c = (math.min(light, 1.0) * 255).round();
    return 0xFF000000 | c << 16 | c << 8 | c;
  }

  /// The shadow lies on the table under whatever the card covers: further
  /// off, wider and paler the higher that side of the paper is.
  void _shade(Float32List p) {
    final side = [double.infinity, double.infinity, -1e9, -1e9];
    final high = [0.0, 0.0, 0.0, 0.0];
    for (var k = 0; k < p.length; k += 3) {
      final h = math.max(p[k + 2], 0.0);
      final x = p[k] + h * .42, y = p[k + 1] + h * .62;
      void reach(int i, double to) {
        side[i] = to;
        high[i] = h;
      }

      if (x < side[0]) reach(0, x);
      if (y < side[1]) reach(1, y);
      if (x > side[2]) reach(2, x);
      if (y > side[3]) reach(3, y);
    }
    // where each of the four lines of a patch lies, along x (0) or y (1)
    List<double> lines(int way) {
      final a = side[way], b = side[way + 2], half = (b - a) / 2;
      final from = 2.2 + high[way] * .42, to = 2.2 + high[way + 2] * .42;
      return [
        a - from,
        a + math.min(from, half),
        b - math.min(to, half),
        b + to,
      ];
    }

    final xs = lines(0), ys = lines(1), scale = hand.scale;
    final mean = (high[0] + high[1] + high[2] + high[3]) / 4;
    final dark = (0x9C / (1 + mean * .006)).round() << 24 | 0xFFFFFF;
    for (var k = 0; k < _patch; k++) {
      final i = k % 4, j = k ~/ 4;
      _place[k * 2] = hand.at.dx + xs[i] * scale;
      _place[k * 2 + 1] = hand.at.dy + ys[j] * scale;
      final inX = i == 1 || i == 2, inY = j == 1 || j == 2;
      _from[k * 2] = picture.shadow.dx + (inX ? PaperPicture.fade : 0);
      _from[k * 2 + 1] = inY ? PaperPicture.fade : 0;
      _light[k] = dark;
    }
  }

  /// The paper is laid down from low to high, each piece with the side it
  /// shows, over the shadow.
  void _stack(Float32List p) {
    for (var t = 0; t < _cells * 2; t++) {
      _depth[t] =
          p[_corners[t * 3] * 3 + 2] +
          p[_corners[t * 3 + 1] * 3 + 2] +
          p[_corners[t * 3 + 2] * 3 + 2];
    }
    _sorted.sort((a, b) => _depth[a].compareTo(_depth[b]));
    var o = 9 * 6;
    for (final t in _sorted) {
      final a = _corners[t * 3], b = _corners[t * 3 + 1];
      final c = _corners[t * 3 + 2];
      final side = _patch + (_showsBack(a, b, c) ? 0 : _n);
      _order[o++] = side + a;
      _order[o++] = side + b;
      _order[o++] = side + c;
    }
  }

  bool _showsBack(int a, int b, int c) {
    final i = (_patch + a) * 2, j = (_patch + b) * 2, k = (_patch + c) * 2;
    final x = _place[i], y = _place[i + 1];
    return (_place[j] - x) * (_place[k + 1] - y) -
            (_place[j + 1] - y) * (_place[k] - x) <
        0;
  }

  @override
  bool shouldRepaint(PaperPainter old) =>
      old.hand != hand || old.picture != picture;
}
