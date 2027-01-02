import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_places.dart';
import 'package:midnight_village/design_system/board/board_sign.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';

/// The phones a table brings, and every height between.
final _phones = [
  for (final size in const [
    Size(411, 915),
    Size(430, 932),
    Size(412, 760),
    Size(390, 844),
    Size(390, 664),
    Size(360, 740),
    Size(360, 640),
    Size(360, 560),
    Size(375, 553),
    Size(375, 667),
    Size(320, 721),
    Size(320, 568),
    Size(320, 454),
  ])
    for (final text in const [1.0, 1.3, 2.0]) (size, text),
  for (final width in const [320.0, 360.0, 390.0, 412.0, 430.0])
    for (var height = 640.0; height <= 930; height += 10)
      (Size(width, height), 1.0),
];

/// The names a table brings, in text sizes: the longest whole, and the widest
/// line of two.
const _names = [
  (6, 6),
  (11, 11),
  (11, 6),
  (14, 14),
  (14, 8),
  (17, 9),
  (20, 20),
  (20, 12),
  (20, 10),
];

/// Real names, as long as the app lets them be: the longest at a table sets how
/// all of them are written.
const _tables = [
  ['Alexandra Smith', 'Christopher', 'Maximilian Moon'],
  ['Anna-Lena Maria', 'Bo', 'Wilhelmina Woods'],
  ['Mary Ann Williams', 'Jonathan Livingston', 'Kim'],
  ['Emma Montgomery', 'Will Wimmelman', 'Mo'],
  ['Wolfgang Amadeus M', 'Bartholomew', 'Seraphina'],
  ['Maximiliananderssonn', 'Theo'],
  ['WWWWWWWWWWWWWWWWWWWW', 'Mim Mam Mom Mum Mem'],
  ['Alexandria', 'Sebastian', 'Guinevere'],
  ['Ann', 'Bo', 'Cy'],
];

/// [friends] of a table of [names], the longest first, with the viewer last.
(BoardPlaces, List<BoardName>) _seated(
  Size size,
  double text,
  int friends,
  List<String> names,
) {
  final skin = SkinId.shadowPaper.skin;
  final all = [
    for (var i = 0; i < friends - 1; i++) names[i % names.length],
    NightCopy.you,
  ];
  final longest = BoardName.longest(all, skin);
  final places = BoardPlaces(
    size: size,
    friends: friends,
    textScale: text,
    longestName: longest.whole,
    longestLine: longest.line,
    written: BoardName.linesOf(all, skin),
  );
  return (
    places,
    [for (final name in all) BoardName.of(name, skin, places.names)],
  );
}

