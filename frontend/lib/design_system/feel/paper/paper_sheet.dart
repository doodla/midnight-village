import 'dart:math' as math;
import 'dart:typed_data';

import 'lab.dart';

/// One card as a sheet of paper: a net of points with weight, a table under
/// it and a hand on it. Nothing in it is an animation, and nothing in it knows
/// the game or draws. Lengths are px, times seconds; z is up from the table.
class PaperSheet {
  PaperSheet(this.width, this.height) {
    _join();
    lay();
  }

  static const across = 10;
  static const down = 14;
  static const points = across * down;

  static const _gravity = 3000.0;
  static const _bend = .23; // how stiff the paper is, 0..1 per pass
  static const _held =
      .66; // the same, once it is off the table and in the hand
  static const _air = 5.0; // drag flat-on, 1/s
  static const _slip = .10; // how much of a slide the table takes per step
  static const _still =
      .45; // slower than this per step (px) the table holds it
  static const _pinch = .66; // how firmly the finger rolls an edge over
  static const _draw = .82; // and how firmly it draws it along, both per pass
  static const _curl = .42; // how wide it curls at the fold, in card widths
  static const _carry = 420.0; // how firmly a hand holds it up to be read
  static const _home = 70.0; // how firmly a hand squares it back to its place
  static const _wait = .18; // s it lies before that
  static final _passes = passes(2);

  /// Seconds a hand takes to turn it over.
  static const turn = .24;

  final double width;
  final double height;

  /// Three numbers a point: where it is, and which way the paper faces there.
  final Float32List at = Float32List(points * 3);
  final Float32List facing = Float32List(points * 3);
  final Float32List _was = Float32List(points * 3);
  final Float32List _speed = Float32List(points * 3);

  late final Int32List _a;
  late final Int32List _b;
  late final Float64List _length;
  late final Float64List _kind;

  PaperFinger? finger;
  double _taut = 0;
  double _free = 9;
  double _over = 0;
  bool _homing = false;
  bool _fast = false;

  /// It is on its way back to its place.
  bool get homing => _homing;

  /// Something still moves by more than a hair.
  bool get moving => _fast;

  static double _u(int i) => i / (across - 1) - .5;
  static double _v(int j) => j / (down - 1) - .5;

  void _join() {
    final a = <int>[], b = <int>[];
    final length = <double>[], kind = <double>[];
    final dx = width / (across - 1), dy = height / (down - 1);
    void join(int i, int j, int c, int d, double k) {
      if (c < 0 || c >= across || d >= down) return;
      a.add((j * across + i) * 3);
      b.add((d * across + c) * 3);
      final x = (c - i) * dx, y = (d - j) * dy;
      length.add(math.sqrt(x * x + y * y));
      kind.add(k);
    }

    for (var j = 0; j < down; j++) {
      for (var i = 0; i < across; i++) {
        // the paper itself, which does not stretch
        join(i, j, i + 1, j, 1);
        join(i, j, i, j + 1, 1);
        join(i, j, i + 1, j + 1, .8);
        join(i, j, i - 1, j + 1, .8);
        // and its stiffness, which only pushes apart
        join(i, j, i + 2, j, 0);
        join(i, j, i, j + 2, 0);
        join(i, j, i + 4, j, -1);
        join(i, j, i, j + 4, -1);
        join(i, j, i + 3, j + 3, -1);
        join(i, j, i - 3, j + 3, -1);
      }
    }
    _a = Int32List.fromList(a);
    _b = Int32List.fromList(b);
    _length = Float64List.fromList(length);
    _kind = Float64List.fromList(kind);
  }

  /// Flat on the table, face down, at rest.
  void lay() {
    for (var j = 0, k = 0; j < down; j++) {
      for (var i = 0; i < across; i++, k += 3) {
        at[k] = _u(i) * width;
        at[k + 1] = _v(j) * height;
        at[k + 2] = math.sin(i * 1.3 + j * .7) * .05;
      }
    }
    _speed.fillRange(0, _speed.length, 0);
    _was.setAll(0, at);
    _taut = _over = 0;
    _free = 9;
    _homing = _fast = false;
    finger = null;
    _face();
  }

