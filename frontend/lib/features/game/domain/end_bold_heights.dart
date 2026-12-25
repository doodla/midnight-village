part of 'end_bold_votes.dart';

/// Where one name of a crowded row may go: on the row's height, up its card by
/// one paper's height or two, or down one; with its arrow at its right end or
/// [stacked] under it. A stack on the row's height hangs over the card below,
/// [lifted] it ends where a name does.
enum _Spot {
  home(0),
  up(1),
  upTwice(2),
  down(6),
  stack(20, stacked: true),
  stackLifted(21, stacked: true, lifted: true),
  stackUp(23, stacked: true, lifted: true);

  const _Spot(this.moved, {this.stacked = false, this.lifted = false});

  final int moved;
  final bool stacked, lifted;

  int get height => switch (this) {
    up || stackUp => 1,
    upTwice => 2,
    down => -1,
    _ => 0,
  };
}

/// What a way costs, where a role word one pixel off its card costs one and
/// a name moved one paper's height a [_moved].
const _covered = 1e3, _touching = 1e2, _never = 1e6, _moved = 1e-6;

/// From here on a way's cost is more than its moves.
const _harm = .01;

/// Bows are left out before an arrow leaves its place at the name's right end.
const _bare = 10;

/// One way to lay a row, with what it costs before its neighbours are looked at.
class _Way {
  _Way(
    this.row,
    this.spots, {
    required this.boxes,
    required this.broken,
    required this.bare,
    this.fits = true,
  }) : at = [for (final p in row) p.at] {
    off = _wordsOff(row, boxes);
    final words = row.first.board.middleWords;
    final moved = spots == null
        ? 0
        : spots!.fold(1, (sum, s) => sum + s.moved * 4) + (broken?.length ?? 0);
    cost =
        off +
        _covered * words.where((w) => boxes.any(w.overlaps)).length +
        _moved * (moved + (bare ? _bare * 4 : 0));
  }

  final List<_Piece> row;

  /// Null: all on one height, clear of the cards that stand up into the row.
  final List<_Spot>? spots;

  /// The names on two lines, by their place in the row; null: the long ones.
  final Set<int>? broken;
  final bool bare, fits;
  final List<Rect> boxes;
  final List<_At> at;
  late final double off, cost;
  late final lowest = boxes.map((b) => b.bottom).reduce(math.max);
  late final highest = [
    for (final p in row) p.word(_roleUp(p, boxes)).top,
    for (final b in boxes) b.top,
  ].reduce(math.min);

  /// The cheapest way down to this one, and what it costs.
  _Way? above;
  double total = 0;

  double under(_Way other) {
    if (other.lowest <= highest) return 0;
    final on = boxes.where((b) => other.boxes.any(b.overlaps)).length;
    if (on > 0) return _never * on;
    final both = [...other.boxes, ...boxes];
    return _wordsOff(other.row, both) -
        other.off +
        _wordsOff(row, [
          ...?other.above?.boxes,
          ...both,
        ], ceiling: other.highest) -
        off;
  }
}

/// Lays every row. Where one has no room on one height or stands on a word,
/// each row takes the way that together cover no word; else cover fewest
/// middle words, then push role words least far off their cards. Returns whether
/// every row has room; [harmless]: and no word is covered, or it gives up.
bool _layAll(BoldBoard board, List<_Piece> pieces, {bool harmless = false}) {
  final rows = _rowsOf(pieces);
  double off() => _wordsOff(pieces, [for (final p in pieces) ...p.boxes]);
  final fit = [for (final row in rows) _layRow(board, row, pieces)];
  final words = board.middleWords;
  if (!fit.contains(false) &&
      !pieces.any((p) => p.boxes.any((b) => words.any(b.overlaps))) &&
      off() == 0) {
    return true;
  }

  final below = harmless ? _harm : double.infinity;
  _Way? search({required bool everyBreak}) =>
      _cheapest(board, rows, pieces, everyBreak: everyBreak, below: below);
  var last = search(everyBreak: false);
  if ((last == null || last.total >= _harm) &&
      pieces.any((p) => p.names.length > 1)) {
    last = search(everyBreak: true);
  }
  if (last == null) return false;
  final chosen = <_Way>[];
  for (_Way? way = last; way != null; way = way.above) {
    chosen.add(way);
    for (final (i, p) in way.row.indexed) {
      p.at = way.at[i];
    }
  }
  _giveBowsBack(board, chosen, pieces);
  return chosen.every((way) => way.fits);
}

