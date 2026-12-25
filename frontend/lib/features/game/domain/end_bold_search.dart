part of 'end_bold_votes.dart';

/// The most work one search of a table may do: ways laid for each row, and
/// ways held against one above them. Counted and never timed, so that every
/// phone shows the same board. When it is spent the best table so far stands,
/// and where in that a name or arrow lies on another the search goes on.
typedef _Limit = ({int lays, int looks});

const _askedSize = (lays: 160, looks: 2000);
const _otherSizes = (lays: 80, looks: 600);
const _whereWordsBreak = (lays: 200, looks: 1200);
const _noLimit = (lays: 1 << 30, looks: 1 << 30);

/// The work done for one [BoldNames], and what is left of a [_Limit].
class _Work {
  int laid = 0, looked = 0;
  int _lays = 0, _end = 0;

  void share(_Limit limit) {
    _lays = limit.lays;
    _end = looked + limit.looks;
  }

  bool get isSpent => looked >= _end;
}

/// The board with its names at one size, laid as far as is asked for.
class _Table {
  _Table(this.board, List<_Piece> pieces, BoldNames texts, this.limit)
    : _work = texts._work,
      _rows = [
        for (final row in _rowsOf(pieces)) _Row(board, row, pieces, texts),
      ];

  final BoldBoard board;
  final _Limit limit;
  final _Work _work;
  final List<_Row> _rows;
  late final _found = [for (final row in _rows) _Found(row, _work)];

  /// Every row on one height; where one has no room so or stands on a word,
  /// each row takes the way that together cover no word and push none off its
  /// card, with the least moves. Null: none was found.
  _Laid? harmless() {
    final stands = <_Stand>[];
    var fits = true;
    for (final row in _rows) {
      final (laid, fit) = row.flat(bare: 0);
      stands.addAll(laid);
      fits = fits && fit;
    }
    if (fits &&
        !board.middleWords.any((w) => stands.any((s) => s.on(w))) &&
        _wordsOff(stands).$1 == 0) {
      return _Laid(board, _bySeat(stands), fits: true);
    }

    _work.share(limit);
    var best = _harmless(_found, _work);
    if (best == null && _rows.any((r) => r.canBreak != 0)) {
      for (final row in _found) {
        row.breakAny();
      }
      best = _harmless(_found, _work);
    }
    return best == null ? null : _laid(best);
  }

  /// Covers fewest middle words, then pushes role words least far off their
  /// cards, when there is no [harmless]; null: not for less than [below].
  _Laid? cheapest({double below = double.infinity}) {
    _work.share(limit);
    var best = _cheapestOfAll(below);
    if (best != null && best.total >= _never || _found.any((r) => !r.fits)) {
      _work.share(_noLimit);
      for (final row in _found) {
        row.addRare();
      }
      best = _cheapestOfAll(below);
    }
    return best == null ? null : _laid(best);
  }

  _Best? _cheapestOfAll(double below) =>
      _cheapest([for (final row in _found) row.all()], _work, below: below);

  _Laid _laid(_Best best) => _Laid(
    board,
    _giveBowsBack(board, best.ways),
    fits: best.ways.every((way) => way.fits),
  );
}

/// A way for each row, the last row's first, and what they cost together.
typedef _Best = ({List<_Way> ways, double total});

/// Of ways that cost the same the first found comes first.
int _first(double a, double b, _Way x, _Way y) {
  if (a == b) return x.order - y.order;
  return a < b ? -1 : 1;
}

/// The cheapest ways through all [rows] that cost less than [below], the first
/// found of equals; null when there are none. It looks at the few cheapest ways
/// of each row first: what they cost together leaves out most of the others.
_Best? _cheapest(List<List<_Way>> rows, _Work work, {required double below}) {
  if (rows.any((ways) => ways.isEmpty)) return null;
  var least = 0.0;
  final sorted = [
    for (final ways in below > _harm ? _apart(rows, work) : rows)
      [...ways]..sort((a, b) => _first(a.cost, b.cost, a, b)),
  ];
  for (final ways in sorted) {
    least += ways.first.cost;
  }
  _Best? best;
  for (var most = 24; ; most *= 4) {
    var all = true;
    final few = <List<_Way>>[];
    for (final ways in sorted) {
      final room = (best?.total ?? below) - (least - ways.first.cost);
      var count = 0;
      while (count < ways.length && ways[count].cost < room) {
        count++;
      }
      if (count == 0) return best;
      all = all && count <= most;
      few.add(ways.sublist(0, math.min(count, most)));
    }
    best = _through(few, work, best, below: below) ?? best;
    final stands = best != null && best.total < _never;
    if (all || stands && work.isSpent) return best;
  }
}

