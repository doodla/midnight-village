import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/paper/paper_sheet.dart';

// The paper itself: whatever a finger did to it and whenever it let go, the
// card ends face down in its own place, and it never stretches out of shape.

const _step = 1 / 300;

void _run(PaperSheet sheet, double seconds) {
  for (var t = 0.0; t < seconds; t += _step) {
    sheet.step(_step);
  }
}

/// How far any point is from where it lies at rest.
double _off(PaperSheet sheet) {
  final rest = PaperSheet(sheet.width, sheet.height).at;
  var off = 0.0;
  for (var k = 0; k < rest.length; k++) {
    off = math.max(off, (rest[k] - sheet.at[k]).abs());
  }
  return off;
}

void main() {
  PaperSheet card() => PaperSheet(230, 322);

  test('untouched it does not move at all', () {
    final sheet = card();
    _run(sheet, 1);
    expect(_off(sheet), 0);
    expect(sheet.moving, isFalse);
  });

  test('held up, its face is there within the turn of a hand, and stays', () {
    final sheet = card()..finger = null;
    sheet.finger = PaperFinger.whole(sheet);
    _run(sheet, PaperSheet.turn + .1);
    expect(sheet.faceUp, isTrue);
    _run(sheet, 5);
    expect(sheet.faceUp, isTrue);
    expect(sheet.moving, isFalse, reason: 'a still hand holds it still');
  });

  for (final bottom in [true, false]) {
    test('its ${bottom ? 'bottom' : 'top'} edge folds over whole, both '
        'corners with it', () {
      final sheet = card();
      final f = sheet.finger = PaperFinger.edge(sheet, bottom: bottom);
      final way = PaperFinger.travel(sheet) * .88 * (bottom ? -1 : 1);
      final from = f.y;
      for (var i = 1; i <= 60; i++) {
        f.y = from + way * i / 60;
        sheet.step(_step);
      }
      _run(sheet, .6);
      expect(f.opened, greaterThan(.6));
      final row = bottom ? PaperSheet.down - 1 : 0;
      for (var i = 0; i < PaperSheet.across; i++) {
        final k = (row * PaperSheet.across + i) * 3;
        expect(sheet.facing[k + 2], lessThan(0), reason: 'point $i shows');
      }
      expect(sheet.faceUp, isFalse, reason: 'the card itself lies on');
    });
  }

  test('let go at any moment, it ends face down in its place', () {
    final chance = math.Random(7);
    for (var game = 0; game < 24; game++) {
      final sheet = card();
      final whole = game.isEven;
      final f = sheet.finger = whole
          ? PaperFinger.whole(sheet)
          : PaperFinger.edge(sheet, bottom: chance.nextBool());
      final held = .02 + chance.nextDouble() * .6;
      final to = (chance.nextDouble() - .5) * 240;
      for (var t = 0.0; t < held; t += _step) {
        if (!whole) f.y += (to - f.y) * .05;
        sheet.step(_step);
      }
      sheet.finger = null;
      _run(sheet, 1.4);
      final what = 'game $game, held ${held.toStringAsFixed(2)} s';
      expect(sheet.at.every((v) => v.isFinite), isTrue, reason: what);
      expect(sheet.faceUp, isFalse, reason: what);
      expect(sheet.homing, isFalse, reason: what);
      expect(_off(sheet), lessThan(3), reason: what);
    }
  });
}
