import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../paper/lab.dart';

/// Rope laid along lines, with its shadow, as one mesh from one strip of rope
/// art: one draw call whatever its shape. The strip lies along the x axis and
/// may repeat.
class RopeRibbon {
  RopeRibbon(this.strip, this.thick)
    : _paint = Paint()
        ..shader = ImageShader(
          strip,
          TileMode.repeated,
          TileMode.clamp,
          Float64List.fromList(const [
            1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, //
          ]),
          filterQuality: FilterQuality.medium,
        );

  final ui.Image strip;

  /// How thick it is drawn, px.
  final double thick;
  final Paint _paint;

  // wider and paler, narrower and darker: a soft shadow without a blur
  static const _shadows = [5.0, 2.0, -1.0];
  static const _dark = 0x33000000;
  static const _fall = Offset(2, 5);

  /// The mesh of [lines], each two numbers a point; whoever asks disposes it.
  /// Not [seen], it only has the art sent up before the first throw.
  ui.Vertices mesh(List<Float32List> lines, {bool seen = true}) {
    final t0 = now();
    var points = 0, pieces = 0;
    for (final line in lines) {
      points += line.length ~/ 2;
      pieces += line.length ~/ 2 - 1;
    }
    final layers = _shadows.length + 1;
    final place = Float32List(points * layers * 4);
    final from = Float32List(points * layers * 4);
    final colour = Int32List(points * layers * 2);
    final order = Uint16List(pieces * layers * 6);
    var v = 0, o = 0;
    for (var layer = 0; layer < layers; layer++) {
      final top = layer == _shadows.length;
      final half = (thick + (top ? 0 : _shadows[layer])) / 2;
      final off = top ? Offset.zero : _fall;
      for (final line in lines) {
        final n = line.length ~/ 2;
        final closed = line[0] == line[n * 2 - 2] && line[1] == line[n * 2 - 1];
        var along = 0.0;
        for (var i = 0; i < n; i++) {
          final x = line[i * 2], y = line[i * 2 + 1];
          final b = i > 0 ? i - 1 : (closed ? n - 2 : 0);
          final a = i < n - 1 ? i + 1 : (closed ? 1 : n - 1);
          var dx = line[a * 2] - line[b * 2];
          var dy = line[a * 2 + 1] - line[b * 2 + 1];
          final l = math.sqrt(dx * dx + dy * dy);
          (dx, dy) = l < 1e-6 ? (1, 0) : (dx / l, dy / l);
          if (i > 0) {
            final sx = x - line[i * 2 - 2], sy = y - line[i * 2 - 1];
            along += math.sqrt(sx * sx + sy * sy);
          }
          for (final side in const [-1, 1]) {
            place[v * 2] = x - dy * half * side + off.dx;
            place[v * 2 + 1] = y + dx * half * side + off.dy;
            from[v * 2] = along * strip.height / thick;
            from[v * 2 + 1] = side < 0 ? 0 : strip.height.toDouble();
            colour[v++] = !seen
                ? 0x01FFFFFF
                : top
                ? 0xFFFFFFFF
                : _dark;
          }
          if (i == 0) continue;
          for (final k in const [-4, -3, -2, -2, -3, -1]) {
            order[o++] = v + k;
          }
        }
      }
    }
    final t1 = now();
    final made = ui.Vertices.raw(
      VertexMode.triangles,
      place,
      textureCoordinates: from,
      colors: colour,
      indices: order,
    );
    tFill = t1 - t0;
    tMake = now() - t1;
    return made;
  }

  void draw(Canvas canvas, ui.Vertices mesh) {
    final t = now();
    canvas.drawVertices(mesh, BlendMode.modulate, _paint);
    part(tStep, nStep, tFill, 0, tMake, now() - t);
    tStep = nStep = tFill = tMake = 0;
  }

  /// [line] with a soft point between every two of its own.
  static Float32List smooth(Float32List line) {
    final n = line.length ~/ 2, out = Float32List((n * 2 - 1) * 2);
    for (var i = 0; i < n; i++) {
      for (var c = 0; c < 2; c++) {
        out[i * 4 + c] = line[i * 2 + c];
        if (i == n - 1) continue;
        final before = line[math.max(0, i - 1) * 2 + c];
        final after = line[math.min(n - 1, i + 2) * 2 + c];
        out[i * 4 + 2 + c] =
            (9 * (line[i * 2 + c] + line[i * 2 + 2 + c]) - before - after) / 16;
      }
    }
    return out;
  }

  void dispose() => _paint.shader?.dispose();
}
