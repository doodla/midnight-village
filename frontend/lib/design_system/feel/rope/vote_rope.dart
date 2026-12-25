import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../paper/lab.dart';

/// The vote as ONE rope: it hangs from its nail, has weight, is thrown over a
/// card and pulled shut round it. Nothing here is an animation: it is told
/// where the noose is wanted ([throwTo], [hold], [letGo]) and moves there.
///
/// It knows nothing of the game and draws nothing. It asks for frames
/// ([moving]) only until it hangs still.
class VoteRope extends ChangeNotifier {
  VoteRope({required this.nail, required this.rest, this.still = false})
    : _mx = _Spring(rest.dx),
      _my = _Spring(rest.dy) {
    for (var i = 0; i < links; i++) {
      final t = i / (links - 1);
      line[i * 2] = nail.dx + (_mx.at - nail.dx) * t;
      line[i * 2 + 1] = nail.dy + (_my.at - nail.dy) * t;
    }
    _was.setAll(0, line);
    _follow(0);
  }

  static const links = 26;
  static const loops = 44;

  static const _gravity = 1500.0;
  static const _air = 1.6; // drag, 1/s
  static const _throw = 150.0; // how fast the noose flies to a card
  static const _damp = .78; // and how much it overshoots (1: not at all)
  static const _slack = 34.0; // rope left hanging, px
  static const _haul = 15.0; // how fast the rest is hauled in, 1/s
  static const _wide = .42; // how wide the noose stands open
  static const _shut = 210.0; // how firmly it closes
  static const _calm = 3.0; // how soon its swing dies down, 1/s²
  static const _seen = .04; // px a step: slower than this nobody sees it move
  static const _step = 1 / 240;
  static final _passes = passes(26);

  final Offset nail;

  /// Where the noose hangs while nobody is chosen.
  final Offset rest;

  /// Reduce motion: it is where it is wanted at once.
  final bool still;

  /// Two numbers a point: the rope from its nail to the noose, and the noose
  /// once round.
  final Float32List line = Float32List(links * 2);
  final Float32List noose = Float32List((loops + 1) * 2);
  final Float32List _was = Float32List(links * 2);
  final Float32List _speed = Float32List(loops * 2);

  // the noose's middle; 0 on its nail to 1 round a card; how open it stands
  final _Spring _mx, _my;
  final _size = _Spring(0), _open = _Spring(1);
  double _side = 0, _tilt = 0, _length = 60, _left = 0;
  bool _far = true;
  int _quiet = 8; // it hangs still until it is thrown
  double _hung = 0; // s since it closed round its card, or left for its nail

  Offset? _finger;
  Rect? _card;
  double _lean = 0;
  Size _round = Size.zero;

  /// How much of the noose is there: 0 while the coil hangs on its nail.
  double get size => _size.at;

  /// It hangs from a finger, or flies: it is drawn over the cards.
  bool get overCards => _finger != null || _size.at > .02 && _open.at > .3;

  bool get moving => _quiet < 8;

  /// Lies round the card it was thrown to.
  bool get shut => _card != null && _finger == null && _open.at < .06;

  /// Over [card] as it lies on the board, leaning by [lean] radians.
  void throwTo(Rect card, {double lean = 0}) {
    _finger = null;
    _card = card;
    _lean = lean;
    _round = card.size;
    _wake();
  }

  /// In a finger, [card] the size it stands open for.
  void hold(Offset finger, Size card) {
    _finger = finger;
    _round = card;
    _wake();
  }

  /// Back to the card it lay round, or to its nail.
  void letGo() {
    _finger = null;
    _wake();
  }

  /// Off its card, back to its nail.
  void home() {
    _finger = null;
    _card = null;
    _wake();
  }

  void _wake() {
    _quiet = 0;
    _hung = 0;
    if (still) _arrive();
    notifyListeners();
  }

  void _arrive() {
    final want = _finger ?? _card?.center ?? rest;
    _mx.stand(want.dx);
    _my.stand(want.dy);
    _size.stand(_card != null || _finger != null ? 1 : 0);
    _open.stand(_card != null || _finger != null ? 0 : 1);
    _tilt = _lean;
    _side = _mx.at < nail.dx ? 1 : -1;
    _far = true;
    _follow(0);
    final end = _end();
    for (var i = 0; i < links; i++) {
      final t = i / (links - 1);
      line[i * 2] = nail.dx + (end.dx - nail.dx) * t;
      line[i * 2 + 1] = nail.dy + (end.dy - nail.dy) * t;
    }
    _was.setAll(0, line);
    _quiet = 8;
  }

  /// [dt] seconds later, however many frames that was.
  void tick(double dt) {
    if (still || !moving) return;
    _left = math.min(_left + math.max(dt, 0), .05);
    var most = 0.0;
    final t0 = now();
    while (_left >= _step) {
      _left -= _step;
      most = _hang(_step);
      nStep++;
    }
    tStep += now() - t0;
    final speed =
        _mx.speed.abs() +
        _my.speed.abs() +
        (_size.speed.abs() + _open.speed.abs()) * 60;
    _quiet = _finger == null && speed < 6 && most < _seen ? _quiet + 1 : 0;
    notifyListeners();
  }