  /// Where a hand holds it to be read, without the way there.
  void show() {
    lay();
    for (var j = 0, k = 0; j < down; j++) {
      for (var i = 0; i < across; i++, k += 3) {
        at[k + 1] = -height * .5 - _v(j) * height;
        at[k + 2] = _readHigh;
      }
    }
    _was.setAll(0, at);
    _face();
  }

  static const _readHigh = 110.0;

  bool get faceUp {
    var z = 0.0;
    for (var k = 2; k < facing.length; k += 3) {
      z += facing[k];
    }
    return z < 0;
  }

  void _face() {
    final p = at, n = facing;
    for (var j = 0; j < down; j++) {
      for (var i = 0; i < across; i++) {
        final a = (j * across + (i > 0 ? i - 1 : 0)) * 3;
        final b = (j * across + (i < across - 1 ? i + 1 : i)) * 3;
        final c = ((j > 0 ? j - 1 : 0) * across + i) * 3;
        final d = ((j < down - 1 ? j + 1 : j) * across + i) * 3;
        final ax = p[b] - p[a], ay = p[b + 1] - p[a + 1];
        final az = p[b + 2] - p[a + 2], bx = p[d] - p[c];
        final by = p[d + 1] - p[c + 1], bz = p[d + 2] - p[c + 2];
        final x = ay * bz - az * by, y = az * bx - ax * bz;
        final z = ax * by - ay * bx;
        var l = math.sqrt(x * x + y * y + z * z);
        if (l == 0) l = 1;
        final k = (j * across + i) * 3;
        n[k] = x / l;
        n[k + 1] = y / l;
        n[k + 2] = z / l;
      }
    }
  }

  /// Each point is drawn to its own place, and because paper does not stretch
  /// a card lying face up has to turn over to get there. Held up to be read
  /// ([shown], seconds so far) it is the same rule with another place.
  void _carryTo(double h, double shown) {
    final p = at, v = _speed;
    final show = shown > 0;
    if (show) {
      _over = 0;
    } else if (_over == 0 && faceUp) {
      _over = 1e-4;
    }
    var over = show ? 0.0 : _over;
    final k = show || over > 0 ? _carry : _home;
    final damp = 1.7 * math.sqrt(k);
    if (!show) _free += h;
    if (over > 0) {
      _over += h;
      if (_over > turn * 2.2) _over = 0;
      over = math.max(over, 1e-4);
    }
    if (!show && over == 0 && _free < _wait) {
      _homing = true;
      return;
    }
    final hand = show || over > 0;
    final q = show
        ? math.pi * math.min(1, shown / turn)
        : over > 0
        ? math.pi * math.max(0, 1 - over / turn)
        : 0.0;
    final m = math.cos(q), s = math.sin(q);
    final z0 = hand ? (show ? 30 : 3) + height * .5 * s + 40 * (1 - m) : 0.0;
    final oy = hand ? -height * .25 * (1 - m) : 0.0;
    var far = 0.0;
    for (var j = 0, i3 = 0; j < down; j++) {
      final l = _v(j) * height, b = l * m;
      for (var i = 0; i < across; i++, i3 += 3) {
        final x = _u(i) * width - p[i3], y = oy + b - p[i3 + 1];
        far = math.max(far, math.max(x.abs(), y.abs()));
        v[i3] += (x * k - v[i3] * damp) * h;
        v[i3 + 1] += (y * k - v[i3 + 1] * damp) * h;
        if (hand) {
          v[i3 + 2] +=
              _gravity * h +
              ((z0 + l * s - p[i3 + 2]) * k - v[i3 + 2] * damp) * h;
        }
      }
    }
    _homing = show || _over > 0 || far > 1.2;
  }

