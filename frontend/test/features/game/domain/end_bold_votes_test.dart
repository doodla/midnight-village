import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/domain/end_bold_votes.dart';

// The places a board gives and what the drawing the owner chose does with them,
// read from that drawing: `for` names the tables a board serves, the longest
// name's letters at the reader's text scale.
final _fixture =
    jsonDecode(
          File(
            'test/features/game/domain/end_bold_boards.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

final _widths = <(String, String), double>{};

double _wide(String text, String family) => _widths.putIfAbsent(
  (text, family),
  () => (TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(fontFamily: family, fontSize: 100),
    ),
    textDirection: TextDirection.ltr,
  )..layout()).width,
);

double measure(String text, double size) => _wide(text, 'Gloock') * size / 100;

const _roles = [
  'Troublemaker', 'Insomniac', 'Werewolf', 'Villager', 'Seer', 'Minion', //
  'Mason', 'Drunk', 'Robber', 'Hunter',
];

Size _word(String role, double size) =>
    Size(_wide(role, 'Figtree') * size / 100 + 10, size * 1.2 + 2);

class Table {
  Table(this.board, this.few);

  final BoldBoard board;
  final bool few;
}

Table _table(int width, int friends, int longest, double scale) {
  // The drawing has no board of its own for 14 letters: it is the one for 11,
  // the name set smaller where half the width would not hold it.
  final drawnFor = longest == 14 ? 11 : longest;
  final widest = longest == 14 ? (width / 2 - 29) / (14 * .555) : 99.0;
  final json = (_fixture['boards'] as List)
      .cast<Map<String, dynamic>>()
      .singleWhere(
        (b) =>
            b['width'] == width &&
            b['friends'] == friends &&
            (b['for'] as List).contains(
              '$drawnFor@${scale == 1.3 ? scale : scale.round()}',
            ),
      );
  final [cw, ch] = (json['card'] as List).cast<num>();
  final flat = (json['places'] as List).cast<num>();
  final at = [
    for (var i = 0; i < flat.length; i += 2)
      Offset(flat[i].toDouble(), flat[i + 1].toDouble()),
  ];
  final small = (json['middle'] as num).toDouble();
  final few = json['few'] as bool;
  return Table(
    BoldBoard(
      width: width.toDouble(),
      card: Size(cw.toDouble(), ch.toDouble()),
      nameSize: math.min((json['name'] as num).toDouble(), widest),
      seats: at.sublist(3),
      noOne: 'No one',
      middleWords: [
        for (var i = 0; i < 3; i++)
          () {
            final size = _word(_roles[i], 12);
            final left = at[i].dx - size.width / 2;
            return i == 1 && !few
                ? Offset(left, at[i].dy - ch * small / 2 + 4.5 * small) & size
                : Offset(
                        left,
                        at[i].dy + ch * small / 2 - 13.5 * small - size.height,
                      ) &
                      size;
          }(),
      ],
    ),
    few,
  );
}

const _short = ['Ben', 'Cleo', 'Dev', 'Esme', 'Ida', 'Gus', 'Noor', 'Jo', 'Al'];
const _mixed = [
  'Maximiliano', 'Jo', 'Esmeralda', 'Bartholomew', 'Rosalind', 'Ida', //
  'Gus', 'Wolfgang', 'Alexandra',
];
const _fourteen = [
  'Christopherson', 'Maximiliana', 'Featherstone', 'Bartholomeusen', //
  'Anna Magdalena',
  'Montgomery',
  'Wilhelmina-Joy',
  'Alexandrina',
  'Jean-Sebastian',
];
const _long = [
  'Philippa Ravenscroft', 'Rosalind Fairweather', 'Christopherina Woods', //
  'Bartholomew Ashworth', 'Maximiliano Thornton', 'Esmeralda Winterford',
  'Annabelle Whitlocke', 'Wolfgang Hollingbury', 'Penelope-Marchington',
];

const _names = {
  'short': (4, _short),
  'mixed': (11, _mixed),
  'fourteen': (14, _fourteen),
  'long': (20, _long),
};

typedef Deaths = ({Set<int> hanged, Map<int, int> shots});

const _nobody = (hanged: <int>{}, shots: <int, int>{});