/// [rows] without the ways that lie on every way of the next row; as they are
/// when that leaves a row none.
List<List<_Way>> _apart(List<List<_Way>> rows, _Work work) {
  final kept = [rows.last];
  for (var i = rows.length - 2; i >= 0; i--) {
    final some = <_Way>[];
    for (final way in rows[i]) {
      for (final under in kept.last) {
        work.looked++;
        if (under.meets(way) == 0) {
          some.add(way);
          break;
        }
      }
    }
    if (some.isEmpty) return rows;
    kept.add(some);
  }
  return [...kept.reversed];
}

/// The cheapest ways through all [rows], each sorted by cost, that cost less
/// than [below] and than [best]; null when there are none, or when the work is
/// spent and [best] can stand.
_Best? _through(
  List<List<_Way>> rows,
  _Work work,
  _Best? best, {
  required double below,
}) {
  final canStop = best != null && best.total < _never;
  final most = best?.total ?? below;
  var rest = 0.0;
  for (final ways in rows) {
    rest += ways.first.cost;
  }
  var above = <_Way>[];
  for (final (i, ways) in rows.indexed) {
    rest -= ways.first.cost;
    final next = <_Way>[];
    for (final way in ways) {
      if (canStop && work.isSpent) return null;
      way.above = null;
      if (i == 0) {
        way.total = way.cost;
        next.add(way);
        continue;
      }
      var room = most - math.max(rest, 0);
      for (final other in above) {
        final least = other.total + way.cost;
        if (least >= room) break;
        work.looked++;
        final met = way.meets(other);
        final total =
            least + (met > 0 ? _never * met : way.under(other, room - least));
        if (total >= room) continue;
        room = total;
        way
          ..total = total
          ..above = other;
      }
      if (way.above != null) next.add(way);
    }
    if (next.isEmpty) return null;
    above = next..sort((a, b) => _first(a.total, b.total, a, b));
  }
  final ways = <_Way>[];
  for (_Way? way = above.first; way != null; way = way.above) {
    ways.add(way);
  }
  return (ways: ways, total: above.first.total);
}

/// The cheapest ways through all [rows] that cover no word and push none off
/// its card; null: none was found. It lays no more than it must: the least
/// moved first, and none that would be moved more than the best.
_Best? _harmless(List<_Found> rows, _Work work) {
  var least = 0;
  for (final row in rows) {
    if (!row.findOne()) return null;
    least += row.least;
  }
  _Best? best;
  for (var more = 4; ; more *= 2) {
    // By now there most often is none.
    if (best == null && more >= 64) return _fromBelow(rows, work);
    var all = true;
    for (final row in rows) {
      all = row.upTo(row.least + more) && all;
    }
    best =
        _cheapest(
          [for (final row in rows) row.harmless],
          work,
          below: best?.total ?? _harm,
        ) ??
        best;
    if (all ||
        work.isSpent ||
        best != null && best.total <= (least + more + .5) * _moved) {
      return best;
    }
  }
}

/// The same for [rows] that seem to have none: from the last one up it keeps
/// only the ways that one in the next row clears, since most tables that have
/// no way through show it between the last two.
_Best? _fromBelow(List<_Found> rows, _Work work) {
  final kept = <List<_Way>>[];
  for (final row in rows.reversed) {
    row.layAll();
    final ways = kept.isEmpty
        ? [...row.harmless]
        : _clearOfOne(row.harmless, kept.last, work);
    if (ways.isEmpty) return null;
    kept.add(ways);
  }
  return _cheapest([...kept.reversed], work, below: _harm);
}

/// Those of [ways] that one of [next], the row under them, clears.
List<_Way> _clearOfOne(List<_Way> ways, List<_Way> next, _Work work) {
  final some = <_Way>[];
  for (final way in ways) {
    way.above = null;
    for (final under in next) {
      work.looked++;
      if (under.meets(way) == 0 && under.under(way, _harm) < _harm) {
        some.add(way);
        break;
      }
    }
  }
  return some;
}

/// Some ways to lay a row, the least moved first: its names packed as [packs]
/// has them on each of [spots], with each choice of [breaks].
class _Line {
  _Line(this.packs, this.breaks, this.spots, {this.isFlat = false});

  final _Packs packs;
  final List<int> breaks;
  final List<_Spots> spots;

  final bool isFlat;

  /// The next of [spots]; before them the one height.
  late int at = isFlat ? -1 : 0;

  bool get isDone => at == spots.length;

  int get cost =>
      (packs.bare == 0 ? 0 : _bare * 4) + (at < 0 ? 0 : spots[at].moved);
}

