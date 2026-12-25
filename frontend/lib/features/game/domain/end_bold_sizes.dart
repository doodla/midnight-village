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
  _Table at(
    (double, double) sizes,
    _Breaks breaks, [
    _Limit limit = _otherSizes,
  ]) {
    final (name, arrow) = sizes;
    final its = name == board.nameSize ? board : board._withNames(name);
    return _Table(
      its,
      [
        for (var i = 0; i < seats.length; i++)
          _Piece(its, seats, i, names: names, arrowText: arrow, breaks: breaks),
      ],
      names,
      limit,
    );
  }

  final size = board.nameSize;
  final table = at(
    (size, BoldMetrics.arrowText(size)),
    _Breaks.both,
    _askedSize,
  );
  final free = table.harmless();
  if (free != null && free.broken == 0) return free.stands;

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
  final asked = free ?? table.cheapest()!;
  if (asked.broken == 0) return asked.stands;
  // A table that costs more than this covers more than the one asked for.
  final below = free == null && asked.fits
      ? asked.words.$1 + (asked.on + .5) * _covered
      : double.infinity;
  _Laid? lay(
    (double, double) sizes,
    _Breaks breaks, [
    _Limit limit = _otherSizes,
  ]) {
    final table = at(sizes, breaks, limit);
    final laid = table.harmless();
    return laid != null || free != null ? laid : table.cheapest(below: below);
  }

  var whole = lay(sizes.last, _Breaks.none);
  if (whole != null && whole.asGoodAs(asked)) {
    final most = math.max(whole.gaveUp, asked.gaveUp);
    // The search halves the sizes: each one tried lays the whole table.
    var low = 0, high = sizes.length - 2;
    while (low <= high) {
      final middle = (low + high) ~/ 2;
      final laid = lay(sizes[middle], _Breaks.none);
      if (laid != null && laid.asGoodAs(asked) && laid.gaveUp <= most) {
        whole = laid;
        high = middle - 1;
      } else {
        low = middle + 1;
      }
    }
    return whole!.stands;
  }

  var best = asked;
  for (final breaks in [_Breaks.names, _Breaks.arrows, _Breaks.both]) {
    final laid = lay(sizes.last, breaks, _whereWordsBreak);
    if (laid != null && laid.asGoodAs(asked) && laid.broken < best.broken) {
      best = laid;
    }
  }
  return best.stands;
}
