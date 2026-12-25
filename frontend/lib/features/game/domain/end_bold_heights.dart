part of 'end_bold_votes.dart';

/// Every name on the board, and whether every row has room.
typedef _Table = ({List<_Stand> stands, bool fits});

/// Lays every row. Where one has no room on one height or stands on a word,
/// each row takes the way that together cover no word; else cover fewest
/// middle words, then push role words least far off their cards. Null:
/// [harmless], and every way covers a word or pushes one off its card.
_Table? _layAll(
  BoldBoard board,
  List<_Piece> pieces,
  BoldNames texts, {
  bool harmless = false,
}) {
  final rows = [
    for (final row in _rowsOf(pieces)) _Row(board, row, pieces, texts),
  ];
  final stands = <_Stand>[];
  var fits = true;
  for (final row in rows) {
    final (laid, fit) = row.flat(bare: 0);
    stands.addAll(laid);
    fits = fits && fit;
  }
  if (fits &&
      !board.middleWords.any((w) => stands.any((s) => s.on(w))) &&
      _wordsOff(stands).$1 == 0) {
    return (stands: _bySeat(stands), fits: true);
  }

  var found = [for (final row in rows) _Found(row, everyBreak: false)];
  var last = _harmless(found);
  if (last == null && rows.any((r) => r.canBreak != 0)) {
    found = [for (final row in rows) _Found(row, everyBreak: true)];
    last = _harmless(found);
  }
  if (last == null && harmless) return null;
  // Of ways that cost the same, the sort in [_cheapest] picks one, and which
  // one goes with how many there are: with fewer laid it is often another.
  if (last == null || last.isTied) {
    last = _cheapest([
      for (final row in found) row.all(harmless: harmless),
    ], below: harmless ? _harm : double.infinity)!;
  }
  final chosen = <_Way>[];
  for (_Way? way = last; way != null; way = way.above) {
    chosen.add(way);
  }
  return (
    stands: _giveBowsBack(board, chosen),
    fits: chosen.every((way) => way.fits),
  );
}

List<_Stand> _bySeat(List<_Stand> stands) =>
    stands..sort((a, b) => a.piece.index - b.piece.index);

/// The way of the last row that ends the cheapest way through all [rows]; null
/// when it does not cost less than [below].
_Way? _cheapest(List<List<_Way>> rows, {required double below}) {
  var above = const <_Way>[];
  for (final (i, ways) in rows.indexed) {
    final next = <_Way>[];
    for (final way in ways) {
      way.row.number(way.stands);
    }
    final meets = i > 0 && ways.isNotEmpty
        ? _Meets(ways.first.row.boxes.length, above)
        : null;
    for (final way in ways) {
      way
        ..above = null
        ..tied = false
        ..total = i == 0 ? way.cost : below;
      final on = meets == null
          ? const <Uint8List>[]
          : [for (final s in way.stands) meets.of(s)];
      for (var j = 0; j < above.length; j++) {
        final other = above[j];
        final least = other.total + way.cost;
        if (least > way.total) break;
        way.row.texts.looked++;
        var met = 0;
        for (var k = 0; k < on.length; k++) {
          met += on[k][j];
        }
        final total =
            least +
            (met > 0 ? _never * met : way.under(other, way.total - least));
        if (total > way.total || total == below) continue;
        way.tied = total == way.total;
        if (way.tied) continue;
        way
          ..total = total
          ..above = other;
      }
      if (i == 0 || way.above != null) next.add(way);
    }
    if (next.isEmpty) return null;
    above = next
      ..sort(
        (a, b) => a.total < b.total
            ? -1
            : a.total > b.total
            ? 1
            : 0,
      );
  }
  final last = above.first;
  if (above.length > 1 && above[1].total == last.total) last.tied = true;
  return last;
}

