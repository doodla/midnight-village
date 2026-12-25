part of 'end_bold_votes.dart';

typedef _ArrowForm = ({
  BoldSays says,
  List<String> lines,
  double textSize,
  double width,
  double height,

  /// Broken inside a word.
  bool broken,
});

/// One seat's name and arrow while a row is packed, and all they can be.
class _Piece {
  _Piece(
    this.board,
    List<BoldSeat> seats,
    this.index, {
    required BoldNames names,
    required double arrowText,
    required _Breaks breaks,
  }) : seat = seats[index] {
    final size = board.nameSize;
    oneLine = BoldMetrics.nameHeight(size, 1);
    twoLines = BoldMetrics.nameHeight(size, 2);
    final centre = board.seats[index];
    centreX = centre.dx;
    centreY = centre.dy;
    final half = board.card.width / 2, tall = board.card.height / 2;
    cardLeft = centreX - half;
    cardRight = centreX + half;
    cardTop = centreY - tall;
    cardBottom = centreY + tall;
    final word = seat.roleWord, halfWord = word.width / 2 + 3;
    wordHeight = word.height;
    wordLeft =
        centreX.clamp(halfWord, math.max(halfWord, board.width - halfWord)) -
        word.width / 2;
    wordRight = wordLeft + word.width;

    said = names._of(seat.name);
    final beside =
        BoldMetrics.nameLeft +
        BoldMetrics.nameSign(size) +
        BoldMetrics.between +
        BoldMetrics.nameRight;
    nameWidths = [
      beside + said.wide(size),
      if (_canBreak(said, breaks, _Breaks.names)) beside + said.wideTwo(size),
    ];

    final hung = seat.hangings, bow = BoldMetrics.bow(size);
    const gap = BoldMetrics.between - 1;
    bows = [
      if (hung == 0) (shown: BoldBows.none, width: 0),
      if (hung == 1) (shown: BoldBows.each, width: gap + bow),
      if (hung == 2) (shown: BoldBows.each, width: gap + bow * 1.8),
      if (hung >= 2)
        (
          shown: BoldBows.counted,
          width: gap + bow + 1 + names._of('$hung').wide(size),
        ),
    ];

    final vote = seat.vote;
    if (vote == null) return;
    final target = vote.seat;
    final name = names._of(target == null ? board.noOne : seats[target].name);
    const ends = BoldMetrics.arrowLeft + BoldMetrics.arrowRight;
    final low = BoldMetrics.arrowHeight(size, 1);
    if (target != null) {
      const between = BoldMetrics.between;
      arrows.add((
        says: BoldSays.signAndName,
        lines: name.whole,
        textSize: arrowText,
        width:
            ends +
            (BoldMetrics.arrowSign(size) + between) +
            name.wide(arrowText),
        height: low,
        broken: false,
      ));
    }
    arrows.add((
      says: BoldSays.nameAlone,
      lines: name.whole,
      textSize: arrowText,
      width: ends + name.wide(arrowText),
      height: low,
      broken: false,
    ));
    if (_canBreak(name, breaks, _Breaks.arrows)) {
      final small = BoldMetrics.arrowTwoLines(size);
      arrows.add((
        says: BoldSays.nameOnTwoLines,
        lines: name.two!,
        textSize: small,
        width: ends + name.wideTwo(small),
        height: BoldMetrics.arrowHeight(size, 2),
        broken: !name.hasGap,
      ));
    }
  }

  static bool _canBreak(_Said said, _Breaks breaks, _Breaks where) =>
      said.two != null &&
      (said.hasGap || breaks == where || breaks == _Breaks.both);

  final BoldBoard board;
  final BoldSeat seat;
  final int index;
  late final _Said said;
  late final double oneLine, twoLines;
  late final double centreX, centreY;
  late final double cardLeft, cardTop, cardRight, cardBottom;
  late final double wordLeft, wordRight, wordHeight;

