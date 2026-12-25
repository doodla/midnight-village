import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/rope/rope_painter.dart';
import 'package:midnight_village/design_system/feel/rope/vote_rope.dart';

// The rope of the vote: wherever it is thrown it comes to lie round that card,
// hangs still, and then costs nothing.

const _nail = Offset(205, 150);
const _rest = Offset(205, 300);

Rect _card(double x, double y) =>
    Rect.fromCenter(center: Offset(x, y), width: 74, height: 90);

double _run(VoteRope rope, double seconds, {double frame = 1 / 60}) {
  var frames = 0;
  for (var t = 0.0; t < seconds; t += frame) {
    if (!rope.moving) break;
    rope.tick(frame);
    frames++;
  }
  return frames * frame;
}

Offset _middle(VoteRope rope) {
  var sum = Offset.zero;
  for (var i = 0; i < VoteRope.loops; i++) {
    sum += Offset(rope.noose[i * 2], rope.noose[i * 2 + 1]);
  }
  return sum / VoteRope.loops.toDouble();
}

void main() {
  for (final frame in [1 / 120, 1 / 60, 1 / 25]) {
    test('thrown from card to card it lies round each, then rests, at '
        '${(1 / frame).round()} pictures a second', () {
      final rope = VoteRope(nail: _nail, rest: _rest);
      final chance = math.Random(3);
      for (var i = 0; i < 8; i++) {
        final card = _card(
          chance.nextBool() ? 60 : 350,
          180 + chance.nextDouble() * 500,
        );
        rope.throwTo(card, lean: (chance.nextDouble() - .5) * .1);
        expect(rope.moving, isTrue);
        _run(rope, 1, frame: frame);
        expect(rope.shut, isTrue, reason: 'card $i');
        expect((_middle(rope) - card.center).distance, lessThan(3));
        final took = _run(rope, 8, frame: frame);
        expect(took, lessThan(2.6), reason: 'it comes to rest');
        expect(rope.line.every((v) => v.isFinite), isTrue);
        expect(rope.line[0], _nail.dx);
        expect(rope.line[1], _nail.dy);
      }
      rope.dispose();
    });
  }

  test('it asks for no frame before it is thrown', () {
    final rope = VoteRope(nail: _nail, rest: _rest);
    expect(rope.moving, isFalse);
    expect(rope.overCards, isFalse);
    rope.dispose();
  });

  test('off its card it goes home, and rests there', () {
    final rope = VoteRope(nail: _nail, rest: _rest)..throwTo(_card(60, 400));
    _run(rope, 4);
    rope.home();
    expect(_run(rope, 5), lessThan(3));
    expect(rope.size, lessThan(.02));
    rope.dispose();
  });

  test('a mind changed in the middle of the throw goes to the new card', () {
    final rope = VoteRope(nail: _nail, rest: _rest)..throwTo(_card(60, 400));
    _run(rope, .1);
    final to = _card(350, 600);
    rope.throwTo(to);
    _run(rope, 1.2);
    expect((_middle(rope) - to.center).distance, lessThan(3));
    rope.dispose();
  });

  test('in a finger it is open and follows; let go it is back round its card, '
      'or home', () {
    final rope = VoteRope(nail: _nail, rest: _rest);
    const finger = Offset(300, 500);
    rope.hold(finger, const Size(74, 90));
    _run(rope, .5);
    expect(rope.overCards, isTrue);
    expect((_middle(rope) - finger).distance, lessThan(12));
    rope.letGo();
    _run(rope, 1);
    expect(rope.size, lessThan(.05));
    rope.throwTo(_card(60, 400));
    _run(rope, 1);
    rope
      ..hold(finger, const Size(74, 90))
      ..letGo();
    _run(rope, 1);
    expect(rope.shut, isTrue);
    rope.dispose();
  });

  test('reduce motion: it is there at once and asks for no frame', () {
    final rope = VoteRope(nail: _nail, rest: _rest, still: true);
    final to = _card(350, 600);
    rope.throwTo(to);
    expect(rope.moving, isFalse);
    expect(rope.shut, isTrue);
    expect((_middle(rope) - to.center).distance, lessThan(1));
    rope.dispose();
  });

  test(
    'the throw at the end starts and ends at rest, 14 px at its highest',
    () {
      var most = 0.0;
      for (var i = 0; i <= 100; i++) {
        most = math.max(most, HangedRopesPainter.rise(i / 100));
      }
      expect(HangedRopesPainter.rise(0), 0);
      expect(HangedRopesPainter.rise(1), 2);
      expect(HangedRopesPainter.rise(.99), closeTo(2, .6));
      expect(most, inInclusiveRange(13, 17));
    },
  );
}