/// Who voted for whom (null: no one, -1: did not vote) and who died.
Map<String, (List<int?>, Deaths)> _votes(int n) => {
  'spread': ([for (var i = 0; i < n; i++) (i + 1) % n], _hanged({1})),
  'all on one': ([for (var i = 0; i < n; i++) i == 0 ? 1 : 0], _hanged({0})),
  'nobody hanged': (
    [for (var i = 0; i < n; i++) i.isEven ? null : (i + 2) % n],
    _nobody,
  ),
  'two hanged': (
    [for (var i = 0; i < n; i++) i % 2 == 0 ? 1 : 2],
    _hanged({1, 2}),
  ),
  'three hanged': (
    [for (var i = 0; i < n; i++) i == 1 ? -1 : (i % 3 + 1) % n],
    _hanged({0, 1, 2}),
  ),
  'hanged and shot': _hangedAndShot(n),
};

Deaths _hanged(Set<int> seats) => (hanged: seats, shots: const {});

/// Up to four hanged, and two Hunters among them who shot: six dead at ten.
(List<int?>, Deaths) _hangedAndShot(int n) {
  final hanged = math.min(4, n - 2);
  final shots = {0: hanged, if (hanged > 1) 1: hanged + 1};
  return (
    [
      for (var i = 0; i < n; i++)
        shots[i] ?? (i % hanged == i ? (i + 1) % hanged : i % hanged),
    ],
    (hanged: {for (var i = 0; i < hanged; i++) i}, shots: shots),
  );
}

const _bows = {
  'no bows': [0],
  'bows': [1, 0, 2, 4, 0, 1, 3, 0, 2, 12],
  'two bows each': [2],
};

List<BoldSeat> _seats(
  Table table,
  List<String> names,
  List<int?> votes,
  List<int> bows, {
  int? twoLines,
}) => [
  for (final (i, vote) in votes.indexed)
    BoldSeat(
      name: i == votes.length - 1 ? 'You' : names[i],
      roleWord:
          _word(_roles[(i * 3) % _roles.length], table.few ? 14.5 : 12) +
          Offset(0, i == twoLines ? 22 : 0),
      vote: switch (vote) {
        null => const BoldVote.noOne(),
        -1 => null,
        final seat => BoldVote.seat(seat),
      },
      hangings: bows[i % bows.length],
    ),
];

/// Where [seat]'s role word is when it is [up] from its card's lower edge.
Rect _wordOf(Table table, List<BoldSeat> seats, int seat, double up) {
  final board = table.board, size = seats[seat].roleWord;
  final at = board.seats[seat], half = size.width / 2 + 3;
  final x = at.dx.clamp(half, math.max(half, board.width - half));
  final bottom = at.dy + board.card.height / 2 - up;
  return Offset(x - size.width / 2, bottom - size.height) & size;
}