  /// One small step of [h] seconds.
  void step(double h) {
    final f = finger;
    f?._tick(h);
    if (f != null) {
      _free = _over = 0;
      _homing = true;
      if (f.whole) _carryTo(h, f._age);
    } else if (_homing) {
      _carryTo(h, 0);
    }
    if (f == null && !_homing && !_fast) return;
    final p = at, q = _was, v = _speed, n = facing;
    final grip = f != null && f._grips, hand = f != null && f.whole;
    final air = math.min(1.0, _air * h);
    for (var k = 0; k < p.length; k += 3) {
      var x = v[k], y = v[k + 1], z = v[k + 2] - _gravity * h;
      final d = (x * n[k] + y * n[k + 1] + z * n[k + 2]) * air;
      x -= n[k] * d;
      y -= n[k + 1] * d;
      z -= n[k + 2] * d;
      v[k] = x;
      v[k + 1] = y;
      v[k + 2] = z;
      q[k] = p[k];
      q[k + 1] = p[k + 1];
      q[k + 2] = p[k + 2];
      p[k] += x * h;
      p[k + 1] += y * h;
      p[k + 2] += z * h;
    }
    // while an edge is lifted, the other hand keeps down what lies beyond the fold
    var pinFrom = points, pinTo = 0;
    if (grip) {
      final reach = f._way * .5 + width * _curl;
      for (var j = 0; j < down; j++) {
        if ((j / (down - 1) - f._v) * height * f._in <= reach) continue;
        pinFrom = math.min(pinFrom, j * across);
        pinTo = math.max(pinTo, (j + 1) * across);
      }
    }
    _taut += ((hand ? 1 : 0) - _taut) * h * 7;
    if (hand) _taut = 1;
    final near = _bend + (_held - _bend) * _taut;
    for (var pass = 0; pass < _passes; pass++) {
      if (f != null && !f.whole) f._pull(p);
      _relax(p, near * .5);
      for (var k = 0; k < p.length; k += 3) {
        if (p[k + 2] >= 0) continue;
        p[k + 2] = 0;
        if (grip) {
          p[k] = q[k];
          p[k + 1] = q[k + 1];
        }
      }
      for (var k = pinFrom * 3; k < pinTo * 3; k += 3) {
        p[k] = q[k];
        p[k + 1] = q[k + 1];
        p[k + 2] = math.max(0, q[k + 2]) * .9;
      }
    }
    var fast = false;
    final squared = hand || _over > 0 || f == null && _homing && _free > _wait;
    for (var k = 0; k < p.length; k += 3) {
      if (p[k + 2] <= .6) {
        final x = p[k] - q[k], y = p[k + 1] - q[k + 1];
        final s = squared
            ? 1.0
            : grip || x * x + y * y < _still * _still
            ? 0.0
            : 1 - _slip;
        p[k] = q[k] + x * s;
        p[k + 1] = q[k + 1] + y * s;
      }
      v[k] = (p[k] - q[k]) / h * .999;
      v[k + 1] = (p[k + 1] - q[k + 1]) / h * .999;
      v[k + 2] = (p[k + 2] - q[k + 2]) / h * .995;
      if (v[k].abs() + v[k + 1].abs() + v[k + 2].abs() > 14) fast = true;
    }
    _fast = fast;
    _face();
  }

  void _relax(Float32List p, double stiff) {
    final far = stiff * .6;
    for (var c = 0; c < _a.length; c++) {
      final a = _a[c], b = _b[c];
      final x = p[b] - p[a], y = p[b + 1] - p[a + 1], z = p[b + 2] - p[a + 2];
      final want = _length[c], t = _kind[c];
      final square = x * x + y * y + z * z;
      if (t <= 0 && square > want * want || square == 0) continue;
      final l = math.sqrt(square);
      final m = (l - want) / l * (t > 0 ? t * .5 : (t == 0 ? stiff : far));
      p[a] += x * m;
      p[a + 1] += y * m;
      p[a + 2] += z * m;
      p[b] -= x * m;
      p[b + 1] -= y * m;
      p[b + 2] -= z * m;
    }
  }
}

/// A finger on the paper: it either holds the [whole] card up, face to you, or
/// lifts the edge at the top or the bottom and rolls it over as it travels in.
class PaperFinger {
  PaperFinger.whole(this._sheet) : whole = true, _in = 0, _v = .5, _y0 = 0;