  /// The paper's width with the name whole, then on two lines; without bows.
  late final List<double> nameWidths;
  late final List<({BoldBows shown, double width})> bows;
  final arrows = <_ArrowForm>[];

  int name = 0, arrow = 0, bow = 0;
  double left = 0;

  /// Its bows are left out, so that a word has room.
  bool bare = false;

  /// Its arrow stands under its paper, not at the paper's right end.
  bool stacked = false;

  bool get canBreak => nameWidths.length > 1;
  double get nameWidth => nameWidths[name] + (bare ? 0 : bows[bow].width);
  double get arrowWidth => arrows.isEmpty ? 0 : arrows[arrow].width;
  double get width => arrows.isEmpty
      ? nameWidth
      : stacked
      ? math.max(nameWidth, arrowWidth)
      : nameWidth + arrowWidth - BoldMetrics.tuck;

  double get home => centreX - nameWidth / 2;
  double wordTop(double up) => cardBottom - up - wordHeight;

  void reset() {
    name = arrow = bow = 0;
    stacked = false;
  }
}

/// One seat's name and arrow in one place on the board.
class _Stand {
  _Stand(_Piece p)
    : this._(p, p.name, p.arrow, p.bow, p.left, p.nameWidth, p.bare, p.stacked);

  _Stand._(
    this.piece,
    this.name,
    this.arrow,
    this.bow,
    this.left,
    this.width,
    this.bare,
    this.stacked,
  ) {
    moveTo(0);
  }

  final _Piece piece;

  /// Its place in [_Row.boxes].
  int id = -1;
  final int name, arrow, bow;
  final double left, width;
  final bool bare, stacked;

  /// How far it is moved down from its row's height.
  double down = 0;

  double bottom = 0;
  double paperTop = 0, paperRight = 0, paperBottom = 0;

  /// With no arrow, a box that nothing lies on.
  double arrowLeft = 0, arrowRight = 0;
  double arrowTop = double.infinity, arrowBottom = double.negativeInfinity;

  _Stand._same(_Stand s)
    : piece = s.piece,
      name = s.name,
      arrow = s.arrow,
      bow = s.bow,
      left = s.left,
      width = s.width,
      bare = s.bare,
      stacked = s.stacked,
      down = s.down,
      bottom = s.bottom,
      paperTop = s.paperTop,
      paperRight = s.paperRight,
      paperBottom = s.paperBottom,
      arrowLeft = s.arrowLeft,
      arrowRight = s.arrowRight,
      arrowTop = s.arrowTop,
      arrowBottom = s.arrowBottom;

  _Stand copy() => _Stand._same(this);

  bool sameBoxes(_Stand o) =>
      left == o.left &&
      paperTop == o.paperTop &&
      paperRight == o.paperRight &&
      paperBottom == o.paperBottom &&
      arrowLeft == o.arrowLeft &&
      arrowTop == o.arrowTop &&
      arrowRight == o.arrowRight &&
      arrowBottom == o.arrowBottom;

  void moveTo(double to) {
    down = to;
    bottom = piece.cardBottom - BoldMetrics.overCard + piece.oneLine + down;
    final height = name == 0 ? piece.oneLine : piece.twoLines;
    paperTop = bottom - height;
    paperRight = left + width;
    paperBottom = paperTop + height;
    if (piece.arrows.isEmpty) return;
    final form = piece.arrows[arrow];
    final tall = form.height;
    if (stacked) {
      arrowLeft = left;
      arrowTop = bottom - BoldMetrics.arrowRest;
    } else {
      final middle = paperTop + (paperBottom - paperTop) / 2;
      final low = math.max(bottom - BoldMetrics.arrowRest, middle + tall / 2);
      arrowLeft = paperRight - BoldMetrics.tuck;
      arrowTop = low - tall;
    }
    arrowRight = arrowLeft + form.width;
    arrowBottom = arrowTop + tall;
  }

