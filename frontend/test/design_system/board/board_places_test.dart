import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_places.dart';

const _phones = [
  (Size(411, 915), 1.0),
  (Size(360, 640), 1.0),
  (Size(360, 560), 1.0),
  (Size(375, 553), 1.0),
  (Size(320, 568), 1.0),
  (Size(320, 454), 1.0),
  (Size(375, 553), 2.0),
  (Size(360, 640), 2.0),
];

List<String> problems(BoardPlaces p, double nameEms) {
  final out = <String>[];
  final screen = Offset.zero & p.size;
  final n = p.friends.length;
  final names = [
    for (var i = 0; i < n; i++)
      math.min(
        (i == n - 1 ? 3 * BoardPlaces.letter : nameEms) * p.nameSize,
        p.nameMost,
      ),
  ];
  if (nameEms * p.nameSize > p.nameMost * (p.nameLines == 1 ? 1.0001 : 1.8)) {
    out.add('a name does not fit its sign');
  }
  final cards = {
    for (var i = 0; i < n; i++) 'card $i': p.cardAt(i),
    for (var i = 0; i < 3; i++) 'center $i': p.centerAt(i),
  };
  final signs = {for (var i = 0; i < n; i++) 'sign $i': p.signAt(i, names[i])};
  void apart(Map<String, Rect> a, Map<String, Rect> b, double most) {
    for (final x in a.entries) {
      for (final y in b.entries) {
        if (x.key == y.key || (a == b && x.key.compareTo(y.key) > 0)) continue;
        final both = x.value.intersect(y.value);
        if (both.width > 0.01 && both.height > most + 0.01) {
          out.add(
            '${x.key} over ${y.key} by ${both.width.toStringAsFixed(1)}'
            'x${both.height.toStringAsFixed(1)}',
          );
        }
      }
    }
  }

  apart(cards, cards, 0);
  apart(signs, signs, 0);
  apart(signs, cards, p.tuck);
  for (final e in {...cards, ...signs}.entries) {
    if (e.value.intersect(screen) != e.value) out.add('${e.key} leaves');
    if (e.value.bottom > p.size.height - p.foot) out.add('${e.key} on button');
  }
  if (p.nameSize < 13) out.add('name ${p.nameSize}');
  if (p.card.width < 28) out.add('card ${p.card.width}');
  final touches = [
    for (var i = 0; i < n; i++) p.touchAt(i),
    for (var i = 0; i < 3; i++) p.touchCenter(i),
  ];
  for (final t in touches) {
    if (t.width < 47.99 || t.height < 47.99) out.add('touch ${t.size}');
  }
  return out;
}

void main() {
  for (final (size, text) in _phones) {
    for (var n = 3; n <= 10; n++) {
      for (final letters in [6, 11, 14, 17, 20]) {
        test('$n friends, names of $letters letters, at ${size.width}x'
            '${size.height}, text x$text', () {
          final name = letters * BoardPlaces.letter;
          final places = BoardPlaces(
            size: size,
            friends: n,
            textScale: text,
            longestName: name,
          );
          expect(problems(places, name), isEmpty);
        });
      }
    }
  }
}
