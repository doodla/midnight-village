import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'lab.dart';
import 'paper_sheet.dart';

/// Your own card in your hand: what a finger on it does, and where the card is.
///
/// * a tap takes it up, face to you, for [readingTime]; then it closes itself
/// * a hold keeps it up for as long as the finger stays
/// * a drag folds its edge over, name and picture on it, and takes it along
/// * let go, it turns face down and goes back to its place
///
/// It knows nothing of the game: it says [onSeen] and [onClosed].
class PaperHand extends ChangeNotifier {
  PaperHand({
    required this.stage,
    required this.place,
    required this.top,
    required this.bottom,
    required this.readingTime,
    this.still = false,
    this.onSeen,
    this.onClosed,
  }) {
    final ratio = place.height / place.width;
    big = math.min(stage.width * .56, (bottom - top) * .66 / ratio);
    sheet = PaperSheet(big, big * ratio);
    _x = _toX = place.center.dx;
    _y = _toY = place.center.dy;
    _s = _toS = place.width / big;
  }

  static const _rest = .16; // s until a finger that rests takes it up
  static const _slop = 8.0;
  static const _open = .88; // how far over an edge goes, of the way
  static const _gain = 1.35; // paper moved for finger moved
  static const _lean = .09;
  static const _nod = .62; // s the lift by itself takes
  static const _crack = .36; // and how far it opens
  static const _step = 1 / 300;

  final Size stage;

  /// Where the card lies on the board.
  final Rect place;
  final double top;
  final double bottom;
  final Duration readingTime;

  /// Reduce motion: the card is open or closed at once, for as long.
  final bool still;
  final VoidCallback? onSeen;
  final VoidCallback? onClosed;

  late final double big;
  late final PaperSheet sheet;
  late double _x, _y, _s, _toX, _toY, _toS;

  Offset? _down;
  double _age = 0;
  double _left = 0;
  double? _nodding;
  Timer? _reading;
  bool _kept = false;
  bool _seen = false;
  bool _whole = false;
  bool _bottom = false;
  bool _awake = false;
  int _quiet = 0;

  /// It is off its place: the board leaves its own picture of it out.
  bool get awake => _awake;

  /// Something moves: it needs the next frame.
  bool get moving => _awake && _quiet < 6;

  bool get seen => _seen;

  /// Held up whole, or by an edge; and by which edge.
  bool get whole => _whole;
  bool get byBottom => _bottom;

  Offset get at => Offset(_x, _y);
  double get scale => _s;

  void _aim(double x, double y, double s) {
    _toX = x;
    _toY = y;
    _toS = s;
  }

  void _wake() {
    _quiet = 0;
    if (_awake) return notifyListeners();
    sheet.lay();
    _awake = true;
    _left = 0;
    notifyListeners();
  }

  void down(Offset at) {
    if (_nodding != null) _let();
    if (_down != null) {
      if (_reading != null) {
        _kept = true;
        _reading!.cancel();
      }
      return;
    }
    _seen = false;
    _down = at;
    _age = 0;
    _aim(place.center.dx, place.center.dy - sheet.height * .12, _s * 1.35);
    if (still) _take();
    _wake();
  }

  void move(Offset at) {
    final from = _down;
    if (from == null || _nodding != null || _reading != null || still) {
      return;
    }
    final d = at - from;
    if (sheet.finger == null && d.distance > _slop) {
      _peel(bottom: d.dy <= d.dx.abs() * .5);
    }
    _pull(d);
    _wake();
  }

  void up() {
    if (_down == null || _nodding != null) return;
    if (_reading != null) {
      if (_kept) close();
      return;
    }
    if (still ? _age > _rest : sheet.finger != null) return close();
    if (!still) _take();
    _kept = false;
    _reading = Timer(readingTime, close);
    _wake();
  }

  /// The edge lifts by itself, once, and falls back.
  void nod() {
    if (_awake || still) return;
    _down = place.center;
    _wake();
    _peel(bottom: true);
    _nodding = 0;
  }

  /// For a screen reader, which has no finger to rest: opened, it stays open
  /// until it is put down.
  void toggle() {
    if (_down != null) return close();
    down(place.center);
    if (!still) _take();
    _kept = true;
  }