  double _hang(double h) {
    final held = _finger != null, on = held || _card != null;
    final want = _finger ?? _card?.center ?? rest;
    final firm = held ? 900.0 : (on ? _throw : 90.0);
    final damp = !held && on ? _damp : 1.0;
    _mx.go(want.dx, firm, damp, h);
    _my.go(want.dy, firm, damp, h);
    _size.go(on ? 1 : 0, on ? 120 : 260, 1, h);
    final near = on && !held && (want - Offset(_mx.at, _my.at)).distance < 16;
    _open.go(near ? 0 : 1, near ? _shut : 150, near ? .62 : 1, h);
    _side += ((_mx.at < nail.dx ? 1 : -1) - _side) * math.min(1, h * 11);
    _tilt += ((near ? _lean : 0) - _tilt) * math.min(1, h * 12);
    if (!held && (near || !on)) _hung += h;
    _follow(h);
    final end = _end(), far = (end - nail).distance;
    final hangs = far + _slack * _size.at.clamp(0.0, 1.0);
    _length = math.max(
      far * 1.002,
      _length + (hangs - _length) * math.min(1, h * _haul),
    );
    return _fall(h, end);
  }

  /// The rope itself: it falls, and does not stretch. How far a point of it
  /// went, px.
  double _fall(double h, Offset end) {
    final link = _length / (links - 1),
        drag = math.exp(-_air * h * (1 + _calm * _hung * _hung));
    for (var k = 2; k < links * 2 - 2; k++) {
      final was = line[k];
      line[k] += (was - _was[k]) * drag + (k.isOdd ? _gravity * h * h : 0);
      _was[k] = was;
    }
    line[0] = nail.dx;
    line[1] = nail.dy;
    line[links * 2 - 2] = end.dx;
    line[links * 2 - 1] = end.dy;
    for (var pass = 0; pass < _passes; pass++) {
      for (var f = 0; f < links - 1; f++) {
        final i = pass.isOdd ? links - 2 - f : f, a = i * 2, b = a + 2;
        final dx = line[b] - line[a], dy = line[b + 1] - line[a + 1];
        final l = math.sqrt(dx * dx + dy * dy);
        if (l < 1e-6) continue;
        final first = i == 0, last = i == links - 2;
        final off = (l - link) / l, share = first || last ? off : off * .5;
        if (!first) {
          line[a] += dx * share;
          line[a + 1] += dy * share;
        }
        if (!last) {
          line[b] -= dx * share;
          line[b + 1] -= dy * share;
        }
      }
    }
    var most = 0.0;
    for (var k = 2; k < links * 2 - 2; k++) {
      most = math.max(most, (line[k] - _was[k]).abs());
    }
    return most;
  }

  /// The noose trails its own middle: every point hurries after its place.
  void _follow(double h) {
    final cos = math.cos(_tilt), sin = math.sin(_tilt);
    final open = _open.at.clamp(0.0, 1.0);
    final bite = _open.at < 0 ? 1 + math.max(_open.at, -.12) * .35 : 1.0;
    final half = Offset(_round.width, _round.height) * .5 * _size.at;
    for (var i = 0; i < loops; i++) {
      final e = edgeOf(i / loops, half, open);
      final x = _mx.at + (e.dx * cos - e.dy * sin) * bite;
      final y = _my.at + (e.dx * sin + e.dy * cos) * bite + open * 4;
      final k = i * 2;
      if (_far) {
        noose[k] = x;
        noose[k + 1] = y;
        _speed[k] = _speed[k + 1] = 0;
        continue;
      }
      _speed[k] += ((x - noose[k]) * 1500 - (_speed[k] - _mx.speed) * 46) * h;
      _speed[k + 1] +=
          ((y - noose[k + 1]) * 1500 - (_speed[k + 1] - _my.speed) * 46) * h;
      noose[k] += _speed[k] * h;
      noose[k + 1] += _speed[k + 1] * h;
    }
    noose[loops * 2] = noose[0];
    noose[loops * 2 + 1] = noose[1];
    _far = false;
  }

  /// One point of the noose, [u] once round: a card's own edge when it is
  /// shut, a loose loop when it is [open].
  static Offset edgeOf(double u, Offset half, double open) {
    final t = u * math.pi * 2, bend = .24 + .76 * open;
    double way(double v) => v.sign * math.pow(v.abs(), bend);
    final wide = 1 + _wide * open;
    return Offset(
      way(math.cos(t)) * half.dx * wide,
      way(math.sin(t)) * half.dy * wide * (1 + .1 * open),
    );
  }

  /// Where the rope is tied to the noose: a point of the noose itself, on the
  /// side towards the nail, passing over the top on its way across.
  Offset _end() {
    final around = math.atan2(-(.25 + .7 * (1 - _side.abs())), _side);
    final u = (around / (math.pi * 2) % 1) * loops;
    final i = u.floor() % loops, t = u - u.floor();
    double at(int c) =>
        noose[i * 2 + c] + (noose[i * 2 + 2 + c] - noose[i * 2 + c]) * t;
    return Offset(at(0), at(1));
  }
}

class _Spring {
  _Spring(this.at);

  double at;
  double speed = 0;

  void go(double to, double firm, double damp, double h) {
    speed += ((to - at) * firm - speed * 2 * math.sqrt(firm) * damp) * h;
    at += speed * h;
  }

  void stand(double to) {
    at = to;
    speed = 0;
  }
}