  /// The lower edge of the paper, or of the arrow under it.
  double get lowest => stacked ? arrowBottom : bottom;

  bool paperOn(double left, double top, double right, double bottom) =>
      this.left < right &&
      left < paperRight &&
      paperTop < bottom &&
      top < paperBottom;

  bool arrowOn(double left, double top, double right, double bottom) =>
      arrowLeft < right &&
      left < arrowRight &&
      arrowTop < bottom &&
      top < arrowBottom;

  bool paperOnBox(Rect box) =>
      paperOn(box.left, box.top, box.right, box.bottom);
  bool arrowOnBox(Rect box) =>
      arrowOn(box.left, box.top, box.right, box.bottom);
  bool on(Rect box) => paperOnBox(box) || arrowOnBox(box);

  /// A bit each for its paper and its arrow, where they lie on a box of [o].
  int boxesOn(_Stand o) =>
      (paperOn(o.left, o.paperTop, o.paperRight, o.paperBottom) ||
              paperOn(o.arrowLeft, o.arrowTop, o.arrowRight, o.arrowBottom)
          ? 1
          : 0) |
      (arrowOn(o.left, o.paperTop, o.paperRight, o.paperBottom) ||
              arrowOn(o.arrowLeft, o.arrowTop, o.arrowRight, o.arrowBottom)
          ? 2
          : 0);

  /// How many of its two names are broken inside a word.
  int get brokenWords =>
      (name == 1 && !piece.said.hasGap ? 1 : 0) +
      (piece.arrows.isNotEmpty && piece.arrows[arrow].broken ? 1 : 0);

  BoldPlace place({
    required bool dead,
    required bool red,
    required double roleUp,
  }) {
    final form = piece.arrows.isEmpty ? null : piece.arrows[arrow];
    return BoldPlace(
      paper: Rect.fromLTRB(left, paperTop, paperRight, paperBottom),
      lines: name == 0 ? piece.said.whole : piece.said.two!,
      textSize: piece.board.nameSize,
      dead: dead,
      bows: bare && piece.seat.hangings > 0
          ? BoldBows.leftOut
          : piece.bows[bow].shown,
      roleUp: roleUp,
      arrow: form == null
          ? null
          : BoldArrow(
              box: Rect.fromLTRB(arrowLeft, arrowTop, arrowRight, arrowBottom),
              red: red,
              says: form.says,
              lines: form.lines,
              textSize: form.textSize,
            ),
    );
  }
}

/// The names that lie side by side, left to right.
List<List<_Piece>> _rowsOf(List<_Piece> pieces) {
  final byHeight = [...pieces]
    ..sort((a, b) {
      final y = a.centreY.compareTo(b.centreY);
      return y != 0 ? y : a.centreX.compareTo(b.centreX);
    });
  final rows = <List<_Piece>>[];
  for (final p in byHeight) {
    if (rows.isEmpty || p.centreY - rows.last.first.centreY >= p.twoLines) {
      rows.add([]);
    }
    rows.last.add(p);
  }
  for (final row in rows) {
    row.sort((a, b) => a.centreX.compareTo(b.centreX));
  }
  return rows;
}