/// What of the law [places] break.
Set<String> _broken(
  Table table,
  List<BoldSeat> seats,
  Deaths deaths,
  List<BoldPlace> places,
) {
  final board = table.board, broken = <String>{};
  final boxes = [
    for (final (i, p) in places.indexed) ...[
      (i, 'name', p.paper),
      if (p.arrow case final arrow?) (i, 'arrow', arrow.box),
    ],
  ];
  for (final (i, what, box) in boxes) {
    if (box.left < 6 - 1e-6 || box.right > board.width - 6 + 1e-6) {
      broken.add('$what off the board');
    }
    for (final (j, other, b) in boxes) {
      if (j > i && box.overlaps(b)) broken.add('$what on $other');
    }
  }
  for (final (i, p) in places.indexed) {
    final name = seats[i].name, size = board.nameSize;
    final word = _wordOf(table, seats, i, p.roleUp);
    if (boxes.any((b) => b.$3.overlaps(word.deflate(1e-6)))) {
      broken.add('a role word covered');
    }
    if (p.lines.join().replaceAll(' ', '') != name.replaceAll(' ', '') ||
        p.lines.length > 2) {
      broken.add('name cut');
    }
    final text = p.lines.map((l) => measure(l, size)).reduce(math.max);
    final bow = BoldMetrics.bow(size), hung = seats[i].hangings;
    final bows = switch (p.bows) {
      BoldBows.none || BoldBows.leftOut => 0,
      BoldBows.each => 4 + bow * (hung == 1 ? 1 : 1.8),
      BoldBows.counted => 5 + bow + measure('$hung', size),
    };
    if (text + size + 4 + 17 + bows > p.paper.width + 1e-6) {
      broken.add('paper too small');
    }
    if ((p.bows == BoldBows.none) != (hung == 0) ||
        p.bows == BoldBows.each && hung > 2) {
      broken.add('wrong bows');
    }
    if (p.dead !=
        (deaths.hanged.contains(i) || deaths.shots.containsValue(i))) {
      broken.add('wrong paper colour');
    }
    final card = Rect.fromCenter(
      center: board.seats[i],
      width: board.card.width,
      height: board.card.height,
    );
    final reach = p.arrow == null
        ? p.paper
        : p.paper.expandToInclude(p.arrow!.box);
    if (reach.right <= card.left || reach.left >= card.right) {
      broken.add('name away from its card');
    }
    final arrow = p.arrow;
    if ((arrow == null) != (seats[i].vote == null)) broken.add('arrow lost');
    if (arrow == null) continue;
    final target = seats[i].vote!.seat;
    final said = target == null ? board.noOne : seats[target].name;
    if (arrow.lines.join().replaceAll(' ', '') != said.replaceAll(' ', '') ||
        arrow.lines.length > 2) {
      broken.add('arrow without the whole name');
    }
    if (arrow.textSize < 12) broken.add('arrow under 12 px');
    final sign = arrow.says == BoldSays.signAndName
        ? BoldMetrics.arrowSign(size) + 5
        : 0;
    final words = arrow.lines
        .map((l) => measure(l, arrow.textSize))
        .reduce(math.max);
    if (words + sign + 26 > arrow.box.width + 1e-6 ||
        arrow.lines.length * arrow.textSize * .95 > arrow.box.height) {
      broken.add('arrow too small');
    }
    final beside =
        (arrow.box.left - p.paper.right + 4).abs() < 1e-6 &&
        arrow.box.top > p.paper.top - 3 &&
        arrow.box.bottom < p.paper.bottom + 3;
    if (!beside && !_isUnder(p)) broken.add('arrow away from its name');
    if (arrow.red !=
        (deaths.hanged.contains(target) ||
            target != null && deaths.shots[i] == target)) {
      broken.add('wrong arrow colour');
    }
  }
  return broken;
}

bool _isUnder(BoldPlace p) =>
    (p.arrow!.box.top - p.paper.bottom + 1.5).abs() < 1e-6 &&
    (p.arrow!.box.left - p.paper.left).abs() < 1e-6;

/// How many middle cards' role words are covered, by a name, an arrow or a role
/// word pushed up onto them, and how far the worst seat's role word is pushed
/// off its card.
(int, int) _words(Table table, List<BoldSeat> seats, List<BoldPlace> places) {
  final board = table.board;
  final boxes = [
    for (final (i, p) in places.indexed) ...[
      p.paper,
      ?p.arrow?.box,
      if (p.roleUp > BoldMetrics.wordRest) _wordOf(table, seats, i, p.roleUp),
    ],
  ];
  final off = [
    for (final (i, p) in places.indexed)
      p.roleUp + seats[i].roleWord.height - board.card.height,
  ].reduce(math.max);
  return (
    board.middleWords.where((w) => boxes.any(w.overlaps)).length,
    math.max(0, off).ceil(),
  );
}

// Where the smallest phones have no room for every word: friends, width, names,
// name size, bows; then the middle words covered and the pixels a role word is
// pushed off its card, at worst.
const _corners = {
  '8 320 long 13.0 no bows': (1, 0),
  '8 320 long 13.0 bows': (1, 0),
  '8 320 long 13.0 two bows each': (1, 0),
  '9 320 mixed 17.5 no bows': (0, 1),
  '9 320 mixed 17.5 bows': (0, 1),
  '9 320 mixed 17.5 two bows each': (0, 1),
  '9 320 fourteen 16.9 no bows': (0, 58),
  '9 320 fourteen 16.9 bows': (0, 58),
  '9 320 fourteen 16.9 two bows each': (0, 58),
  '9 320 long 13.0 no bows': (1, 54),
  '9 320 long 13.0 bows': (1, 54),
  '9 320 long 13.0 two bows each': (1, 54),
  '10 320 mixed 17.5 no bows': (0, 4),
  '10 320 mixed 17.5 bows': (0, 4),
  '10 320 mixed 17.5 two bows each': (0, 4),
  '10 320 fourteen 16.9 no bows': (2, 57),
  '10 320 fourteen 16.9 bows': (2, 57),
  '10 320 fourteen 16.9 two bows each': (2, 57),
  '10 320 long 13.0 no bows': (2, 53),
  '10 320 long 13.0 bows': (2, 53),
  '10 320 long 13.0 two bows each': (2, 53),
};