/// The end of the cheapest way through all [rows] that covers no word and
/// pushes none off its card; null: there is none. It lays no more than it must:
/// the least moved first, and none that would be moved more than the best.
_Way? _harmless(List<_Found> rows) {
  var least = 0;
  for (final row in rows) {
    if (!row.findOne()) return null;
    least += row.least;
  }
  for (var more = 4; ; more *= 2) {
    var all = true;
    for (final row in rows) {
      all = row.upTo(row.least + more) && all;
    }
    final last = _cheapest([
      for (final row in rows) row.harmless,
    ], below: _harm);
    if (all || last != null && last.total <= (least + more + .5) * _moved) {
      return last;
    }
  }
}

/// The ways of one row, laid as they are asked for. [everyBreak]: with every
/// choice of names on two lines, not only the long ones or all.
class _Found {
  _Found(this.row, {required bool everyBreak})
    : _breaks = row.breaks(every: everyBreak),
      _spots = _Spots.of(row.names.length),
      _packs = [_Packs(row, 0), if (row.hasBows != 0) _Packs(row, row.hasBows)];

  final _Row row;
  final List<int> _breaks;
  final List<_Spots> _spots;

  /// With bows, then without.
  final List<_Packs> _packs;

  /// The next of [_spots] for each, one row on one height before them.
  final _at = [-1, -1];
  final _laid = [<_Way>[], <_Way>[]];
  final _like = List<_Way?>.filled(64, null);

  /// Those that cover no word and push none off its card.
  final harmless = <_Way>[];

  /// What the first of [harmless] costs at least.
  int least = 0;

  int _cost(int bare) =>
      bare * _bare * 4 + (_at[bare] < 0 ? 0 : _spots[_at[bare]].moved);

  /// Lays all that are moved by up to [limit]; whether there are no more.
  bool upTo(int limit) {
    var all = true;
    for (var bare = 0; bare < _packs.length; bare++) {
      while (_at[bare] < _spots.length && _cost(bare) <= limit) {
        _next(bare);
      }
      all = all && _at[bare] == _spots.length;
    }
    return all;
  }

  bool findOne() {
    while (harmless.isEmpty) {
      var bare = -1;
      for (var i = 0; i < _packs.length; i++) {
        if (_at[i] == _spots.length) continue;
        if (bare < 0 || _cost(i) < _cost(bare)) bare = i;
      }
      if (bare < 0) return false;
      least = _cost(bare);
      _next(bare);
    }
    return true;
  }

  /// Every way the row fits or is [harmless], or on a board too narrow for any,
  /// the one that comes nearest.
  List<_Way> all({required bool harmless}) {
    upTo(1 << 30);
    final ways = [
      for (final laid in _laid)
        for (final way in laid)
          if (way.weigh(anyway: !harmless)) way else if (!harmless) way,
    ];
    if (ways.isNotEmpty || harmless) return ways;
    final (stands, _) = row.flat(bare: row.hasBows);
    return [
      _Way(row, null, stands, broken: _longOnes, bare: row.hasBows, fits: false)
        ..weigh(anyway: true),
    ];
  }

  void _next(int bare) {
    final i = _at[bare]++, packs = _packs[bare];
    if (i < 0) {
      final (stands, fits) = row.flat(bare: packs.bare);
      if (fits) _add(bare, null, stands, _longOnes);
      return;
    }
    final spots = _spots[i];
    if (spots.stacked & row.noArrow != 0) return;
    for (final broken in _breaks) {
      row.texts.laid++;
      final stands = packs.lay(spots, broken);
      if (stands != null) _add(bare, spots, stands, broken);
    }
  }

  /// Adds a way, unless an earlier one put every box where it does.
  void _add(int bare, _Spots? spots, List<_Stand> stands, int broken) {
    final way = _Way(
      row,
      spots,
      stands,
      broken: broken,
      bare: _packs[bare].bare,
    );
    var sum = way.top * 11;
    for (final s in stands) {
      sum += s.left + s.paperTop * 3 + s.paperRight * 5;
    }
    final key = sum.toInt() & 63;
    final like = _like[key];
    for (var w = like; w != null; w = w.like) {
      if (w.sameAs(way)) return;
    }
    way.like = like;
    _like[key] = way;
    _laid[bare].add(way);
    if (way.weigh()) harmless.add(way);
  }
}

