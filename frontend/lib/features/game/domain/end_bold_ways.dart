part of 'end_bold_votes.dart';

/// Where one name of a crowded row may go: on the row's height, up its card by
/// one paper's height or two, or down one; with its arrow at its right end or
/// [stacked] under it. A stack on the row's height hangs over the card below,
/// [lifted] it ends where a name does.
enum _Spot {
  home(0),
  up(1, height: 1),
  upTwice(2, height: 2),
  down(6, height: -1),
  stack(20, stacked: true),
  stackLifted(21, stacked: true, lifted: true),
  stackUp(23, height: 1, stacked: true, lifted: true);

  const _Spot(
    this.moved, {
    this.height = 0,
    this.stacked = false,
    this.lifted = false,
  });

  final int moved, height;
  final bool stacked, lifted;
}

/// What a way costs, where a role word one pixel off its card costs one and
/// a name moved one paper's height a [_moved].
const _covered = 1e3, _touching = 1e2, _never = 1e6, _moved = 1e-6;

/// From here on a way's cost is more than its moves.
const _harm = .01;

/// Bows are left out before an arrow leaves its place at the name's right end.
const _bare = 10;

/// The names of one row on one height.
class _Level {
  _Level(List<_Spot> each, this.height)
    : places = [
        for (final (i, s) in each.indexed)
          if (s.height == height) i,
      ] {
    for (final i in places) {
      final spot = each[i];
      set |= 1 << i;
      if (spot.stacked) stacked |= 1 << i;
      if (spot.lifted) lifted |= 1 << i;
    }
  }

  final int height;

  /// By their place in the row; [set] is the same, a bit each.
  final List<int> places;
  int set = 0, stacked = 0, lifted = 0;
}

/// A spot for each name of a row.
class _Spots {
  _Spots(this.moved, this.id, List<_Spot> each)
    : rare =
          each.length > 2 &&
          (each.any((s) => s.height < 0 || s.stacked && !s.lifted) ||
              each.any((s) => s.height == 2) && each.any((s) => s.stacked)),
      levels = [
        for (final height in const [0, 1, 2, -1])
          if (each.any((s) => s.height == height)) _Level(each, height),
      ] {
    for (final level in levels) {
      stacked |= level.stacked;
    }
  }

  /// [id]: its place among all for as many names.
  final int moved, id;

  /// Of the board tests' tables none is laid so: only tried where nothing else
  /// keeps the names and arrows off each other.
  final bool rare;

  /// The row's own height first.
  final List<_Level> levels;
  int stacked = 0;

  static final _known = <int, List<_Spots>>{};

  /// Every way to lay a row of [count] names, the least moved first.
  static List<_Spots> of(int count) => _known[count] ??= _all(count);

  static final _usual = <int, List<_Spots>>{}, _rare = <int, List<_Spots>>{};

  /// Those [of] a row of [count] names that are [rare], or the others.
  static List<_Spots> some(int count, {required bool rare}) =>
      (rare ? _rare : _usual)[count] ??= [
        for (final spots in of(count))
          if (spots.rare == rare) spots,
      ];

  static List<_Spots> _all(int count) {
    const middleFirst = [
      _Spot.up, _Spot.home, _Spot.upTwice, _Spot.down, //
      _Spot.stack, _Spot.stackLifted, _Spot.stackUp,
    ];
    var ways = [<_Spot>[]];
    for (var i = 0; i < count; i++) {
      final spots = i.isOdd ? middleFirst : _Spot.values;
      ways = [
        for (final way in ways)
          for (final spot in spots) [...way, spot],
      ];
    }
    final byMoved = [
      for (var i = 0; i <= _Spot.stackUp.moved * count; i++) <List<_Spot>>[],
    ];
    for (final way in ways) {
      var moved = 0;
      var stays = false, raised = false, twice = false;
      for (final spot in way) {
        moved += spot.moved;
        stays = stays || spot.height == 0;
        raised = raised || spot.height == 1;
        twice = twice || spot.height == 2;
      }
      // With no name one height up, two up is the same place.
      if (stays && (raised || !twice)) byMoved[moved].add(way);
    }
    var id = 0;
    return [
      for (final (moved, ways) in byMoved.indexed)
        for (final way in ways) _Spots(1 + moved * 4, id++, way),
    ];
  }
}

/// The long names go on two lines where they must; else a bit for each name
/// that does.
const _longOnes = -1;

