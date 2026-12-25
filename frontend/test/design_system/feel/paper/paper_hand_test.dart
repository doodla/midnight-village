import 'package:fake_async/fake_async.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/paper/paper_hand.dart';

// One law for the card in the hand: a tap opens it for its reading time and it
// closes itself, a hold keeps it open for as long as the finger stays.

class _Table {
  _Table(this.time, {bool still = false, this.frame = 1 / 60}) {
    hand = PaperHand(
      stage: const Size(411, 915),
      place: const Rect.fromLTWH(167, 620, 77, 96),
      hand: const Rect.fromLTWH(90, 445, 230, 288),
      top: 130,
      readingTime: const Duration(milliseconds: 2800),
      still: still,
      onSeen: () => said.add('seen'),
      onClosed: () => said.add('closed'),
    );
  }

  final FakeAsync time;
  final double frame;
  final said = <String>[];
  late final PaperHand hand;
  int frames = 0;

  static const at = Offset(205, 674);

  /// As the view drives it: a frame only while one is asked for.
  void pass(double seconds) {
    final step = Duration(microseconds: (frame * 1e6).round());
    for (var t = 0.0; t < seconds; t += frame) {
      time.elapse(step);
      if (!hand.moving) continue;
      frames++;
      hand.tick(frame);
    }
  }
}

void _play(String name, void Function(_Table table) body) {
  for (final (how, still, frame) in [
    ('', false, 1 / 60),
    (', a slow phone', false, 1 / 25),
    (', reduce motion', true, 1 / 60),
  ]) {
    test('$name$how', () {
      fakeAsync((time) {
        final table = _Table(time, still: still, frame: frame);
        body(table);
        table.hand.dispose();
      });
    });
  }
}

void main() {
  _play('a tap opens it for its reading time, then it closes itself', (t) {
    t.hand.down(_Table.at);
    t.pass(.08);
    t.hand.up();
    t.pass(.6);
    expect(t.said, ['seen']);
    expect(t.hand.sheet.faceUp, isTrue);
    t.pass(2);
    expect(t.hand.sheet.faceUp, isTrue, reason: 'still being read');
    t.pass(1.8);
    expect(t.said, ['seen', 'closed']);
    expect(t.hand.awake, isFalse);
    expect(t.hand.sheet.faceUp, isFalse);
  });

  _play('a hold keeps it open for as long as the finger stays', (t) {
    t.hand.down(_Table.at);
    t.pass(8);
    expect(t.said, ['seen']);
    expect(t.hand.sheet.faceUp, isTrue);
    t.hand.up();
    t.pass(1.5);
    expect(t.said, ['seen', 'closed']);
    expect(t.hand.awake, isFalse);
  });

  _play('a finger on the open card keeps it; let go, it closes', (t) {
    t.hand.down(_Table.at);
    t.pass(.08);
    t.hand.up();
    t.pass(1);
    t.hand.down(const Offset(205, 450));
    t.pass(6);
    expect(t.said, ['seen']);
    t.hand.up();
    t.pass(1.5);
    expect(t.said, ['seen', 'closed']);
  });

  _play('a screen reader opens it, and it stays until it is put down', (t) {
    t.hand.toggle();
    t.pass(20);
    expect(t.said, ['seen']);
    t.hand.toggle();
    t.pass(1.5);
    expect(t.said, ['seen', 'closed']);
  });

  _play('something new to read opens it until the next touch', (t) {
    t.hand.open();
    t.pass(20);
    expect(t.said, ['seen']);
    expect(t.hand.sheet.faceUp, isTrue);
    t.hand.down(const Offset(60, 200));
    t.pass(.08);
    t.hand.up();
    t.pass(1.5);
    expect(t.said, ['seen', 'closed']);
  });

  _play('held up it fills the place the board has for it, no more', (t) {
    t.hand.open();
    t.pass(3);
    expect(t.hand.scale, closeTo(1, .01));
    expect(t.hand.at.dx, closeTo(205, 1));
    expect(t.hand.at.dy, closeTo(733, 1));
  });

  _play('at rest, open or closed, it asks for no frames', (t) {
    t.hand.down(_Table.at);
    t.pass(3);
    final open = t.frames;
    t.pass(3);
    expect(t.frames, open);
    t.hand.up();
    t.pass(2);
    final closed = t.frames;
    t.pass(3);
    expect(t.frames, closed);
  });

  test('the edge a finger pulls over shows the name once it is over', () {
    fakeAsync((time) {
      final t = _Table(time);
      t.hand.down(_Table.at);
      for (var i = 1; i <= 20; i++) {
        t.hand.move(_Table.at - Offset(0, i * 4));
        t.pass(1 / 60);
        if (i == 5) expect(t.said, isEmpty);
      }
      t.pass(.4);
      expect(t.said, ['seen']);
      expect(t.hand.whole, isFalse);
      t.hand.up();
      t.pass(1.5);
      expect(t.said, ['seen', 'closed']);
      expect(t.hand.awake, isFalse);
      t.hand.dispose();
    });
  });

  test('lifting its edge by itself is no look, and a finger may cut in', () {
    fakeAsync((time) {
      final t = _Table(time)..hand.nod();
      t.pass(.3);
      expect(t.hand.awake, isTrue);
      t.pass(1.5);
      expect(t.hand.awake, isFalse);
      expect(t.said, isEmpty);
      t.hand.nod();
      t.pass(.2);
      t.hand.down(_Table.at);
      t.pass(1);
      expect(t.said, ['seen']);
      t.hand.dispose();
    });
  });

  test('wherever it is pulled, the card stays on the screen', () {
    fakeAsync((time) {
      for (final to in const [
        Offset(0, 0),
        Offset(411, 0),
        Offset(0, 915),
        Offset(411, 915),
      ]) {
        final t = _Table(time)..hand.down(_Table.at);
        t.hand.move(to);
        t.pass(1);
        final half = Offset(t.hand.sheet.width, t.hand.sheet.height) / 2;
        final card = t.hand.at;
        expect(card.dx, inInclusiveRange(half.dx, 411 - half.dx));
        expect(card.dy, inInclusiveRange(half.dy, 915 - half.dy));
        t.hand.dispose();
      }
    });
  });
}