// The same with one role word on two lines, a Doppelganger's.
const _twoLineCorners = {
  '5 320 long 13.0 bows': (0, 2),
  '8 320 fourteen 16.9 bows': (2, 53),
  '8 320 long 13.0 bows': (0, 31),
  '9 320 mixed 14.0 bows': (0, 1),
  '9 320 mixed 17.5 bows': (1, 53),
  '9 320 fourteen 14.0 bows': (1, 50),
  '9 320 fourteen 16.9 bows': (1, 58),
  '9 320 long 13.0 bows': (1, 71),
  '10 320 short 17.5 bows': (0, 2),
  '10 320 mixed 17.5 bows': (3, 53),
  '10 320 fourteen 14.0 bows': (2, 54),
  '10 320 fourteen 16.9 bows': (3, 79),
  '10 320 long 13.0 bows': (1, 82),
  '10 360 fourteen 17.5 bows': (2, 57),
  '10 360 long 13.6 bows': (0, 54),
};

// The end of the evening, seat by seat: the votes (null: no one, -1: none
// given), who hanged, which Hunter shot whom, and the red arrows.
const _evenings = <String, (List<int?>, Set<int>, Map<int, int>, List<int>)>{
  'a hanged Hunter shoots': ([1, 0, 0, 0, 2], {0}, {0: 1}, [0, 1, 2, 3]),
  'a hanged Hunter said no one': ([null, 0, 0, 0, 2], {0}, {}, [1, 2, 3]),
  "the Hunter's friend hangs too": (
    [1, 0, 0, 1, null],
    {0, 1},
    {},
    [0, 1, 2, 3],
  ),
  'the one shot is a Hunter': ([1, 3, 0, 0, 0], {0}, {0: 1}, [0, 2, 3, 4]),
  'two hanged, one shot': ([2, 0, 0, 1, 1], {0, 1}, {0: 2}, [0, 1, 2, 3, 4]),
  'two hanged, two shot': (
    [2, 3, 0, 0, 1, 1],
    {0, 1},
    {0: 2, 1: 3},
    [0, 1, 2, 3, 4, 5],
  ),
  'three hanged, one shot': (
    [6, 0, 0, 1, 1, 2, 2],
    {0, 1, 2},
    {0: 6},
    [0, 1, 2, 3, 4, 5, 6],
  ),
  'no one, and none given': ([1, null, 0, 0, -1], {0}, {}, [2, 3]),
  'nobody wins': ([1, 2, 1, 1, null], {1}, {}, [0, 2, 3]),
  'only the Minion hanged': ([1, 0, 0, 0, null], {0}, {}, [1, 2, 3]),
  'two hanged at six': ([1, 0, 0, 1, null, null], {0, 1}, {}, [0, 1, 2, 3]),
  'two others hanged at six': (
    [2, 0, 0, 2, null, null],
    {0, 2},
    {},
    [0, 1, 2, 3],
  ),
  'the Tanner alone': ([1, 0, 0, 0, 0], {0}, {}, [1, 2, 3, 4]),
  'a hanged Minion': ([2, 0, 0, 0, null], {0}, {}, [1, 2, 3]),
  'a hanged Villager': ([1, 0, 0, 1, null], {0, 1}, {}, [0, 1, 2, 3]),
  'most for no one': ([null, null, null, 0, 0], {}, {}, []),
  'a circle': ([1, 2, 3, 4, 0], {}, {}, []),
  'no one ties with a friend': ([null, 0, 0, null, 2], {0}, {}, [1, 2]),
  "another holds the Doppelganger's card": (
    [1, 0, 1, null, null],
    {1},
    {},
    [0, 2],
  ),
  'all for no one': ([null, null, null, null, null], {}, {}, []),
};

List<BoldPlace> _place(Table table, List<BoldSeat> seats, Deaths deaths) =>
    placeBoldVotes(
      table.board,
      seats,
      hanged: deaths.hanged,
      shots: deaths.shots,
      measure: measure,
    );