int _bits(int set) {
  var count = 0;
  for (var left = set; left > 0; left >>= 1) {
    count += left & 1;
  }
  return count;
}

/// One row, and what every way to lay it has the same.
class _Row {
  _Row(this.board, this.names, this.all, this.texts)
    : floor =
          board.seats.map((s) => s.dy).reduce(math.max) +
          board.card.height / 2 -
          BoldMetrics.overCard +
          names.first.oneLine {
    for (final (i, p) in names.indexed) {
      if (p.canBreak) canBreak |= 1 << i;
      if (p.canBreak && p.said.letters > BoldMetrics.longName) {
        longOnes |= 1 << i;
      }
      if (p.seat.hangings > 0) hasBows |= 1 << i;
      if (p.arrows.isEmpty) noArrow |= 1 << i;
      canTouch =
          canTouch ||
          board.middleWords.any(
            (w) => p.wordLeft < w.right && w.left < p.wordRight,
          );
      wordsBottom = math.max(
        wordsBottom,
        p.wordTop(BoldMetrics.wordRest) + p.wordHeight,
      );
    }
  }

  final BoldBoard board;
  final List<_Piece> names, all;
  final BoldNames texts;

  /// Its names packed with bows, then without.
  late final packs = [_Packs(this, 0), if (hasBows != 0) _Packs(this, hasBows)];

  /// Nothing that moved down or is stacked ends lower than the lowest name.
  final double floor;

  /// A bit for each name, by its place in the row.
  int canBreak = 0, longOnes = 0, hasBows = 0, noArrow = 0;

  /// Whether a role word can come up to a middle card's; else the higher it
  /// goes, the more it costs.
  bool canTouch = false;

  /// The lower edge of the lowest role word at rest.
  double wordsBottom = double.negativeInfinity;

  /// Which names go on two lines: the long ones, and all or with [every]
  /// each choice.
  List<int> breaks({required bool every}) {
    if (!every) return [_longOnes, if (canBreak != 0) canBreak];
    var breaks = [0];
    for (var i = 0; i < names.length; i++) {
      if (canBreak >> i & 1 == 0) continue;
      breaks = [
        for (final set in breaks) ...[set, set | 1 << i],
      ];
    }
    return [_longOnes, ...breaks];
  }

  void _leaveOut(int bare) {
    for (final (i, p) in names.indexed) {
      p.bare = bare >> i & 1 == 1;
    }
  }

  /// The row on one height; the second is false when it does not fit.
  (List<_Stand>, bool) flat({required int bare}) {
    _leaveOut(bare);
    return _layRow(board, names, all);
  }
}

/// The names of [row] packed, a height at a time, with the bows of [bare] left
/// out: most ways to lay a row differ only in which height the same names
/// are on.
class _Packs {
  _Packs(this.row, this.bare)
    : _raised = List.filled(_power(5, row.names.length), null),
      _own = List.filled(_power(7, row.names.length), null);

  final _Row row;
  final int bare;
  final List<List<_Stand>?> _raised, _own;

  static const _noRoom = <_Stand>[];

  static int _power(int of, int count) {
    var power = 1;
    for (var i = 0; i < count; i++) {
      power *= of;
    }
    return power;
  }

  /// The names on two lines when [spots] are laid with [broken]: the long ones
  /// only on a height that has no room for them whole.
  int broken(_Spots spots, int broken) {
    if (broken != _longOnes) return broken;
    var set = 0;
    for (final level in spots.levels) {
      if (level.set & row.longOnes == 0) continue;
      final whole = _pack5(level, 0);
      var gave = whole.isEmpty;
      for (var i = 0; i < whole.length && !gave; i++) {
        gave = whole[i].arrow > 0 || whole[i].bow > 0;
      }
      if (gave) set |= level.set & row.longOnes;
    }
    return set;
  }

  /// The names at [level] packed as a row of its own, by their place in it; a
  /// stack stands lifted.
  List<_Stand> _pack5(_Level level, int broken) {
    var key = 0;
    for (var i = row.names.length - 1; i >= 0; i--) {
      key *= 5;
      if (level.set >> i & 1 == 0) continue;
      key += 1 + (level.stacked >> i & 1) * 2;
      key += broken >> i & 1;
    }
    return _raised[key] ??= _packed(level, broken);
  }

