import 'dart:ui' as ui;

import 'package:flutter/animation.dart';

import 'rope_painter.dart';
import 'rope_ribbon.dart';
import 'vote_rope.dart';

/// One throw and one end that nobody sees. A browser makes code ready when it
/// first runs, which would cost the first real throw its first frame: so it
/// runs once before, a little in each frame.
class RopeRehearsal {
  RopeRehearsal(this._ribbon);

  /// Once is enough for as long as the page is open.
  static bool done = false;

  static const _card = Rect.fromLTWH(20, 300, 80, 110);
  static const _board = Size(400, 700);
  static const _steps = 36, _home = 30, _aFrame = 2;

  final RopeRibbon _ribbon;
  final _rope = VoteRope(
    nail: const Offset(200, 20),
    rest: const Offset(200, 60),
  );
  late final _painter = VoteRopePainter(_rope, _ribbon);
  int _step = 0;

  /// The next little part; the last one sets [done].
  void next() {
    if (_step == 0) _rope.throwTo(_card, lean: .05);
    for (var i = 0; i < _aFrame && _step < _steps; i++, _step++) {
      if (_step == _home) _rope.home();
      _rope.tick(1 / 60);
      _unseen(_painter.paint);
    }
    if (_step < _steps) return;
    final hanged = HangedRopesPainter(
      cards: const [_card],
      leans: const [.05],
      top: 0,
      middle: 200,
      pull: const AlwaysStoppedAnimation(.3),
      ribbon: _ribbon,
    );
    _unseen(hanged.paint);
    hanged.dispose();
    done = true;
  }

  void _unseen(void Function(ui.Canvas, Size) paint) {
    final recorder = ui.PictureRecorder();
    paint(ui.Canvas(recorder), _board);
    recorder.endRecording().dispose();
  }

  void dispose() {
    _painter.dispose();
    _rope.dispose();
  }
}