  /// Its arithmetic done once before a finger needs it.
  void warm() {
    if (_awake || noSums) return;
    sheet.finger = PaperFinger.edge(sheet, bottom: true)..y = 0;
    for (var i = 0; i < 40; i++) {
      sheet.step(_step);
    }
    sheet.lay();
  }

  void close() {
    if (_down == null) return;
    final told = _nodding == null;
    _let();
    if (told && _seen) onClosed?.call();
    _wake();
  }

  void _let() {
    _reading?.cancel();
    _reading = null;
    _nodding = null;
    _down = null;
    sheet.finger = null;
    _aim(place.center.dx, place.center.dy, place.width / big);
    if (still) _arrive();
  }

  void _arrive() {
    _x = _toX;
    _y = _toY;
    _s = _toS;
  }

  void _take() {
    _whole = true;
    sheet.finger = PaperFinger.whole(sheet);
    const s = 1.12;
    _aim(stage.width / 2, (top + bottom) / 2 + sheet.height * .5 * s, s);
    if (still) _arrive();
  }

  void _peel({required bool bottom}) {
    _whole = false;
    _bottom = bottom;
    sheet.finger = PaperFinger.edge(sheet, bottom: bottom);
  }

  void _pull(Offset d) {
    final f = sheet.finger;
    if (f == null || f.whole) return;
    final reach = PaperFinger.travel(sheet);
    final t = math.min(d.distance * _gain, reach * _open);
    final edge = (_bottom ? .44 : -.44) * sheet.height;
    final y = t * (_bottom ? -1 : 1);
    f.x = (d.dx * .4).clamp(-big * _lean, big * _lean);
    f.y = edge + y;
    // the rest of the way takes the card along, inside the screen
    final half = Offset(big / 2 + 6, sheet.height / 2);
    final from = _down!;
    _aim(
      (from.dx + d.dx - f.x).clamp(half.dx, stage.width - half.dx),
      (from.dy + d.dy - y - edge).clamp(
        top + half.dy,
        stage.height - half.dy - 4,
      ),
      1,
    );
  }

  /// [dt] seconds later, however many frames that was.
  void tick(double dt) {
    if (!_awake) return;
    if (still) return _stand(dt);
    final late = dt.clamp(0.0, .05);
    _age += late;
    final nodding = _nodding;
    if (nodding != null) {
      final a = (nodding + late) / _nod;
      if (a >= 1) {
        _let();
      } else {
        _nodding = nodding + late;
        final reach = PaperFinger.travel(sheet) * _crack / _gain;
        _pull(Offset(0, -reach * math.pow(math.sin(math.pi * a), .7)));
      }
    } else if (_down != null && sheet.finger == null && _age > _rest) {
      _take();
    }
    _look();
    _left = math.min(_left + late, .05);
    final t0 = now();
    while (_left >= _step) {
      _left -= _step;
      if (!noStep && !empty) sheet.step(_step);
      nStep++;
    }
    tStep += now() - t0;
    final k = 1 - math.exp(-late * 15);
    _x += (_toX - _x) * k;
    _y += (_toY - _y) * k;
    _s += (_toS - _s) * k;
    final off = (_toX - _x).abs() + (_toY - _y).abs() + (_toS - _s).abs() * big;
    if (_down == null && !sheet.homing && off < 1.5) {
      _awake = false;
      _arrive();
    }
    // at rest under a resting finger it asks for no more pictures
    final rests = !sheet.moving && off < .3 && _nodding == null;
    _quiet = rests && sheet.finger != null && _seen ? _quiet + 1 : 0;
    notifyListeners();
  }

  void _stand(double dt) {
    _age += dt;
    final open = _down != null;
    if (open != sheet.faceUp) open ? sheet.show() : sheet.lay();
    _awake = open;
    // the frames a resting finger needs to be told from a tap
    _quiet = _age > _rest ? 6 : 0;
    if (open && !_seen) {
      _seen = true;
      onSeen?.call();
    }
    notifyListeners();
  }

  void _look() {
    final f = sheet.finger;
    if (_seen || f == null || _nodding != null) return;
    if (f.whole ? f.age > PaperSheet.turn && sheet.faceUp : f.opened > .6) {
      _seen = true;
      onSeen?.call();
    }
  }

  @override
  void dispose() {
    _reading?.cancel();
    super.dispose();
  }
}