/// The way of the last row that ends the cheapest way through all [rows]; null
/// when it does not cost less than [below].
_Way? _cheapest(
  BoldBoard board,
  List<List<_Piece>> rows,
  List<_Piece> all, {
  required bool everyBreak,
  required double below,
}) {
  var above = <_Way>[];
  for (final row in rows) {
    final next = <_Way>[];
    for (final way in _waysFor(board, row, all, everyBreak: everyBreak)) {
      if (way.cost >= below) continue;
      way.total = above.isEmpty ? way.cost : below;
      for (final other in above) {
        if (other.total + way.cost >= way.total) break;
        final total = other.total + way.cost + way.under(other);
        if (total >= way.total) continue;
        way.total = total;
        way.above = other;
      }
      if (below.isInfinite || way.total < below) next.add(way);
    }
    if (next.isEmpty) return null;
    above = next..sort((a, b) => a.total.compareTo(b.total));
  }
  return above.first;
}

/// How often [pieces] lie on each other or on a middle card's word, and how far
/// they push role words off their cards.
(int, double) _harmOf(BoldBoard board, List<_Piece> pieces) {
  final each = [for (final p in pieces) p.boxes];
  final boxes = [for (final own in each) ...own];
  var on = boxes.where((b) => board.middleWords.any(b.overlaps)).length;
  for (final (i, own) in each.indexed) {
    for (final other in each.skip(i + 1)) {
      on += own.where((box) => other.any(box.overlaps)).length;
    }
  }
  return (on, _wordsOff(pieces, boxes));
}

void _giveBowsBack(BoldBoard board, List<_Way> chosen, List<_Piece> pieces) {
  for (final way in chosen.where((w) => w.bare)) {
    for (final p in way.row.where((p) => p.bare)) {
      final before = [for (final q in way.row) q.at];
      final (on, off) = _harmOf(board, pieces);
      p.bare = false;
      final fits = _lay(
        board,
        way.row,
        pieces,
        way.spots,
        way.broken,
        _Packs(way.row),
      );
      final (nowOn, nowOff) = _harmOf(board, pieces);
      if (fits && nowOn <= on && nowOff <= off) continue;
      for (final (i, q) in way.row.indexed) {
        q.at = before[i];
      }
    }
  }
}

/// The ways [row] fits, or on a board too narrow for any, the one that comes
/// nearest. [everyBreak]: with every choice of names on two lines,
/// not only the long ones or all.
List<_Way> _waysFor(
  BoldBoard board,
  List<_Piece> row,
  List<_Piece> all, {
  required bool everyBreak,
}) {
  final ways = <_Way>[];
  final seen = HashSet<List<Rect>>(
    equals: listEquals,
    hashCode: Object.hashAll,
  );
  final bows = row.any((p) => p.seat.hangings > 0);
  final canBreak = {
    for (final (i, p) in row.indexed)
      if (p.names.length > 1) i,
  };
  var breaks = [<int>{}];
  for (final i in canBreak) {
    breaks = [
      for (final set in breaks) ...[
        set,
        {...set, i},
      ],
    ];
  }
  if (!everyBreak) breaks = [if (canBreak.isNotEmpty) canBreak];
  for (final bare in [false, if (bows) true]) {
    for (final p in row) {
      p.bare = bare && p.seat.hangings > 0;
    }
    final packs = _Packs(row);
    for (final spots in [null, ..._spotsFor(row.length)]) {
      if (spots != null &&
          spots.indexed.any((s) => s.$2.stacked && row[s.$1].arrows.isEmpty)) {
        continue;
      }
      for (final broken in [null, if (spots != null) ...breaks]) {
        if (!_lay(board, row, all, spots, broken, packs)) continue;
        final boxes = [for (final p in row) ...p.boxes];
        if (!seen.add(boxes)) continue;
        ways.add(_Way(row, spots, boxes: boxes, broken: broken, bare: bare));
      }
    }
  }
  if (ways.isEmpty) {
    _lay(board, row, all, null, null, _Packs(row));
    final boxes = [for (final p in row) ...p.boxes];
    ways.add(
      _Way(row, null, boxes: boxes, broken: null, bare: bows, fits: false),
    );
  }
  return ways;
}

/// What [_pack] made of the names of one row that share a height: most ways to
/// lay the row differ only in which height that is.
class _Packs {
  _Packs(this.row);

  final List<_Piece> row;
  final _known = <int, List<_At>?>{};

  /// Nothing that moved down or is stacked ends lower than the lowest name.
  late final floor =
      row.first.board.seats.map((s) => s.dy).reduce(math.max) +
      row.first.board.card.height / 2 -
      BoldMetrics.overCard +
      BoldMetrics.nameHeight(row.first.board.nameSize, 1);