/// What touches on the board, each sign as wide as [written], or as the plan
/// counts the longest name.
List<String> problems(BoardPlaces p, [List<double>? written]) {
  final out = <String>[];
  final screen = Offset.zero & p.size;
  final n = p.friends.length;
  final names = [
    for (var i = 0; i < n; i++)
      if (written != null)
        written[i]
      else
        i == n - 1 ? 3 * BoardPlaces.letter * p.names.size : p.names.widest,
  ];
  final cards = {
    for (var i = 0; i < n; i++) 'card $i': p.cardAt(i),
    for (var i = 0; i < 3; i++) 'center $i': p.centerAt(i),
  };
  final signs = {for (var i = 0; i < n; i++) 'sign $i': p.signAt(i, names[i])};
  void apart(
    Map<String, Rect> a,
    Map<String, Rect> b, [
    double most = 0,
    double gap = 0,
    bool others = false,
  ]) {
    for (final x in a.entries) {
      for (final y in b.entries) {
        final same = x.key.split(' ').last == y.key.split(' ').last;
        if (others && same && !y.key.startsWith('center')) continue;
        if (x.key == y.key || (a == b && x.key.compareTo(y.key) > 0)) continue;
        final both = x.value.inflate(gap).intersect(y.value);
        if (both.width > 0.01 && both.height > most + 0.01) {
          out.add(
            '${x.key} over ${y.key} by ${both.width.toStringAsFixed(1)}'
            'x${both.height.toStringAsFixed(1)}',
          );
        }
      }
    }
  }

  apart(cards, cards);
  apart(signs, signs, 0, 5.99);
  for (var i = 0; i < n; i++) {
    apart(
      {'sign $i': signs['sign $i']!},
      {'card $i': cards['card $i']!},
      p.tuck(i),
    );
  }
  apart(signs, cards, 0, 0, true);
  for (final e in {...cards, ...signs}.entries) {
    if (e.value.intersect(screen) != e.value) out.add('${e.key} leaves');
    if (e.value.bottom > p.size.height - p.foot) out.add('${e.key} on button');
  }
  for (final e in signs.entries) {
    final side = math.min(e.value.left, p.size.width - e.value.right);
    if (side < 7.99) out.add('${e.key} is $side from the side');
  }
  if (p.centerSign case final paper?) {
    apart({'the center paper': paper}, signs);
    apart({'the center paper': paper}, cards);
    if (paper.intersect(screen) != paper) out.add('the center paper leaves');
  }
  final words = {for (var i = 0; i < 3; i++) 'word $i': p.centerWords.at(i)};
  apart(words, words);
  apart(words, signs);
  if (p.centerSign case final paper?) apart(words, {'the center paper': paper});
  if (p.centerWords.size < 12) out.add('center word ${p.centerWords.size}');
  if (p.centerAt(1).width < 20) out.add('center card ${p.centerAt(1).size}');
  for (final least in [0.0, 300.0, 400.0, 900.0]) {
    final hand = p.hand(least);
    if (hand.top < p.title.foot) out.add('the open card covers the title');
    if (hand.bottom > p.size.height - p.foot) out.add('it lies on the button');
    for (final e in {...signs, 'the center paper': ?p.centerSign}.entries) {
      final whole = hand.intersect(e.value) == e.value;
      if (hand.overlaps(e.value) && !whole) out.add('it cuts ${e.key}');
    }
  }
  if (p.names.size < BoardPlaces.leastWhole) out.add('name ${p.names.size}');
  if (p.card.width < 28) out.add('card ${p.card.width}');
  final touches = {
    for (var i = 0; i < n; i++) 'touch $i': p.touchAt(i),
    for (var i = 0; i < 3; i++) 'touch center $i': p.touchCenter(i),
  };
  apart(touches, touches);
  for (final e in touches.entries) {
    if (e.value.width < 47.99 || e.value.height < 47.99) {
      out.add('${e.key} ${e.value.size}');
    }
  }
  return out;
}

