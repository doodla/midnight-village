import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'rope_ribbon.dart';
import 'vote_rope.dart';

/// Draws the rope of the vote; nothing while its coil hangs on the nail.
class VoteRopePainter extends CustomPainter {
  VoteRopePainter(this.rope, this.ribbon) : super(repaint: rope);

  final VoteRope rope;
  final RopeRibbon ribbon;
  ui.Vertices? _last;

  @override
  void paint(Canvas canvas, Size size) {
    final seen = rope.size >= .05;
    // once before the first throw, unseen: the art is sent up then
    if (!seen && _last != null) return;
    final mesh = ribbon.mesh(seen: seen, [
      RopeRibbon.smooth(rope.line),
      // smaller than its own thickness it is no noose yet
      if (rope.size > .25) rope.noose,
    ]);
    ribbon.draw(canvas, mesh);
    _last?.dispose();
    _last = mesh;
  }

  void dispose() => _last?.dispose();

  @override
  bool shouldRepaint(VoteRopePainter old) =>
      old.rope != rope || old.ribbon != ribbon;
}

/// The end's ropes: one round each hanged card, straight up to [top]. Made
/// once, with the painter: make it before they are wanted. While [pull] goes from 0 (loose) to 1 (tight) they are only moved,
/// [rise] px, and whoever draws the card moves it with them. No clock here.
class HangedRopesPainter extends CustomPainter {
  HangedRopesPainter({
    required this.cards,
    required this.leans,
    required this.top,
    required this.middle,
    required this.pull,
    required this.ribbon,
  }) : super(repaint: pull) {
    _mesh = _make();
  }

  final List<Rect> cards;
  final List<double> leans;
  final double top;

  /// The middle of the board: each rope comes down on that side of its card,
  /// so that it hangs beside the friends above and never over them.
  final double middle;
  final ValueListenable<double> pull;
  final RopeRibbon ribbon;
  late final ui.Vertices _mesh;

  /// How far up a card and its rope are at [pull]: thrown 14 px as the rope
  /// snaps tight, then 2 px higher than they lay.
  static double rise(double pull) {
    const firm = 20.5, damp = .3, wave = 19.55, seconds = .7;
    if (pull <= 0) return 0;
    if (pull >= 1) return 2;
    final t = pull * seconds, dies = math.exp(-damp * firm * t);
    return 2 * (1 - dies * math.cos(wave * t)) +
        420 / wave * dies * math.sin(wave * t);
  }

  ui.Vertices _make() {
    final lines = <Float32List>[];
    for (final (i, card) in cards.indexed) {
      final half = Offset(
        card.width / 2 + ribbon.thick * .5,
        card.height / 2 + ribbon.thick * .45,
      );
      final cos = math.cos(leans[i]), sin = math.sin(leans[i]);
      Offset put(Offset e) =>
          card.center +
          Offset(e.dx * cos - e.dy * sin, e.dx * sin + e.dy * cos);
      const loops = VoteRope.loops;
      final noose = Float32List((loops + 1) * 2);
      for (var k = 0; k <= loops; k++) {
        final at = put(VoteRope.edgeOf(k % loops / loops, half, 0));
        noose[k * 2] = at.dx;
        noose[k * 2 + 1] = at.dy;
      }
      final end = put(
        Offset(card.center.dx < middle ? half.dx : -half.dx, -half.dy * .25),
      );
      // longer than the board: moved, it never shows its cut end
      lines
        ..add(Float32List.fromList([end.dx, top - 24, end.dx, end.dy]))
        ..add(noose);
    }
    return ribbon.mesh(lines);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (cards.isEmpty) return;
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, top, size.width, size.height))
      ..translate(0, -rise(pull.value));
    ribbon.draw(canvas, _mesh);
    canvas.restore();
  }

  void dispose() => _mesh.dispose();

  @override
  bool shouldRepaint(HangedRopesPainter old) =>
      !listEquals(old.cards, cards) || old.pull != pull || old.ribbon != ribbon;
}