/// Lays [row] on one height, clear of the cards of [all] that stand up into it;
/// the second is false when it does not fit.
(List<_Stand>, bool) _layRow(
  BoldBoard board,
  List<_Piece> row,
  List<_Piece> all,
) {
  const lo = BoldMetrics.edge;
  final hi = board.width - BoldMetrics.edge;
  var top = double.infinity, bottom = double.negativeInfinity;
  for (final p in row) {
    p.reset();
    final low = p.cardBottom - BoldMetrics.overCard + p.oneLine;
    top = math.min(top, low - p.oneLine);
    bottom = math.max(bottom, low);
  }
  double? wallLeft, wallRight;
  for (final p in all) {
    if (p.cardTop < (top + bottom) / 2 &&
        p.cardBottom > bottom &&
        !row.contains(p)) {
      wallLeft = math.min(wallLeft ?? p.cardLeft, p.cardLeft);
      wallRight = math.max(wallRight ?? p.cardRight, p.cardRight);
    }
  }
  var fits = false;
  if (wallLeft != null && wallRight != null) {
    final middle = wallLeft + (wallRight - wallLeft) / 2;
    final left = [
      for (final p in row)
        if (p.centreX < middle) p,
    ];
    final right = [
      for (final p in row)
        if (!(p.centreX < middle)) p,
    ];
    final leftFits = _pack(left, lo, wallLeft - BoldMetrics.gap);
    fits = _pack(right, wallRight + BoldMetrics.gap, hi) && leftFits;
    if (!fits) {
      for (final p in row) {
        p.reset();
      }
    }
  }
  if (!fits) fits = _pack(row, lo, hi);
  final stands = [for (final p in row) _Stand(p)];
  for (final s in stands) {
    _clearMiddleWords(board, s);
  }
  return (stands, fits);
}

/// Gives way until [row] fits between [lo] and [hi], and places it.
bool _pack(List<_Piece> row, double lo, double hi, {bool breakLong = true}) {
  if (row.isEmpty) return true;
  var fits = _fits(row, lo, hi);
  if (breakLong && !fits) {
    for (final p in row) {
      if (p.said.letters <= BoldMetrics.longName) continue;
      p.name = p.nameWidths.length - 1;
    }
    fits = _fits(row, lo, hi);
  }
  while (!fits) {
    _Piece? widest;
    for (final p in row) {
      if (p.arrow + 1 >= p.arrows.length) continue;
      if (p.stacked && p.arrowWidth <= p.nameWidth) continue;
      if (widest == null || p.arrowWidth > widest.arrowWidth) widest = p;
    }
    if (widest == null) break;
    widest.arrow++;
    fits = _fits(row, lo, hi);
  }
  for (final p in row) {
    if (fits) break;
    if (p.bare || p.bows.length == 1) continue;
    p.bow = p.bows.length - 1;
    fits = _fits(row, lo, hi);
  }
  var right = hi;
  for (var i = row.length - 1; i >= 0; i--) {
    final p = row[i];
    p.left = math.min(p.home, right - p.width);
    right = p.left - BoldMetrics.gap;
  }
  var left = lo;
  for (final p in row) {
    p.left = math.max(p.left, left);
    left = p.left + p.width + BoldMetrics.gap;
  }
  return fits;
}

/// Whether [row] has room between [lo] and [hi], each name and arrow still on
/// a quarter of its own card.
bool _fits(List<_Piece> row, double lo, double hi) {
  var left = lo;
  for (final p in row) {
    final quarter = (p.cardRight - p.cardLeft) / 4;
    final width = p.width;
    left = math.max(left, p.cardLeft + quarter - width);
    if (left > p.cardRight - quarter || left + width > hi) return false;
    left += width + BoldMetrics.gap;
  }
  return true;
}

/// A paper or an arrow on two lines grows up over the card; under a middle
/// card's role word it grows down, by as much as it must.
void _clearMiddleWords(BoldBoard board, _Stand s) {
  final one = s.piece.oneLine;
  for (final word in board.middleWords) {
    final paper = s.paperOnBox(word), arrow = s.arrowOnBox(word);
    if (!paper && !arrow) continue;
    final down = word.bottom + BoldMetrics.wordGap;
    final byPaper = down - s.paperTop, byArrow = down - s.arrowTop;
    var to = s.down;
    if (paper && byPaper <= s.paperBottom - s.paperTop - one) to += byPaper;
    if (arrow && byArrow <= s.arrowBottom - s.arrowTop - one) to += byArrow;
    if (to != s.down) s.moveTo(to);
  }
}
