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
  final json = (_fixture['boards'] as List)
      .cast<Map<String, dynamic>>()
      .singleWhere(
        (b) =>
            b['width'] == width &&
            b['friends'] == friends &&
            (b['for'] as List).contains(
              '$longest@${scale == 1.3 ? scale : scale.round()}',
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
      nameSize: (json['name'] as num).toDouble(),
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
const _long = [
  'Philippa Ravenscroft', 'Rosalind Fairweather', 'Christopherina Woods', //
  'Bartholomew Ashworth', 'Maximiliano Thornton', 'Esmeralda Winterford',
  'Annabelle Whitlocke', 'Wolfgang Hollingbury', 'Penelope-Marchington',
];

const _names = {
  'short': (4, _short),
  'mixed': (11, _mixed),
  'long': (20, _long),
};

/// Who voted for whom (null: no one, -1: did not vote) and who hanged.
Map<String, (List<int?>, Set<int>)> _votes(int n) => {
  'spread': ([for (var i = 0; i < n; i++) (i + 1) % n], {1}),
  'all on one': ([for (var i = 0; i < n; i++) i == 0 ? 1 : 0], {0}),
  'nobody hanged': (
    [for (var i = 0; i < n; i++) i.isEven ? null : (i + 2) % n],
    {},
  ),
  'two hanged': ([for (var i = 0; i < n; i++) i % 2 == 0 ? 1 : 2], {1, 2}),
  'three hanged': (
    [for (var i = 0; i < n; i++) i == 1 ? -1 : (i % 3 + 1) % n],
    {0, 1, 2},
  ),
};

const _bows = {
  'no bows': [0],
  'bows': [1, 0, 2, 4, 0, 1, 3, 0, 2, 12],
  'two bows each': [2],
};

List<BoldSeat> _seats(
  Table table,
  List<String> names,
  List<int?> votes,
  List<int> bows,
) => [
  for (final (i, vote) in votes.indexed)
    BoldSeat(
      name: i == votes.length - 1 ? 'You' : names[i],
      roleWord: _word(_roles[(i * 3) % _roles.length], table.few ? 14.5 : 12),
      vote: switch (vote) {
        null => const BoldVote.noOne(),
        -1 => null,
        final seat => BoldVote.seat(seat),
      },
      hangings: bows[i % bows.length],
    ),
];

/// What of the law [places] break.
Set<String> _broken(
  Table table,
  List<BoldSeat> seats,
  Set<int> hanged,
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
    if (p.lines.join().replaceAll(' ', '') != name.replaceAll(' ', '') ||
        p.lines.length > 2) {
      broken.add('name cut');
    }
    final text = p.lines.map((l) => measure(l, size)).reduce(math.max);
    if (text + size + 4 + 17 > p.paper.width + 1e-6) {
      broken.add('paper too small');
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
    if ((arrow.box.left - p.paper.right + 4).abs() > 1e-6 ||
        arrow.box.top < p.paper.top ||
        arrow.box.bottom > p.paper.bottom) {
      broken.add('arrow away from its name');
    }
    if (arrow.red != hanged.contains(seats[i].vote!.seat)) {
      broken.add('wrong colour');
    }
  }
  return broken;
}

/// How many middle cards' role words are covered, and how far the worst seat's
/// role word is pushed off its card.
(int, int) _words(Table table, List<BoldSeat> seats, List<BoldPlace> places) {
  final board = table.board;
  final boxes = [
    for (final p in places) ...[p.paper, ?p.arrow?.box],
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
  '5 320 short 20.0 two bows each': (0, 17),
  '5 320 mixed 20.0 two bows each': (0, 15),
  '7 320 short 20.0 bows': (0, 6),
  '7 320 short 20.0 two bows each': (0, 76),
  '7 320 mixed 20.0 two bows each': (0, 76),
  '7 320 long 13.0 bows': (0, 1),
  '7 320 long 13.0 two bows each': (0, 7),
  '8 320 short 17.5 two bows each': (0, 52),
  '8 320 mixed 17.5 bows': (0, 53),
  '8 320 mixed 17.5 two bows each': (0, 53),
  '8 320 long 13.0 two bows each': (0, 54),
  '9 320 short 17.5 bows': (0, 52),
  '9 320 short 17.5 two bows each': (0, 52),
  '9 320 mixed 17.5 bows': (2, 82),
  '9 320 mixed 17.5 two bows each': (2, 82),
  '9 320 long 13.0 bows': (2, 49),
  '9 320 long 13.0 two bows each': (2, 84),
  '9 360 long 13.6 bows': (0, 55),
  '9 360 long 13.6 two bows each': (0, 55),
  '10 320 short 17.5 two bows each': (0, 7),
  '10 320 mixed 14.0 two bows each': (0, 2),
  '10 320 mixed 17.5 bows': (0, 57),
  '10 320 mixed 17.5 two bows each': (3, 199),
  '10 320 long 13.0 no bows': (0, 56),
  '10 320 long 13.0 bows': (0, 160),
  '10 320 long 13.0 two bows each': (3, 160),
  '10 360 long 13.6 bows': (0, 54),
  '10 360 long 13.6 two bows each': (0, 54),
};

List<BoldPlace> _place(Table table, List<BoldSeat> seats, Set<int> hanged) =>
    placeBoldVotes(table.board, seats, hanged: hanged, measure: measure);

void _everyTable(
  void Function(String, Table, List<BoldSeat>, Set<int> hanged) check,
) {
  for (var n = 3; n <= 10; n++) {
    for (final width in [320, 360, 393, 411, 430]) {
      for (final MapEntry(key: kind, value: (longest, names))
          in _names.entries) {
        for (final scale in [1.0, 1.3, 2.0]) {
          final table = _table(width, n, longest, scale);
          for (final MapEntry(key: bow, value: bows) in _bows.entries) {
            for (final (votes, hanged) in _votes(n).values) {
              check(
                '$n $width $kind ${table.board.nameSize} $bow',
                table,
                _seats(table, names, votes, bows),
                hanged,
              );
            }
          }
        }
      }
    }
  }
}

void main() {
  test('no name is cut or covered, and every arrow is whole at its name', () {
    var tables = 0;
    _everyTable((what, table, seats, hanged) {
      final broken = _broken(
        table,
        seats,
        hanged,
        _place(table, seats, hanged),
      );
      expect(broken, isEmpty, reason: '$what, $hanged hanged');
      tables++;
    });
    expect(tables, 5400);
  });

  test('no word is covered or off its card but at the listed corners', () {
    final corners = <String, (int, int)>{};
    _everyTable((what, table, seats, hanged) {
      final (covered, off) = _words(table, seats, _place(table, seats, hanged));
      if (covered == 0 && off == 0) return;
      final (c, o) = corners[what] ?? (0, 0);
      corners[what] = (math.max(c, covered), math.max(o, off));
    });
    expect(corners, _corners);
  });

  test('the same table always has the same places', () {
    List<Object?> flat(List<BoldPlace> places) => [
      for (final p in places) ...[
        p.paper,
        p.lines.join('|'),
        p.roleUp,
        p.arrow?.box,
        p.arrow?.says,
        p.arrow?.red,
      ],
    ];
    _everyTable((what, table, seats, hanged) {
      expect(
        flat(_place(table, seats, {...hanged.toList().reversed})),
        flat(_place(table, seats, hanged)),
        reason: what,
      );
    });
  });

  test('an arrow says less only beside another name or a standing card', () {
    _everyTable((what, table, seats, hanged) {
      final places = _place(table, seats, hanged);
      for (final (i, p) in places.indexed) {
        final arrow = p.arrow;
        if (arrow == null || arrow.says == BoldSays.signAndName) continue;
        final target = seats[i].vote!.seat;
        final said = target == null ? 'No one' : seats[target].name;
        final size = BoldMetrics.arrowText(table.board.nameSize);
        final sign = target == null
            ? 0.0
            : BoldMetrics.arrowSign(table.board.nameSize) + 5;
        final alone = p.paper.width - 4 + 26 + sign + measure(said, size);
        final beside = [
          for (final (j, q) in places.indexed)
            if (j != i) ...[
              q.paper,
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
    });
  });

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
      final places = _place(
        table,
        [
          for (final (i, vote) in votes.indexed)
            BoldSeat(
              name: names[i],
              roleWord: _word('Seer', 12),
              vote: BoldVote.seat(vote),
            ),
        ],
        {...(drawn['hanged'] as List).cast<int>()},
      );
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
      // The drawing leaves You unmoved, and so Alexandra's arrow without a name.
      expect(
        far,
        drawn['board'] == '10@360' ? ['Alexandra: Gus', 'You: Gus'] : isEmpty,
      );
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
    final places = _place(
      table,
      [
        for (final (name, vote) in [
          ('Ben', const BoldVote.noOne()),
          ('Cleo', null),
          ('You', const BoldVote.seat(0)),
        ])
          BoldSeat(name: name, roleWord: _word('Seer', 14.5), vote: vote),
      ],
      {0},
    );
    expect(places[0].arrow!.lines, ['No one']);
    expect(places[0].arrow!.red, isFalse);
    expect(places[1].arrow, isNull);
    expect(places[2].arrow!.red, isTrue);
  });
}