typedef _Laid = ({
  String what,
  Table table,
  List<BoldSeat> seats,
  Deaths deaths,
  List<BoldPlace> places,
});

/// Every table that a text scale makes different, laid once; [twoLines] gives
/// each friend in turn a Doppelganger's card, at one evening's votes.
List<_Laid> _everyTable({bool twoLines = false}) {
  final laid = <_Laid>[];
  for (var n = 3; n <= 10; n++) {
    for (final width in [320, 360, 393, 411, 430]) {
      for (final MapEntry(key: kind, value: (longest, names))
          in _names.entries) {
        final drawn = <Object>{};
        for (final scale in [1.0, 1.3, 2.0]) {
          final table = _table(width, n, longest, scale);
          final BoldBoard(:nameSize, :card, :seats) = table.board;
          if (!drawn.add((nameSize, card, Object.hashAll(seats)))) continue;
          for (final MapEntry(key: bow, value: bows) in _bows.entries) {
            if (twoLines && bow != 'bows') continue;
            final all = _votes(n).values;
            for (final ((votes, deaths), seat) in [
              if (twoLines)
                for (var seat = 0; seat < n; seat++) (all.first, seat)
              else
                for (final one in all) (one, null),
            ]) {
              final seats = _seats(table, names, votes, bows, twoLines: seat);
              laid.add((
                what:
                    '$n $width $kind '
                    '${table.board.nameSize.toStringAsFixed(1)} $bow',
                table: table,
                seats: seats,
                deaths: deaths,
                places: _place(table, seats, deaths),
              ));
            }
          }
        }
      }
    }
  }
  return laid;
}

final _tables = _everyTable(), _twoLineTables = _everyTable(twoLines: true);

Map<String, (int, int)> _cornersOf(List<_Laid> tables) {
  final corners = <String, (int, int)>{};
  for (final t in tables) {
    final (covered, off) = _words(t.table, t.seats, t.places);
    if (covered == 0 && off == 0) continue;
    final (c, o) = corners[t.what] ?? (0, 0);
    corners[t.what] = (math.max(c, covered), math.max(o, off));
  }
  return corners;
}