void main() {
  BoardPlaces placed(Size size, double text, int friends, (int, int) name) =>
      BoardPlaces(
        size: size,
        friends: friends,
        textScale: text,
        longestName: name.$1 * BoardPlaces.letter,
        longestLine: name.$2 * BoardPlaces.letter,
      );

  for (var n = 3; n <= 10; n++) {
    test('nothing touches on the board of $n friends, on any phone', () {
      final wrong = <String>[];
      for (final (size, text) in _phones) {
        for (final name in _names) {
          final found = problems(placed(size, text, n, name));
          if (found.isNotEmpty) wrong.add('$size x$text $name: $found');
        }
      }
      expect(wrong.take(12), isEmpty, reason: '${wrong.length} boards');
    });
  }

  for (var n = 3; n <= 10; n++) {
    test('no sign of $n friends touches another as it is written, on any '
        'phone', () {
      final wrong = <String>[];
      for (final (size, text) in _phones) {
        for (final table in _tables) {
          final (places, names) = _seated(size, text, n, table);
          final found = [
            ...problems(places, [
              for (final name in names) name.width,
            ]).where((found) => !found.startsWith('name ')),
            for (final name in names)
              if (name.lines > places.names.lines) '${name.written} is cut',
          ];
          if (found.isNotEmpty) {
            wrong.add('$size x$text ${table.first}: $found');
          }
        }
      }
      expect(wrong.take(12), isEmpty, reason: '${wrong.length} boards');
    });
  }

  test('no card hangs on the lamp, and a sign covers its foot at most, on any '
      'phone', () {
    final wrong = <String>[];
    for (final (size, text) in _phones) {
      for (var n = 3; n <= 10; n++) {
        for (final table in _tables) {
          final (places, names) = _seated(size, text, n, table);
          final lamp = places.bands.lampBody;
          final hung = {
            for (var i = 0; i < n; i++) 'card $i': (places.cardAt(i), 0.0),
            for (var i = 0; i < 3; i++) 'center $i': (places.centerAt(i), 0.0),
            'the center paper': (places.centerSign ?? Rect.zero, 0.0),
            for (var i = 0; i < n; i++)
              'sign $i': (places.signAt(i, names[i].width), lamp.height / 3),
          };
          for (final MapEntry(:key, value: (rect, most)) in hung.entries) {
            final both = rect.intersect(lamp);
            if (both.width > 0.01 && both.height > most + 0.01) {
              wrong.add('$size x$text $n friends, ${table.first}: $key $both');
            }
          }
        }
      }
    }
    expect(wrong.take(12), isEmpty, reason: '${wrong.length} boards');
  });

  test('the center cards are as large as a friend\'s, "You" hangs under the '
      'middle one, and "Center" under it all, on any phone', () {
    final wrong = <String>[];
    for (final (size, text) in _phones) {
      for (var n = 3; n <= 10; n++) {
        for (final table in _tables) {
          final (places, _) = _seated(size, text, n, table);
          final why = '$size x$text $n friends, ${table.first}';
          final middle = places.centerAt(1);
          final friend = places.cardAt(0);
          if (middle.width < friend.width - 0.01 ||
              middle.height < friend.height - 0.01) {
            wrong.add('$why: smaller');
          }
          final own = places.cardAt(n - 1);
          if ((own.center.dx - middle.center.dx).abs() > 0.01 ||
              own.top < middle.bottom) {
            wrong.add('$why: "You" at $own, the middle card at $middle');
          }
          final paper = places.centerSign;
          if (paper == null) continue;
          if (paper.top < middle.bottom ||
              (paper.center.dx - middle.center.dx).abs() > 0.01) {
            wrong.add('$why: the paper at $paper');
          }
          if (paper.height <= places.names.size) wrong.add('$why: paper low');
        }
      }
    }
    expect(wrong.take(12), isEmpty, reason: '${wrong.length} boards');
  });

  test('all three center cards are seen whole on the lowest phones', () {
    final wrong = <String>[];
    for (final height in const [454.0, 508.0, 548.0]) {
      for (final text in const [1.0, 2.0]) {
        for (final n in const [9, 10]) {
          for (final table in _tables) {
            final size = Size(320, height);
            final (places, names) = _seated(size, text, n, table);
            final over = [
              ?places.centerSign,
              places.bands.lampBody,
              for (var i = 0; i < n; i++) ...[
                places.cardAt(i),
                places.signAt(i, names[i].width),
              ],
            ];
            for (var i = 0; i < 3; i++) {
              final card = places.centerAt(i);
              for (final other in over) {
                if (card.deflate(0.01).overlaps(other)) {
                  wrong.add('$size x$text $n, ${table.first}: $card $other');
                }
              }
            }
          }
        }
      }
    }
    expect(wrong, isEmpty);
  });

  test('a name keeps 14, goes down to 12 only to stay whole, and grows with '
      'the text', () {
    for (final (size, text) in _phones) {
      for (var n = 3; n <= 10; n++) {
        for (final name in _names) {
          final plain = placed(size, 1, n, name);
          final places = placed(size, text, n, name);
          final why = '$n friends, $name, $size, text x$text';
          // Under 14, and never under 12, only where that keeps a word whole.
          final word = name.$2 * BoardPlaces.letter;
          final whole = places.names.widest >= word * places.names.size - 0.01;
          // At 14 ten friends' names would leave the lowest phone no place for
          // the center cards at all.
          final lowest = size == const Size(320, 454) && n == 10;
          expect(
            places.names.size,
            greaterThanOrEqualTo(whole || lowest ? BoardPlaces.leastWhole : 14),
            reason: why,
          );
          expect(
            places.names.size,
            greaterThanOrEqualTo(plain.names.size),
            reason: why,
          );
          // Whole words, unless one alone is too long at the least size.
          final line = name.$2 * BoardPlaces.letter;
          if ((line + 1) * 14 < size.width / 2 - 34) {
            expect(
              places.names.widest,
              greaterThanOrEqualTo(line * places.names.size - 0.01),
              reason: why,
            );
          }
        }
      }
    }
  });

  test('names of two words grow to 18 with the largest text', () {
    for (final size in const [Size(360, 640), Size(390, 844), Size(411, 915)]) {
      final places = placed(size, 2, 10, (13, 7));
      expect(places.names.size, greaterThanOrEqualTo(18), reason: '$size');
    }
  });

  test('a moon with no sky left for it is not there, and leaves the title the '
      'whole width', () {
    for (final (size, _) in _phones) {
      for (var inset = 0.0; inset <= 80; inset += 4) {
        final places = BoardPlaces(size: size, friends: 10, inset: inset);
        final why = '$size, $inset from the top';
        expect(
          places.moon.isEmpty || places.moon.height >= 14,
          isTrue,
          reason: '$why: ${places.moon}',
        );
        if (!places.moon.isEmpty) continue;
        expect(places.moon, Size.zero, reason: why);
        expect(places.titleWidest, size.width - 8, reason: why);
      }
    }
    final none = BoardPlaces(
      size: const Size(320, 454),
      friends: 10,
      inset: 59,
    );
    expect(none.moon, Size.zero);
  });

  for (final (size, inset) in const [
    (Size(320, 568), 0.0),
    (Size(320, 454), 0.0),
    (Size(360, 560), 0.0),
    (Size(360, 640), 0.0),
    (Size(375, 553), 0.0),
    (Size(390, 664), 0.0),
    (Size(390, 844), 0.0),
    (Size(390, 844), 47.0),
    (Size(411, 731), 0.0),
    (Size(411, 915), 0.0),
    (Size(411, 915), 32.0),
    (Size(430, 932), 59.0),
    (Size(412, 760), 0.0),
  ]) {
    for (final text in [1.0, 2.0]) {
      test('the night moon stands half clear of the title and the roofs at '
          '${size.width}x${size.height}, $inset from the top, text x$text', () {
        final places = BoardPlaces(
          size: size,
          friends: 10,
          textScale: text,
          inset: inset,
        );
        final moon = Rect.fromCenter(
          center: BoardHour.moonAt(places, BoardHour.night.moon),
          width: places.moon.width,
          height: places.moon.height,
        );
        final paper = Rect.fromLTRB(
          (size.width - places.titleWidest) / 2,
          0,
          (size.width + places.titleWidest) / 2,
          places.title.foot,
        );
        expect(
          moon.top >= paper.bottom || moon.center.dx >= paper.right,
          isTrue,
          reason: 'under the title: $moon, $paper',
        );
        expect(moon.top, greaterThanOrEqualTo(inset));
        expect(moon.right, lessThanOrEqualTo(size.width));
        expect(
          moon.center.dy,
          lessThan(_edge(places, moon.center.dx)),
          reason: 'behind the hills',
        );
        expect(moon.height, greaterThanOrEqualTo(24));
        final rises = BoardHour.moonAt(places, BoardHour.dusk.moon);
        expect(
          rises.dy - moon.height / 2,
          greaterThan(_edge(places, rises.dx)),
          reason: 'seen at dusk',
        );
        expect(places.hand(400).top, greaterThan(places.title.foot));
      });
    }
  }
}

/// Where the sky ends at [x]: the upper edge of the painted hills and roofs,
/// read off the pictures every 15 points of their width.
double _edge(BoardPlaces places, double x) {
  const tall = [
    110, 104, 101, 104, 112, 120, 118, 114, 122, 126, 121, 132, 122, 122, //
    122, 122, 122, 121, 117, 113, 108, 105, 102, 101, 102, 104, 106, 110,
  ];
  const short = [
    54, 49, 48, 52, 58, 62, 55, 63, 64, 68, 61, 62, 66, 62, 62, 60, 57, 54, //
    51, 49, 48, 48, 50, 52,
  ];
  final edge = places.shape == BoardShape.tall ? tall : short;
  final lower = places.shape == BoardShape.low ? 10 : 0;
  final at = (x / places.size.width * places.shape.size.width / 15).round();
  return places.bands.down(
    edge[at.clamp(0, edge.length - 1)] - lower.toDouble(),
  );
}