  List<_Stand> _packed(_Level level, int broken) {
    final names = <_Piece>[];
    row._leaveOut(bare);
    for (final i in level.places) {
      final p = row.names[i]
        ..reset()
        ..stacked = level.stacked >> i & 1 == 1;
      p.name = broken >> i & 1;
      names.add(p);
    }
    final hi = row.board.width - BoldMetrics.edge;
    if (!_pack(names, BoldMetrics.edge, hi, breakLong: false)) {
      return _noRoom;
    }
    final stands = [for (final p in names) _Stand(p)];
    for (final s in stands) {
      if (s.stacked) s.moveTo(s.bottom - s.lowest);
    }
    return stands;
  }

  /// The names that stay on the row's own height, by their place in the row
  /// (whatever stands there for the others).
  List<_Stand> _stay(_Level level, int broken) {
    var key = 0;
    for (var i = row.names.length - 1; i >= 0; i--) {
      key *= 7;
      if (level.set >> i & 1 == 0) continue;
      key += 1 + (level.stacked >> i & 1) + (level.lifted >> i & 1);
      key += (broken >> i & 1) * 3;
    }
    return _own[key] ??= _staying(level, broken);
  }

  List<_Stand> _staying(_Level level, int broken) {
    final packed = _pack5(level, broken);
    if (packed.isEmpty) return _noRoom;
    final stands = List.filled(row.names.length, packed.first, growable: true);
    for (final (k, i) in level.places.indexed) {
      final s = stands[i] = packed[k].copy();
      if (s.stacked && level.lifted >> i & 1 == 0) s.moveTo(0);
      _clearMiddleWords(row.board, s);
      if ((s.down > 0 || s.stacked) && s.lowest > row.floor) return _noRoom;
    }
    return stands;
  }

  /// The row as [spots] say, each height moved no further than it must to
  /// clear the heights before it; null when it does not fit.
  List<_Stand>? lay(_Spots spots, int broken) {
    final levels = spots.levels;
    final own = _stay(levels.first, broken);
    if (own.isEmpty) return null;
    if (levels.length == 1) return own;
    for (var k = 1; k < levels.length; k++) {
      if (_pack5(levels[k], broken).isEmpty) return null;
    }
    final laid = [...own];
    var before = levels.first.set;
    for (var k = 1; k < levels.length; k++) {
      final level = levels[k];
      final pack = _pack5(level, broken);
      for (var j = 0; j < pack.length; j++) {
        final s = _clearOf(laid, before, pack[j], up: level.height > 0);
        if ((s.down > 0 || s.stacked) && s.lowest > row.floor) return null;
        laid[level.places[j]] = s;
      }
      before |= level.set;
    }
    return laid;
  }
}

/// [stand] moved until it is clear of those of [laid] that are in [set].
_Stand _clearOf(List<_Stand> laid, int set, _Stand stand, {required bool up}) {
  var s = stand;
  while (true) {
    var by = 0.0;
    for (var i = 0; i < laid.length; i++) {
      if (set >> i & 1 == 0) continue;
      final o = laid[i];
      if (o.paperOn(s.left, s.paperTop, s.paperRight, s.paperBottom)) {
        by = math.max(
          by,
          up ? s.paperBottom - o.paperTop : o.paperBottom - s.paperTop,
        );
      }
      if (o.arrowOn(s.left, s.paperTop, s.paperRight, s.paperBottom)) {
        by = math.max(
          by,
          up ? s.paperBottom - o.arrowTop : o.arrowBottom - s.paperTop,
        );
      }
      if (o.paperOn(s.arrowLeft, s.arrowTop, s.arrowRight, s.arrowBottom)) {
        by = math.max(
          by,
          up ? s.arrowBottom - o.paperTop : o.paperBottom - s.arrowTop,
        );
      }
      if (o.arrowOn(s.arrowLeft, s.arrowTop, s.arrowRight, s.arrowBottom)) {
        by = math.max(
          by,
          up ? s.arrowBottom - o.arrowTop : o.arrowBottom - s.arrowTop,
        );
      }
    }
    if (by == 0) return s;
    by += .01;
    if (identical(s, stand)) s = stand.copy();
    s.moveTo(s.down + (up ? -by : by));
  }
}

/// One way to lay a row, with what it costs before its neighbours are looked at.
class _Way {
  _Way(
    this.row,
    this.spots,
    this.stands, {
    required this.broken,
    required this.bare,
    this.fits = true,
  }) {
    for (final s in stands) {
      top = math.min(top, math.min(s.paperTop, s.arrowTop));
      lowest = math.max(lowest, math.max(s.paperBottom, s.arrowBottom));
    }
  }

  final _Row row;

