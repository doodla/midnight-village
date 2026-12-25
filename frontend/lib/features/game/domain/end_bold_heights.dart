part of 'end_bold_votes.dart';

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
        final packs = _Packs(way.row, less);
        row = packs.lay(spots, packs.broken(spots, way.broken));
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
