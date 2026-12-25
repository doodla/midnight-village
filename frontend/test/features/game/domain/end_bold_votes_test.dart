import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/domain/end_bold_votes.dart';

part 'end_bold_votes_tables.dart';

// Where the smallest phones have no room for every word: friends, width, names,
// name size, bows; then the middle words covered and the pixels a role word is
// pushed off its card, at worst.
const _corners = {
  '8 320 long 13.0 no bows': (1, 0),
  '8 320 long 13.0 bows': (1, 0),
  '8 320 long 13.0 two bows each': (1, 0),
  '9 320 fourteen 16.9 no bows': (0, 53),
  '9 320 fourteen 16.9 bows': (0, 53),
  '9 320 fourteen 16.9 two bows each': (0, 53),
  '9 320 long 13.0 no bows': (1, 54),
  '9 320 long 13.0 bows': (1, 54),
  '9 320 long 13.0 two bows each': (1, 54),
  '10 320 mixed 17.5 no bows': (0, 3),
  '10 320 mixed 17.5 bows': (0, 3),
  '10 320 mixed 17.5 two bows each': (0, 3),
  '10 320 fourteen 16.9 no bows': (0, 57),
  '10 320 fourteen 16.9 bows': (0, 57),
  '10 320 fourteen 16.9 two bows each': (0, 53),
  '10 320 long 13.0 no bows': (2, 53),
  '10 320 long 13.0 bows': (3, 75),
  '10 320 long 13.0 two bows each': (2, 68),
};

// The same with one role word on two lines, a Doppelganger's.
const _twoLineCorners = {
  '5 320 long 13.0 bows': (0, 2),
  '8 320 fourteen 16.9 bows': (0, 5),
  '8 320 long 13.0 bows': (0, 31),
  '9 320 mixed 14.0 bows': (0, 1),
  '9 320 mixed 17.5 bows': (0, 9),
  '9 320 fourteen 14.0 bows': (0, 50),
  '9 320 fourteen 16.9 bows': (1, 53),
  '9 320 long 13.0 bows': (2, 97),
  '10 320 short 17.5 bows': (0, 2),
  '10 320 mixed 17.5 bows': (0, 2),
  '10 320 fourteen 14.0 bows': (2, 54),
  '10 320 fourteen 16.9 bows': (1, 57),
  '10 320 long 13.0 bows': (3, 128),
  '10 360 fourteen 17.5 bows': (2, 53),
  '10 360 long 13.6 bows': (0, 54),
};

// How often a name of one word is broken inside it, on papers and on arrows,
// over every table of a width; then the same with a role word on two lines.
// The names of 20 letters all have a space or a hyphen.
const _midWord = {'320 fourteen': (86, 86)};
const _twoLineMidWord = {'320 mixed': (6, 0), '320 fourteen': (34, 8)};