/// The ways of one row, laid as they are asked for.
class _Found {
  _Found(this.row, this._work) {
    for (final packs in row.packs) {
      _lines.add(
        _Line(packs, row.breaks(every: false), _spots(), isFlat: true),
      );
    }
  }

  final _Row row;
  final _Work _work;
  final _lines = <_Line>[];

  /// The choices of names on two lines that were laid, a bit each, for each of
  /// [_Spots.of]: with bows, then without.
  late final _done = [
    for (final _ in row.packs) Uint8List(_Spots.of(row.names.length).length),
  ];
  final _laid = <_Way>[];
  final _like = List<_Way?>.filled(64, null);
  int _lays = 0;

  final harmless = <_Way>[];

  /// What the first of [harmless] costs at least.
  int least = 0;

  bool fits = true;

  bool get _isSpent => _lays >= _work._lays && _laid.isNotEmpty;

  List<_Spots> _spots({bool rare = false}) =>
      _Spots.some(row.names.length, rare: rare);

  /// From now on with every choice of names on two lines, not only the long
  /// ones or all.
  void breakAny() {
    if (row.canBreak == 0) return;
    for (final packs in row.packs) {
      _lines.add(_Line(packs, row.breaks(every: true), _spots()));
    }
  }

  void addRare() {
    for (final packs in row.packs) {
      _lines.add(_Line(packs, row.breaks(every: true), _spots(rare: true)));
    }
  }

  /// Lays all that are moved by up to [limit]; whether there are no more, or no
  /// more may be laid.
  bool upTo(int limit, {bool usual = false}) {
    if (_isSpent) return true;
    var all = true;
    for (final line in _lines) {
      if (usual && !line.isFlat) break;
      while (!line.isDone && line.cost <= limit) {
        _next(line);
        if (_isSpent) return true;
      }
      all = all && line.isDone;
    }
    return all;
  }

  void layAll() {
    for (final usual in [true, false]) {
      for (var limit = 8; !upTo(limit, usual: usual); limit *= 2) {}
    }
  }

  bool findOne() {
    if (harmless.isNotEmpty) least = 0;
    while (harmless.isEmpty) {
      if (_isSpent) return false;
      _Line? next;
      for (final line in _lines) {
        if (line.isDone) continue;
        if (next == null || line.cost < next.cost) next = line;
      }
      if (next == null) return false;
      least = next.cost;
      _next(next);
    }
    return true;
  }

  /// Every way the row fits, or on a board too narrow for any, the one that
  /// comes nearest.
  List<_Way> all() {
    if (!fits) _laid.clear();
    layAll();
    fits = _laid.isNotEmpty;
    if (!fits) {
      final bare = row.hasBows;
      final (stands, _) = row.flat(bare: bare);
      _laid.add(
        _Way(row, null, stands, broken: _longOnes, bare: bare, fits: false),
      );
    }
    for (final way in _laid) {
      way.weigh(anyway: true);
    }
    return _laid;
  }

  void _next(_Line line) {
    final i = line.at++, packs = line.packs;
    if (i < 0) {
      final (stands, fits) = row.flat(bare: packs.bare);
      if (fits) _add(packs, null, stands, _longOnes);
      return;
    }
    final spots = line.spots[i];
    if (spots.stacked & row.noArrow != 0) return;
    final done = _done[packs.bare == 0 ? 0 : 1];
    for (final broken in line.breaks) {
      final set = packs.broken(spots, broken);
      if (done[spots.id] >> set & 1 == 1) continue;
      done[spots.id] |= 1 << set;
      final stands = packs.lay(spots, set);
      if (stands == null) continue;
      _work.laid++;
      _lays++;
      _add(packs, spots, stands, broken);
    }
  }

  /// Adds a way, unless an earlier one put every box where it does.
  void _add(_Packs packs, _Spots? spots, List<_Stand> stands, int broken) {
    final way = _Way(row, spots, stands, broken: broken, bare: packs.bare);
    var sum = way.top * 11;
    for (final s in stands) {
      sum += s.left + s.paperTop * 3 + s.paperRight * 5;
    }
    final key = sum.toInt() & 63;
    final like = _like[key];
    for (var w = like; w != null; w = w.like) {
      if (w.sameAs(way)) return;
    }
    way
      ..like = like
      ..order = _laid.length;
    _like[key] = way;
    _laid.add(way);
    if (way.weigh()) harmless.add(way);
  }
}

List<_Stand> _bySeat(List<_Stand> stands) =>
    stands..sort((a, b) => a.piece.index - b.piece.index);
