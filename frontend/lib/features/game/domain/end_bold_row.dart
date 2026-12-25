part of 'end_bold_votes.dart';

typedef _ArrowForm = ({
  BoldSays says,
  String said,
  List<String> lines,
  double textSize,
  double width,
  double height,
});

typedef _At = ({
  int name,
  int arrow,
  int bow,
  double left,
  double down,
  bool bare,
  bool stacked,
});

/// One seat's name and arrow while they are being placed.
class _Piece {
  _Piece(
    this.board,
    List<BoldSeat> seats,
    int index, {
    required MeasureText measure,
    required double arrowText,
    required _Breaks breaks,
  }) : seat = seats[index],
       centre = board.seats[index] {
    final size = board.nameSize;
    final beside =
        BoldMetrics.nameLeft +
        BoldMetrics.nameSign(size) +
        BoldMetrics.between +
        BoldMetrics.nameRight;
    double wide(List<String> lines, double size) =>
        lines.map((l) => measure(l, size)).reduce(math.max);

    names.add((lines: [seat.name], width: beside + wide([seat.name], size)));
    bool canBreak(String name, _Breaks where) {
      final letters = name.characters.toList();
      return letters.length > BoldMetrics.shortName &&
          (breaks == where ||
              breaks == _Breaks.both ||
              _gapIn(letters) != null);
    }

    if (canBreak(seat.name, _Breaks.names)) {
      final two = breakName(seat.name);
      names.add((lines: two, width: beside + wide(two, size)));
    }

    final hung = seat.hangings, bow = BoldMetrics.bow(size);
    const gap = BoldMetrics.between - 1;
    if (hung == 0) bows.add((shown: BoldBows.none, width: 0));
    if (hung == 1) bows.add((shown: BoldBows.each, width: gap + bow));
    if (hung == 2) bows.add((shown: BoldBows.each, width: gap + bow * 1.8));
    if (hung >= 2) {
      final counted = gap + bow + 1 + measure('$hung', size);
      bows.add((shown: BoldBows.counted, width: counted));
    }

    final vote = seat.vote;
    if (vote == null) return;
    final target = vote.seat;
    final said = target == null ? board.noOne : seats[target].name;
    const ends = BoldMetrics.arrowLeft + BoldMetrics.arrowRight;
    final sign = BoldMetrics.arrowSign(size);
    void form(BoldSays says, List<String> lines, double text, double before) {
      arrows.add((
        says: says,
        said: said,
        lines: lines,
        textSize: text,
        width: ends + before + wide(lines, text),
        height: BoldMetrics.arrowHeight(size, lines.length),
      ));
    }

    if (target != null) {
      form(BoldSays.signAndName, [said], arrowText, sign + BoldMetrics.between);
    }
    form(BoldSays.nameAlone, [said], arrowText, 0);
    if (canBreak(said, _Breaks.arrows)) {
      final small = BoldMetrics.arrowTwoLines(size);
      form(BoldSays.nameOnTwoLines, breakName(said), small, 0);
    }
  }

  final BoldBoard board;
  final BoldSeat seat;
  final Offset centre;
  final names = <({List<String> lines, double width})>[];
  final arrows = <_ArrowForm>[];

  final bows = <({BoldBows shown, double width})>[];

  int name = 0, arrow = 0, bow = 0;
  double left = 0, down = 0;

  /// Its bows are left out, so that a word has room.
  bool bare = false;

  /// Its arrow stands under its paper, not at the paper's right end.
  bool stacked = false;

  /// How many of its two names are broken inside a word.
  int get brokenWords => [
    if (name == 1) seat.name,
    if (arrows.isNotEmpty && arrows[arrow].says == BoldSays.nameOnTwoLines)
      arrows[arrow].said,
  ].where((name) => _gapIn(name.characters.toList()) == null).length;

  double get nameWidth => names[name].width + (bare ? 0 : bows[bow].width);
  double get arrowWidth => arrows.isEmpty ? 0 : arrows[arrow].width;
  double get width => arrows.isEmpty
      ? nameWidth
      : stacked
      ? math.max(nameWidth, arrowWidth)
      : nameWidth + arrowWidth - BoldMetrics.tuck;
  double get height => names[name].lines.length == 1
      ? _oneLine
      : BoldMetrics.nameHeight(board.nameSize, 2);
  late final _oneLine = BoldMetrics.nameHeight(board.nameSize, 1);

  late final card = Rect.fromCenter(
    center: centre,
    width: board.card.width,
    height: board.card.height,
  );

  double get home => centre.dx - nameWidth / 2;
  double get bottom => card.bottom - BoldMetrics.overCard + _oneLine + down;

  /// The lower edge of the paper, or of the arrow under it.
  double get lowest => stacked ? arrowBox!.bottom : bottom;

  Rect get paper => Rect.fromLTWH(left, bottom - height, nameWidth, height);
  Rect? get arrowBox {
    if (arrows.isEmpty) return null;
    final tall = arrows[arrow].height;
    if (stacked) {
      final top = bottom - BoldMetrics.arrowRest;
      return Rect.fromLTWH(left, top, arrowWidth, tall);
    }
    final low = math.max(
      bottom - BoldMetrics.arrowRest,
      paper.center.dy + tall / 2,
    );
    final at = paper.right - BoldMetrics.tuck;
    return Rect.fromLTWH(at, low - tall, arrowWidth, tall);
  }

  List<Rect> get boxes => [paper, ?arrowBox];