void main() {
  test('no name is cut or covered, and every arrow is whole at its name', () {
    expect(_tables.length, 5094);
    expect(_twoLineTables.length, 1847);
    for (final t in [..._tables, ..._twoLineTables]) {
      final broken = _broken(t.table, t.seats, t.deaths, t.places);
      expect(broken, isEmpty, reason: '${t.what}, ${t.deaths}');
    }
  });

  test('no word is covered or off its card but at the listed corners', () {
    expect(_cornersOf(_tables), _corners);
  });

  test('a role word on two lines has its own corners', () {
    expect(_cornersOf(_twoLineTables), _twoLineCorners);
  });

  test('bows are left out only at a table that has them', () {
    for (final t in _tables) {
      final alone = t.places.every((p) => p.bows == BoldBows.none);
      expect(alone, t.what.endsWith('no bows'), reason: t.what);
    }
  });

  test('the same table always has the same places', () {
    List<Object?> flat(List<BoldPlace> places) => [
      for (final p in places) ...[
        p.paper,
        p.lines.join('|'),
        p.bows,
        p.roleUp,
        p.arrow?.box,
        p.arrow?.says,
        p.arrow?.red,
      ],
    ];
    for (final (i, t) in _tables.indexed) {
      if (i % 7 != 0) continue;
      final again = _place(t.table, t.seats, (
        hanged: {...t.deaths.hanged.toList().reversed},
        shots: t.deaths.shots,
      ));
      expect(flat(again), flat(t.places), reason: t.what);
    }
  });

  test('an arrow says less only beside another name or a standing card', () {
    for (final (:what, :table, :seats, deaths: _, :places) in _tables) {
      for (final (i, p) in places.indexed) {
        final arrow = p.arrow;
        if (arrow == null || arrow.says == BoldSays.signAndName) continue;
        final target = seats[i].vote!.seat;
        if (target == null) continue;
        final said = seats[target].name;
        final size = BoldMetrics.arrowText(table.board.nameSize);
        final sign = BoldMetrics.arrowSign(table.board.nameSize) + 5;
        final alone = p.paper.width - 4 + 26 + sign + measure(said, size);
        final beside = [
          for (final (j, q) in places.indexed)
            if (j != i) ...[
              q.paper,
              ?q.arrow?.box,
              Rect.fromCenter(
                center: table.board.seats[j],
                width: table.board.card.width,
                height: table.board.card.height,
              ),
            ],
        ].where((b) => b.top < arrow.box.bottom && b.bottom > arrow.box.top);
        expect(
          beside.isNotEmpty || alone > table.board.width - 12,
          isTrue,
          reason: '$what: ${seats[i].name}',
        );
      }
    }
  });

  for (final MapEntry(key: evening, value: (votes, hanged, shots, red))
      in _evenings.entries) {
    test('the red papers and arrows of: $evening', () {
      final table = _table(360, votes.length, 11, 1);
      final seats = _seats(table, _mixed, votes, [0]);
      final deaths = (hanged: hanged, shots: shots);
      final places = _place(table, seats, deaths);
      expect(_broken(table, seats, deaths, places), isEmpty);
      expect([
        for (final (i, p) in places.indexed)
          if (p.dead) i,
      ], unorderedEquals({...hanged, ...shots.values}));
      expect([
        for (final (i, p) in places.indexed)
          if (p.arrow?.red ?? false) i,
      ], red);
      expect([
        for (final p in places)
          if (p.arrow?.lines.join() == 'No one') p.arrow!.red,
      ], everyElement(isFalse));
    });
  }

  for (final drawn
      in (_fixture['drawn'] as List).cast<Map<String, dynamic>>()) {
    test('${drawn['board']} stands as it was drawn', () {
      final [friends, width] = (drawn['board'] as String)
          .split('@')
          .map(int.parse)
          .toList();
      final names = (drawn['names'] as List).cast<String>();
      final longest = names.map((n) => n.length).reduce(math.max);
      final table = _table(width, friends, longest > 4 ? 11 : 4, 1);
      final votes = (drawn['votes'] as List).cast<int>();
      final places = _place(table, [
        for (final (i, vote) in votes.indexed)
          BoldSeat(
            name: names[i],
            roleWord: _word('Seer', 12),
            vote: BoldVote.seat(vote),
          ),
      ], _hanged({...(drawn['hanged'] as List).cast<int>()}));
      final far = <String>[];
      for (final (i, p) in places.indexed) {
        final arrow = p.arrow!.box;
        final want = ((drawn['seats'] as List)[i] as List).cast<num>();
        final got = [
          p.paper.left, p.paper.top, p.paper.width, p.paper.height, //
          arrow.left, arrow.top, arrow.width, arrow.height,
        ];
        if ([
          for (var k = 0; k < got.length; k++) (got[k] - want[k]).abs(),
        ].any((d) => d > 4)) {
          far.add('${names[i]}: ${p.arrow!.lines.join()}');
        }
      }
      // The drawing left You unmoved, and three arrows with a sign alone.
      expect(far, switch (drawn['board']) {
        '10@360' => ['Alexandra: Gus', 'You: Gus'],
        '5@360' => ['Cleo: Esme', 'Esme: Dev'],
        _ => isEmpty,
      });
    });
  }

  test('a name breaks at its space or hyphen, else in the middle', () {
    expect(breakName('Philippa Ravenscroft'), ['Philippa', 'Ravenscroft']);
    expect(breakName('Penelope-Marchington'), ['Penelope-', 'Marchington']);
    expect(breakName('Jo Ann van der Berg'), ['Jo Ann van', 'der Berg']);
    expect(breakName('Bartholomew'), ['Bartho', 'lomew']);
    expect(breakName('👩‍👧‍👦👩‍👧‍👦'), ['👩‍👧‍👦', '👩‍👧‍👦']);
  });

  test('a vote for nobody is blue and says so; no vote has no arrow', () {
    final table = _table(411, 3, 4, 1);
    final places = _place(table, [
      for (final (name, vote) in [
        ('Ben', const BoldVote.noOne()),
        ('Cleo', null),
        ('You', const BoldVote.seat(0)),
      ])
        BoldSeat(name: name, roleWord: _word('Seer', 14.5), vote: vote),
    ], _hanged({0}));
    expect(places[0].arrow!.lines, ['No one']);
    expect(places[0].arrow!.red, isFalse);
    expect(places[1].arrow, isNull);
    expect(places[2].arrow!.red, isTrue);
  });
}