  bool pack(
    List<_Piece> level,
    double lo,
    double hi, {
    required bool breakLong,
  }) {
    var key = breakLong ? 1 : 0;
    for (final p in row) {
      key *= 5;
      if (level.contains(p)) key += 1 + p.name + (p.stacked ? 2 : 0);
    }
    if (!_known.containsKey(key)) {
      final fits = _pack(level, lo, hi, breakLong: breakLong);
      _known[key] = fits ? [for (final p in level) p.at] : null;
      return fits;
    }
    final known = _known[key];
    if (known == null) return false;
    for (final (i, p) in level.indexed) {
      p.at = known[i];
    }
    return true;
  }
}

/// Lays [row] as [spots] say; false when it does not fit.
bool _lay(
  BoldBoard board,
  List<_Piece> row,
  List<_Piece> all,
  List<_Spot>? spots,
  Set<int>? broken,
  _Packs packs,
) {
  for (final p in row) {
    p.reset();
  }
  if (spots == null) return _layRow(board, row, all);
  if (!_layWay(board, row, spots, broken, packs)) return false;
  for (final p in row) {
    if ((p.down > 0 || p.stacked) && p.lowest > packs.floor) return false;
  }
  return true;
}

/// Lays [row] as [way] says, each height packed as a row of its own and moved
/// no further than it must to clear the heights before it.
bool _layWay(
  BoldBoard board,
  List<_Piece> row,
  List<_Spot> way,
  Set<int>? broken,
  _Packs packs,
) {
  const lo = BoldMetrics.edge;
  final hi = board.width - BoldMetrics.edge;
  for (final (i, p) in row.indexed) {
    p.stacked = way[i].stacked;
    if (broken != null && broken.contains(i)) p.name = 1;
  }
  final laid = <Rect>[];
  for (final height in [0, 1, 2, -1]) {
    final level = [
      for (final (i, p) in row.indexed)
        if (way[i].height == height) p,
    ];
    if (level.isEmpty) continue;
    if (!packs.pack(level, lo, hi, breakLong: broken == null)) return false;
    for (final (i, p) in row.indexed) {
      if (way[i].height != height || !way[i].lifted) continue;
      p.down = p.bottom - p.lowest;
    }
    if (height == 0) _clearMiddleWords(board, level);
    if (laid.isNotEmpty) {
      for (final p in level) {
        _moveClear(p, laid, up: height > 0);
      }
    }
    for (final p in level) {
      laid.addAll(p.boxes);
    }
  }
  return true;
}

void _moveClear(_Piece piece, List<Rect> laid, {required bool up}) {
  while (true) {
    var by = 0.0;
    for (final box in piece.boxes) {
      for (final other in laid) {
        if (!box.overlaps(other)) continue;
        by = math.max(by, up ? box.bottom - other.top : other.bottom - box.top);
      }
    }
    if (by == 0) return;
    by += .01;
    piece.down += up ? -by : by;
  }
}

final _spots = <int, List<List<_Spot>>>{};

/// Every way to lay a row of [count] names, the least moved first.
List<List<_Spot>> _spotsFor(int count) => _spots.putIfAbsent(count, () {
  const middleFirst = [
    _Spot.up, _Spot.home, _Spot.upTwice, _Spot.down, //
    _Spot.stack, _Spot.stackLifted, _Spot.stackUp,
  ];
  var ways = [<_Spot>[]];
  for (var i = 0; i < count; i++) {
    ways = [
      for (final way in ways)
        for (final spot in i.isOdd ? middleFirst : _Spot.values) [...way, spot],
    ];
  }
  int moved(List<_Spot> way) => way.fold(0, (sum, s) => sum + s.moved);
  final sorted = [
    for (final (i, way) in ways.indexed)
      if (way.any((s) => s.height == 0)) (moved(way), i, way),
  ]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
  return [for (final (_, _, way) in sorted) way];
});

/// From the card's lower edge up to its role word, clear of [boxes].
double _roleUp(_Piece piece, List<Rect> boxes) {
  var up = BoldMetrics.wordRest;
  while (true) {
    final word = piece.word(up);
    var top = double.infinity;
    for (final box in boxes) {
      if (word.overlaps(box)) top = math.min(top, box.top);
    }
    if (top == double.infinity) return up;
    up = piece.card.bottom - top + BoldMetrics.wordGap;
  }
}

/// How far the role words of [pieces] are pushed off their cards, together. One
/// pushed over [ceiling] is worse than covered; a middle card's word it was
/// pushed onto is still [_touching] better than under a name.
double _wordsOff(
  List<_Piece> pieces,
  List<Rect> boxes, {
  double ceiling = double.negativeInfinity,
}) {
  var sum = 0.0;
  for (final p in pieces) {
    final up = _roleUp(p, boxes);
    final word = p.word(up);
    sum += math.max(0, p.card.top - word.top);
    if (up == BoldMetrics.wordRest) continue;
    if (word.top < ceiling) sum += _covered * 10;
    sum += _touching * p.board.middleWords.where(word.overlaps).length;
  }
  return sum;
}