/// How often [stands] lie on each other or on a middle card's word.
int _onEachOther(BoldBoard board, List<_Stand> stands) {
  var on = 0;
  for (final (i, s) in stands.indexed) {
    final words = board.middleWords;
    if (words.any(s.paperOnBox)) on++;
    if (words.any(s.arrowOnBox)) on++;
    for (var j = i + 1; j < stands.length; j++) {
      on += _bits(s.boxesOn(stands[j]));
    }
  }
  return on;
}

/// The names as [chosen], with every bow that can be had back.
List<_Stand> _giveBowsBack(BoldBoard board, List<_Way> chosen) {
  var stands = _bySeat([for (final way in chosen) ...way.stands]);
  for (final way in chosen) {
    var bare = way.bare;
    for (var i = 0; i < way.stands.length; i++) {
      if (bare >> i & 1 == 0) continue;
      final less = bare & ~(1 << i);
      final spots = way.spots;
      List<_Stand>? row;
      if (spots == null) {
        final (laid, fits) = way.row.flat(bare: less);
        if (fits) row = laid;
      } else {
        row = _Packs(way.row, less).lay(spots, way.broken);
      }
      if (row == null) continue;
      final now = [...stands];
      for (final s in row) {
        now[s.piece.index] = s;
      }
      if (_onEachOther(board, now) > _onEachOther(board, stands) ||
          _wordsOff(now).$1 > _wordsOff(stands).$1) {
        continue;
      }
      stands = now;
      bare = less;
    }
  }
  return stands;
}

/// From the card's lower edge up to its role word, clear of the boxes of [a],
/// [b] and [c].
double _roleUp(
  _Piece piece,
  List<_Stand> a, [
  List<_Stand>? b,
  List<_Stand>? c,
]) {
  var up = BoldMetrics.wordRest;
  while (true) {
    final top = piece.wordTop(up), bottom = top + piece.wordHeight;
    var over = _topOver(piece, top, bottom, a, double.infinity);
    if (b != null) over = _topOver(piece, top, bottom, b, over);
    if (c != null) over = _topOver(piece, top, bottom, c, over);
    if (over == double.infinity) return up;
    up = piece.cardBottom - over + BoldMetrics.wordGap;
  }
}

/// The highest edge of [least] and of the boxes of [stands] that lie on the
/// role word of [piece] between [top] and [bottom].
double _topOver(
  _Piece piece,
  double top,
  double bottom,
  List<_Stand> stands,
  double least,
) {
  final left = piece.wordLeft, right = piece.wordRight;
  var over = least;
  for (var i = 0; i < stands.length; i++) {
    final s = stands[i];
    if (s.paperTop < over && s.paperOn(left, top, right, bottom)) {
      over = s.paperTop;
    }
    if (s.arrowTop < over && s.arrowOn(left, top, right, bottom)) {
      over = s.arrowTop;
    }
  }
  return over;
}

/// [sum] and how far the role word of [p], [up] from its card's lower edge, is
/// off its card. One pushed over [ceiling] is worse than covered; a middle
/// card's word it was pushed onto is still [_touching] better than under a name.
double _addOff(
  double sum,
  _Piece p,
  double up, {
  double ceiling = double.negativeInfinity,
}) {
  final top = p.wordTop(up);
  var off = sum + math.max(0, p.cardTop - top);
  if (up == BoldMetrics.wordRest) return off;
  if (top < ceiling) off += _covered * 10;
  var touching = 0;
  for (final word in p.board.middleWords) {
    if (p.wordLeft < word.right &&
        word.left < p.wordRight &&
        top < word.bottom &&
        word.top < top + p.wordHeight) {
      touching++;
    }
  }
  return off + _touching * touching;
}

/// How far the role words of [stands] are off their cards: together, and the
/// worst.
(double, double) _wordsOff(List<_Stand> stands) {
  var sum = 0.0, worst = 0.0;
  for (final s in stands) {
    final up = _roleUp(s.piece, stands);
    sum = _addOff(sum, s.piece, up);
    worst = math.max(worst, _addOff(0, s.piece, up));
  }
  return (sum, worst);
}