Map<String, (int, int)> _midWordOf(List<_Laid> tables) {
  bool inside(List<String> lines, String name) =>
      lines.length == 2 && !name.contains(RegExp('[ -]'));
  final counts = <String, (int, int)>{};
  for (final (:what, table: _, :seats, deaths: _, :places, names: _)
      in tables) {
    final [_, width, kind, ...] = what.split(' ');
    var (names, arrows) = counts['$width $kind'] ?? (0, 0);
    for (final (i, p) in places.indexed) {
      if (inside(p.lines, seats[i].name)) names++;
      final said = seats[i].vote?.seat;
      if (said != null && inside(p.arrow!.lines, seats[said].name)) arrows++;
    }
    counts['$width $kind'] = (names, arrows);
  }
  return counts;
}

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
  'four votes for one, two for no one': (
    [4, 4, 4, null, null, null],
    {4},
    {},
    [0, 1, 2],
  ),
  'the one shot voted for the Hunter': (
    [1, 0, 0, null, null, 2],
    {0},
    {0: 1},
    [0, 1, 2],
  ),
  'two hanged at seven': (
    [1, 0, 0, 1, null, null, 3],
    {0, 1},
    {},
    [0, 1, 2, 3],
  ),
  'all for no one': ([null, null, null, null, null], {}, {}, []),
};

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

  test('a word is broken only where the smallest letters have no room', () {
    for (final (tables, broken) in [
      (_tables, _midWord),
      (_twoLineTables, _twoLineMidWord),
    ]) {
      expect(_midWordOf(tables), {
        for (final width in [320, 360, 393, 411, 430])
          for (final kind in _names.keys)
            '$width $kind': broken['$width $kind'] ?? (0, 0),
      });
    }
  });

  test('one size for every name on a table, and none too small', () {
    for (final t in [..._tables, ..._twoLineTables]) {
      final asked = t.table.board.nameSize;
      final size = t.places.map((p) => p.textSize).toSet().single;
      expect(size, lessThanOrEqualTo(asked), reason: t.what);
      expect(size, greaterThanOrEqualTo(math.min(asked, 14)), reason: t.what);
    }
  });

  test('a table that never broke a word stands as before', () {
    final before = jsonDecode(
      File(
        'test/features/game/domain/end_bold_unbroken.json',
      ).readAsStringSync(),
    );
    for (final {
          'table': int at,
          'what': String what,
          'seats': List<dynamic> seats,
        }
        in (before as List<dynamic>).cast<Map<String, dynamic>>()) {
      expect(_tables[at].what, what);
      List<double> sides(Rect box) => [
        box.left,
        box.top,
        box.width,
        box.height,
      ];
      for (final (i, p) in _tables[at].places.indexed) {
        final arrow = p.arrow;
        expect(p.textSize, _tables[at].table.board.nameSize, reason: what);
        expect(
          [
            ...sides(p.paper),
            if (arrow != null) ...sides(arrow.box),
            p.roleUp,
            p.lines.join('|'),
            p.bows.name,
            if (arrow != null) ...[
              arrow.lines.join('|'),
              arrow.says.name,
              arrow.textSize,
            ],
          ],
          [
            for (final was in seats[i] as List<dynamic>)
              was is num ? closeTo(was, .006) : was,
          ],
          reason: '$what: $i',
        );
      }
    }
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
        p.textSize,
        p.bows,
        p.roleUp,
        p.arrow?.box,
        p.arrow?.says,
        p.arrow?.red,
      ],
    ];
    for (final (i, t) in _tables.indexed) {
      if (i % 7 != 0) continue;
      final names = BoldNames(measure);
      for (final time in ['first', 'second']) {
        final again = _place(t.table, t.seats, (
          hanged: {...t.deaths.hanged.toList().reversed},
          shots: t.deaths.shots,
        ), names);
        expect(flat(again), flat(t.places), reason: '${t.what}, $time');
      }
    }
  });

  test('no table takes more work to place than the limit gives it', () {
    // The phone does this on its only thread as the votes arrive. Only the
    // limit keeps the most here: without it that is 3053 and 86650.
    final tables = [..._tables, ..._twoLineTables];
    final laid = [for (final t in tables) t.names.laid];
    final looked = [for (final t in tables) t.names.looked];
    int sum(int a, int b) => a + b;
    expect((laid.reduce(math.max), looked.reduce(math.max)), (2847, 28917));
    expect(laid.reduce(sum), lessThanOrEqualTo(725226));
    expect(looked.reduce(sum), lessThanOrEqualTo(2709323));
  });

  test('once the names are measured, the end measures nothing', () {
    for (var step = 0; step < boldRehearsals; step++) {
      rehearseBoldVotes(step);
    }
    for (final (i, t) in _tables.indexed) {
      if (i % 7 != 0) continue;
      var ahead = true;
      final names = BoldNames((text, size) {
        expect(ahead, isTrue, reason: '${t.what}: $text');
        return measure(text, size);
      })..measureAhead(t.seats.map((s) => s.name), noOne: t.table.board.noOne);
      ahead = false;
      _place(t.table, t.seats, t.deaths, names);
    }
  });

  test('an arrow says less only beside another name or a standing card', () {
    for (final (:what, :table, :seats, deaths: _, :places, names: _)
        in _tables) {
      for (final (i, p) in places.indexed) {
        final arrow = p.arrow;
        if (arrow == null || arrow.says == BoldSays.signAndName) continue;
        final target = seats[i].vote!.seat;
        if (target == null) continue;
        final said = seats[target].name;
        final size = BoldMetrics.arrowText(p.textSize);
        final sign = BoldMetrics.arrowSign(p.textSize) + 5;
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
      in (_fixture['drawn'] as List<dynamic>).cast<Map<String, dynamic>>()) {
    test('${drawn['board']} stands as it was drawn', () {
      final [friends, width] = (drawn['board'] as String)
          .split('@')
          .map(int.parse)
          .toList();
      final names = (drawn['names'] as List<dynamic>).cast<String>();
      final longest = names.map((n) => n.length).reduce(math.max);
      final table = _table(width, friends, longest > 4 ? 11 : 4, 1);
      final votes = (drawn['votes'] as List<dynamic>).cast<int>();
      final places = _place(table, [
        for (final (i, vote) in votes.indexed)
          BoldSeat(
            name: names[i],
            roleWord: _word('Seer', 12),
            vote: BoldVote.seat(vote),
          ),
      ], _hanged({...(drawn['hanged'] as List<dynamic>).cast<int>()}));
      final far = <String>[];
      for (final (i, p) in places.indexed) {
        final arrow = p.arrow!.box;
        final want = ((drawn['seats'] as List<dynamic>)[i] as List<dynamic>)
            .cast<num>();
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
