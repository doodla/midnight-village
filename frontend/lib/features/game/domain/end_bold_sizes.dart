part of 'end_bold_votes.dart';

/// Which names may be broken inside a word.
enum _Breaks { none, names, arrows, both }

/// The table laid at one size of its names.
class _Laid {
  _Laid(
    BoldBoard board,
    List<BoldSeat> seats,
    MeasureText measure, {
    required double arrowText,
    required _Breaks breaks,
    bool harmless = false,
  }) : pieces = [
         for (var i = 0; i < seats.length; i++)
           _Piece(
             board,
             seats,
             i,
             measure: measure,
             arrowText: arrowText,
             breaks: breaks,
           ),
       ] {
    fits = _layAll(board, pieces, harmless: harmless);
    harm = _harmOf(board, pieces);
    final boxes = [for (final p in pieces) ...p.boxes];
    farthest = pieces.map((p) => _wordsOff([p], boxes)).reduce(math.max);
    gaveUp = pieces.where((p) => p.bare || p.stacked).length;
    broken = pieces.fold(0, (sum, p) => sum + p.brokenWords);
  }

  final List<_Piece> pieces;

  /// Whether every row has room.
  late final bool fits;
  late final (int, double) harm;
  late final int broken;

  /// How many friends have their bows left out or their arrow under the name.
  late final int gaveUp;

  /// How far the worst role word is pushed off its card.
  late final double farthest;

  bool asGoodAs(_Laid other) {
    final (on, off) = harm;
    final (otherOn, otherOff) = other.harm;
    return (fits || !other.fits) &&
        on <= otherOn &&
        off <= otherOff &&
        farthest <= other.farthest;
  }
}

/// [seats] laid at the board's size; where that breaks a name inside a word, at
/// the largest size that keeps every word whole, covers no more, and gives up
/// no more bows or places. The arrows' names go on to [BoldMetrics.smallest]
/// when the names can get no smaller. Where even that has no room, as few words
/// as can are broken.
List<_Piece> _keepWordsWhole(
  BoldBoard board,
  List<BoldSeat> seats,
  MeasureText measure,
) {
  final size = board.nameSize;
  _Laid lay(
    double name,
    double arrow, {
    required _Breaks breaks,
    bool harmless = false,
  }) => _Laid(
    name == size ? board : board._withNames(name),
    seats,
    measure,
    arrowText: arrow,
    breaks: breaks,
    harmless: harmless,
  );
  final asked = lay(size, BoldMetrics.arrowText(size), breaks: _Breaks.both);
  if (asked.broken == 0) return asked.pieces;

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
  _Laid layWhole(int at) => lay(
    sizes[at].$1,
    sizes[at].$2,
    breaks: _Breaks.none,
    harmless: asked.fits && asked.harm == (0, 0.0),
  );
  var whole = layWhole(sizes.length - 1);
  if (whole.asGoodAs(asked)) {
    final most = math.max(whole.gaveUp, asked.gaveUp);
    // The search halves the sizes: each one tried lays the whole table.
    var low = 0, high = sizes.length - 2;
    while (low <= high) {
      final at = (low + high) ~/ 2;
      final laid = layWhole(at);
      if (laid.asGoodAs(asked) && laid.gaveUp <= most) {
        whole = laid;
        high = at - 1;
      } else {
        low = at + 1;
      }
    }
    return whole.pieces;
  }

  var best = asked;
  final (name, arrow) = sizes.last;
  for (final breaks in [_Breaks.names, _Breaks.arrows, _Breaks.both]) {
    final laid = lay(name, arrow, breaks: breaks);
    if (laid.asGoodAs(asked) && laid.broken < best.broken) best = laid;
  }
  return best.pieces;
}
