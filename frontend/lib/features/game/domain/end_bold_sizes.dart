part of 'end_bold_votes.dart';

/// Which names may be broken inside a word.
enum _Breaks { none, names, arrows, both }

/// The table laid at one size of its names.
class _Laid {
  _Laid(BoldBoard board, this.stands, {required this.fits})
    : on = _onEachOther(board, stands),
      words = _wordsOff(stands),
      gaveUp = stands.where((s) => s.bare || s.stacked).length,
      broken = stands.fold(0, (sum, s) => sum + s.brokenWords);

  /// In seat order.
  final List<_Stand> stands;

  /// Whether every row has room.
  final bool fits;

  /// How often names and arrows lie on each other or on a middle card's word.
  final int on;

  /// How far the role words are pushed off their cards: together, and the
  /// worst.
  final (double, double) words;
  final int broken;

  /// How many friends have their bows left out or their arrow under the name.
  final int gaveUp;

  bool asGoodAs(_Laid other) {
    final (off, farthest) = words;
    final (otherOff, otherFarthest) = other.words;
    return (fits || !other.fits) &&
        on <= other.on &&
        off <= otherOff &&
        farthest <= otherFarthest;
  }
}

/// [seats] laid at the board's size; where that breaks a name inside a word, at
/// the largest size that keeps every word whole, covers no more, and gives up
/// no more bows or places. The arrows' names go on to [BoldMetrics.smallest]
/// when the names can get no smaller. Where even that has no room, as few words
/// as can are broken.
List<_Stand> _keepWordsWhole(
  BoldBoard board,
  List<BoldSeat> seats,
  BoldNames names,
) {
  final size = board.nameSize;
  _Laid? lay(
    double name,
    double arrow, {
    required _Breaks breaks,
    bool harmless = false,
  }) {
    final at = name == size ? board : board._withNames(name);
    final laid = _layAll(
      at,
      [
        for (var i = 0; i < seats.length; i++)
          _Piece(at, seats, i, names: names, arrowText: arrow, breaks: breaks),
      ],
      names,
      harmless: harmless,
    );
    if (laid == null) return null;
    return _Laid(at, laid.stands, fits: laid.fits);
  }

  final asked = lay(size, BoldMetrics.arrowText(size), breaks: _Breaks.both)!;
  if (asked.broken == 0) return asked.stands;

  final least = math.min(size, BoldMetrics.smallestName);
  final sizes = [
    for (var s = size; s > least; s -= BoldMetrics.smaller)
      (s, BoldMetrics.arrowText(s)),
    for (
      var a = BoldMetrics.arrowText(least);
      a >= BoldMetrics.smallest;
      a -= BoldMetrics.smaller
    )
      (least, a),
  ];
  _Laid? layWhole(int at) => lay(
    sizes[at].$1,
    sizes[at].$2,
    breaks: _Breaks.none,
    harmless: asked.fits && asked.on == 0 && asked.words.$1 == 0,
  );
  var whole = layWhole(sizes.length - 1);
  if (whole != null && whole.asGoodAs(asked)) {
    final most = math.max(whole.gaveUp, asked.gaveUp);
    // The search halves the sizes: each one tried lays the whole table.
    var low = 0, high = sizes.length - 2;
    while (low <= high) {
      final at = (low + high) ~/ 2;
      final laid = layWhole(at);
      if (laid != null && laid.asGoodAs(asked) && laid.gaveUp <= most) {
        whole = laid;
        high = at - 1;
      } else {
        low = at + 1;
      }
    }
    return whole!.stands;
  }

  var best = asked;
  final (name, arrow) = sizes.last;
  for (final breaks in [_Breaks.names, _Breaks.arrows, _Breaks.both]) {
    final laid = lay(name, arrow, breaks: breaks);
    if (laid != null && laid.asGoodAs(asked) && laid.broken < best.broken) {
      best = laid;
    }
  }
  return best.stands;
}