  /// Null: all on one height, clear of the cards that stand up into the row.
  final _Spots? spots;
  final List<_Stand> stands;
  final int broken, bare;
  final bool fits;

  double off = 0;

  /// [_unknown] until it is weighed.
  double cost = _unknown;
  static const _unknown = -1.0;

  /// The edges of all its boxes, the upper edge of its highest role word, and
  /// of all.
  double top = double.infinity, lowest = double.negativeInfinity;
  double wordsTop = double.infinity, highest = 0;

  /// From each card's lower edge up to its role word.
  final _ups = <double>[];

  /// The cheapest way down to this one, and what it costs.
  _Way? above;
  double total = 0;

  /// How many of its row were found before it.
  int order = 0;

  /// The next with the same key in [_Found].
  _Way? like;

  /// Whether it covers no word and pushes none off its card; only then, or
  /// with [anyway], is its cost known.
  bool weigh({bool anyway = false}) {
    if (cost != _unknown) return cost < _harm;
    var covered = 0;
    for (final word in row.board.middleWords) {
      if (word.top >= lowest || word.bottom <= top) continue;
      for (final s in stands) {
        if (!s.on(word)) continue;
        covered++;
        break;
      }
      if (covered > 0 && !anyway) return false;
    }
    var off = 0.0;
    _ups.clear();
    for (final s in stands) {
      final up = _roleUp(s.piece, stands);
      off = _addOff(off, s.piece, up);
      if (off > 0 && !anyway) return false;
      _ups.add(up);
      wordsTop = math.min(wordsTop, s.piece.wordTop(up));
    }
    this.off = off;
    highest = math.min(top, wordsTop);
    var moved = spots == null ? 0 : spots!.moved + _bits(broken);
    if (bare != 0) moved += _bare * 4;
    cost = off + _covered * covered + _moved * moved;
    return cost < _harm;
  }

  /// What it costs more to stand under [other], clear of its boxes; any number
  /// over [room] when it is more than that.
  double under(_Way other, double room) {
    if (other.lowest <= highest) return 0;
    var theirs = other.off;
    if (top < other.row.wordsBottom) {
      theirs = other._offUnder(stands, null, double.negativeInfinity);
      if (!other.row.canTouch && theirs - other.off > room + _moved) {
        return double.infinity;
      }
    }
    var ours = off;
    final higher = other.above;
    if (other.lowest > wordsTop || higher != null && higher.lowest > wordsTop) {
      ours = _offUnder(other.stands, higher?.stands, other.highest);
    }
    return theirs - other.off + ours - off;
  }

  /// How far its role words are off their cards with the boxes of [a] and [b]
  /// there too; those that none of them reaches stay where they are.
  double _offUnder(List<_Stand> a, List<_Stand>? b, double ceiling) {
    var off = 0.0;
    for (var i = 0; i < stands.length; i++) {
      final p = stands[i].piece;
      var up = _ups[i];
      if (_reach(p, up, a) || b != null && _reach(p, up, b)) {
        up = _roleUp(p, a, stands, b);
      }
      off = _addOff(off, p, up, ceiling: ceiling);
    }
    return off;
  }

  /// Whether a box of [stands] lies on the role word of [p] at [up], or where
  /// it passed on its way there.
  static bool _reach(_Piece p, double up, List<_Stand> stands) {
    final left = p.wordLeft, right = p.wordRight;
    final top = p.wordTop(up);
    final bottom = p.wordTop(BoldMetrics.wordRest) + p.wordHeight;
    for (var i = 0; i < stands.length; i++) {
      final s = stands[i];
      if (s.paperOn(left, top, right, bottom) ||
          s.arrowOn(left, top, right, bottom)) {
        return true;
      }
    }
    return false;
  }

  /// How many of its boxes lie on one of [other].
  int meets(_Way other) {
    if (other.lowest <= top) return 0;
    var met = 0;
    for (var i = 0; i < stands.length; i++) {
      final s = stands[i];
      if (s.paperTop >= other.lowest && s.arrowTop >= other.lowest) continue;
      var on = 0;
      for (var j = 0; j < other.stands.length; j++) {
        on |= s.boxesOn(other.stands[j]);
      }
      met += (on & 1) + (on >> 1);
    }
    return met;
  }

  bool sameAs(_Way other) {
    for (var i = 0; i < stands.length; i++) {
      if (!stands[i].sameBoxes(other.stands[i])) return false;
    }
    return true;
  }
}