  PaperFinger.edge(this._sheet, {required bool bottom})
    : whole = false,
      _in = bottom ? -1 : 1,
      _v = bottom ? .94 : .06,
      _y0 = (bottom ? .44 : -.44) * _sheet.height {
    _touch();
  }

  /// How far the finger travels until the edge is all the way over.
  static double travel(PaperSheet sheet) => sheet.height * .44;

  final PaperSheet _sheet;
  final bool whole;
  final double _in;
  final double _v;
  final double _y0;

  final _under = <int>[];
  final _weight = <double>[];
  final _share = <double>[];
  final _rolled = <int>[];
  final _inwards = <double>[];
  final _sideways = <double>[];

  double x = 0;
  late double y = _y0;
  double _age = 0;
  double _z = 0;
  double _way = 0;
  double _roll = 0;
  double _dx = 0;
  double _dy = 0;

  /// How long it holds the card up, s.
  double get age => _age;

  /// How far over the edge is, 0 to 1.
  double get opened => (_way / travel(_sheet)).clamp(0, 1).toDouble();

  bool get _grips => !whole && _way > .02 * travel(_sheet);

  void _touch() {
    final s = _sheet, r = math.min(26.0, s.width * .2);
    var sum = 0.0;
    for (var j = 0; j < PaperSheet.down; j++) {
      for (var i = 0; i < PaperSheet.across; i++) {
        final a = PaperSheet._u(i) * s.width;
        final b = PaperSheet._v(j) * s.height - _y0;
        final k = (j * PaperSheet.across + i) * 3;
        final g = math.exp(-(a * a + b * b) / (r * r));
        if (g > .12) {
          _under.add(k);
          _weight.add(g);
          sum += g;
        }
        final o = b * _in;
        if (o < 12 && a * a + b * b < s.width * s.width * .16) {
          _rolled.add(k);
          _inwards.add(o);
          _sideways.add(a);
        }
      }
    }
    for (final g in _weight) {
      _share.add(g / sum);
    }
    final c = _middle(s.at);
    _dx = c.$1;
    _dy = c.$2 - _y0;
  }

  (double, double, double) _middle(Float32List p) {
    var x = 0.0, y = 0.0, z = 0.0;
    for (var i = 0; i < _under.length; i++) {
      final k = _under[i], m = _share[i];
      x += p[k] * m;
      y += p[k + 1] * m;
      z += p[k + 2] * m;
    }
    return (x, y, z);
  }

  static double _ease(double k, double to) {
    final q = (k / to).clamp(0.0, 1.0);
    return q * q * (3 - 2 * q);
  }

  void _tick(double h) {
    _age += h;
    if (whole) return;
    final length = travel(_sheet);
    _way = math.max(0, (y - _y0) * _in);
    final k = _way / length;
    _roll = math.pi * .96 * _ease(k, .62);
    final z = 4 + length * .42 * _ease(k, .35);
    _z += (z - _z) * math.min(1, h * 26);
  }

  void _pull(Float32List p) {
    final (cx, cy, cz) = _middle(p);
    if (_roll > .05) {
      final c = math.cos(_roll), s = math.sin(_roll);
      const pinch = PaperSheet._pinch;
      for (var i = 0; i < _rolled.length; i++) {
        final k = _rolled[i], o = _inwards[i];
        p[k] += (cx + _sideways[i] - p[k]) * pinch;
        p[k + 1] += (cy + _in * o * c - p[k + 1]) * pinch;
        p[k + 2] += (math.max(cz - o * s, 0) - p[k + 2]) * pinch;
      }
    }
    const pull = PaperSheet._draw;
    final x = (this.x + _dx - cx) * pull, y = (this.y + _dy - cy) * pull;
    final z = (_z - cz) * pull;
    for (var i = 0; i < _under.length; i++) {
      final k = _under[i], g = _weight[i];
      p[k] += x * g;
      p[k + 1] += y * g;
      p[k + 2] += z * g;
    }
  }
}