  /// The role word [up] from the card's lower edge; it never leaves the board.
  Rect word(double up) {
    final half = seat.roleWord.width / 2 + 3;
    final x = centre.dx.clamp(half, math.max(half, board.width - half));
    final size = seat.roleWord;
    return Rect.fromLTWH(
      x - size.width / 2,
      card.bottom - up - size.height,
      size.width,
      size.height,
    );
  }

  _At get at => (
    name: name,
    arrow: arrow,
    bow: bow,
    left: left,
    down: down,
    bare: bare,
    stacked: stacked,
  );
  set at(_At to) {
    name = to.name;
    arrow = to.arrow;
    bow = to.bow;
    left = to.left;
    down = to.down;
    bare = to.bare;
    stacked = to.stacked;
  }

  void reset() {
    name = arrow = bow = 0;
    down = 0;
    stacked = false;
  }

  BoldPlace place({
    required bool dead,
    required bool red,
    required double roleUp,
  }) {
    final box = arrowBox;
    return BoldPlace(
      paper: paper,
      lines: names[name].lines,
      textSize: board.nameSize,
      dead: dead,
      bows: bare && seat.hangings > 0 ? BoldBows.leftOut : bows[bow].shown,
      roleUp: roleUp,
      arrow: box == null
          ? null
          : BoldArrow(
              box: box,
              red: red,
              says: arrows[arrow].says,
              lines: arrows[arrow].lines,
              textSize: arrows[arrow].textSize,
            ),
    );
  }
}

/// The names that lie side by side, left to right.
List<List<_Piece>> _rowsOf(List<_Piece> pieces) {
  final byHeight = [...pieces]
    ..sort((a, b) {
      final y = a.centre.dy.compareTo(b.centre.dy);
      return y != 0 ? y : a.centre.dx.compareTo(b.centre.dx);
    });
  final rows = <List<_Piece>>[];
  for (final p in byHeight) {
    final apart = BoldMetrics.nameHeight(p.board.nameSize, 2);
    if (rows.isEmpty || p.centre.dy - rows.last.first.centre.dy >= apart) {
      rows.add([]);
    }
    rows.last.add(p);
  }
  for (final row in rows) {
    row.sort((a, b) => a.centre.dx.compareTo(b.centre.dx));
  }
  return rows;
}

/// Lays [row] on one height; false when it does not fit.
bool _layRow(BoldBoard board, List<_Piece> row, List<_Piece> all) {
  const lo = BoldMetrics.edge;
  final hi = board.width - BoldMetrics.edge;
  final top = row.map((p) => p.paper.top).reduce(math.min);
  final bottom = row.map((p) => p.bottom).reduce(math.max);
  final standing = [
    for (final p in all)
      if (!row.contains(p) &&
          p.card.top < (top + bottom) / 2 &&
          p.card.bottom > bottom)
        p.card,
  ];
  if (standing.isNotEmpty) {
    final wall = standing.reduce((a, b) => a.expandToInclude(b));
    bool left(_Piece p) => p.centre.dx < wall.center.dx;
    final fits = [
      _pack(row.where(left).toList(), lo, wall.left - BoldMetrics.gap),
      _pack(
        row.where((p) => !left(p)).toList(),
        wall.right + BoldMetrics.gap,
        hi,
      ),
    ];
    if (!fits.contains(false)) {
      _clearMiddleWords(board, row);
      return true;
    }
    for (final p in row) {
      p.reset();
    }
  }
  final fits = _pack(row, lo, hi);
  _clearMiddleWords(board, row);
  return fits;
}

/// Gives way until [row] fits between [lo] and [hi], and places it.
bool _pack(List<_Piece> row, double lo, double hi, {bool breakLong = true}) {
  if (row.isEmpty) return true;
  bool fits() => _fits(row, lo, hi);
  if (breakLong && !fits()) {
    for (final p in row) {
      if (p.seat.name.characters.length <= BoldMetrics.longName) continue;
      p.name = p.names.length - 1;
    }
  }
  while (!fits()) {
    _Piece? widest;
    for (final p in row) {
      if (p.arrow + 1 >= p.arrows.length) continue;
      if (p.stacked && p.arrowWidth <= p.nameWidth) continue;
      if (widest == null || p.arrowWidth > widest.arrowWidth) widest = p;
    }
    if (widest == null) break;
    widest.arrow++;
  }
  for (final p in row) {
    if (!fits() && !p.bare) p.bow = p.bows.length - 1;
  }
  var right = hi;
  for (final p in row.reversed) {
    p.left = math.min(p.home, right - p.width);
    right = p.left - BoldMetrics.gap;
  }
  var left = lo;
  for (final p in row) {
    p.left = math.max(p.left, left);
    left = p.left + p.width + BoldMetrics.gap;
  }
  return fits();
}

/// Whether [row] has room between [lo] and [hi], each name and arrow still on
/// a quarter of its own card.
bool _fits(List<_Piece> row, double lo, double hi) {
  var left = lo;
  for (final p in row) {
    final quarter = p.card.width / 4;
    left = math.max(left, p.card.left + quarter - p.width);
    if (left > p.card.right - quarter || left + p.width > hi) return false;
    left += p.width + BoldMetrics.gap;
  }
  return true;
}

/// A paper or an arrow on two lines grows up over the card; under a middle
/// card's role word it grows down, by as much as it must.
void _clearMiddleWords(BoldBoard board, List<_Piece> row) {
  final one = BoldMetrics.nameHeight(board.nameSize, 1);
  for (final p in row) {
    for (final word in board.middleWords) {
      for (final box in p.boxes) {
        if (!word.overlaps(box)) continue;
        final by = word.bottom + BoldMetrics.wordGap - box.top;
        if (by <= box.height - one) p.down += by;
      }
    }
  }
}
