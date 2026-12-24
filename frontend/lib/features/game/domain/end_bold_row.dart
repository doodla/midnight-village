part of 'end_bold_votes.dart';

typedef _ArrowForm = ({
  BoldSays says,
  List<String> lines,
  double textSize,
  double width,
});

/// One seat's name and arrow while they are being placed.
class _Piece {
  _Piece(
    this.board,
    List<BoldSeat> seats,
    int index, {
    required MeasureText measure,
  }) : seat = seats[index],
       centre = board.seats[index] {
    final size = board.nameSize;
    final beside =
        BoldMetrics.nameLeft +
        BoldMetrics.nameSign(size) +
        BoldMetrics.between +
        _bows(measure) +
        BoldMetrics.nameRight;
    double wide(List<String> lines, double size) =>
        lines.map((l) => measure(l, size)).reduce(math.max);

    names.add((lines: [seat.name], width: beside + wide([seat.name], size)));
    if (seat.name.characters.length > BoldMetrics.shortName) {
      final two = breakName(seat.name);
      names.add((lines: two, width: beside + wide(two, size)));
    }

    final vote = seat.vote;
    if (vote == null) return;
    final target = vote.seat;
    final said = target == null ? board.noOne : seats[target].name;
    const ends = BoldMetrics.arrowLeft + BoldMetrics.arrowRight;
    final sign = BoldMetrics.arrowSign(size);
    final before = target == null ? 0.0 : sign + BoldMetrics.between;
    void form(BoldSays says, List<String> lines, double size, double width) {
      if (arrows.isNotEmpty && width >= arrows.last.width) return;
      arrows.add((says: says, lines: lines, textSize: size, width: width));
    }

    final full = BoldMetrics.arrowText(size);
    form(
      BoldSays.signAndName,
      [said],
      full,
      ends + before + wide([said], full),
    );
    final small = BoldMetrics.arrowTwoLines(size);
    if (small != null && said.characters.length > BoldMetrics.shortName) {
      final two = breakName(said);
      form(
        BoldSays.nameOnTwoLines,
        two,
        small,
        ends + before + wide(two, small),
      );
    }
    form(BoldSays.signAlone, const [], full, ends + sign);
  }

  final BoldBoard board;
  final BoldSeat seat;
  final Offset centre;
  final names = <({List<String> lines, double width})>[];
  final arrows = <_ArrowForm>[];

  int name = 0, arrow = 0;
  double left = 0, down = 0;

  double _bows(MeasureText measure) {
    if (seat.hangings == 0) return 0;
    final bow = BoldMetrics.bow(board.nameSize);
    const gap = BoldMetrics.between - 1;
    if (seat.hangings == 1) return gap + bow;
    if (seat.hangings == 2) return gap + bow * 1.8;
    return gap + bow + 1 + measure('${seat.hangings}', board.nameSize);
  }

  double get arrowWidth => arrows.isEmpty ? 0 : arrows[arrow].width;
  double get width =>
      names[name].width + (arrows.isEmpty ? 0 : arrowWidth - BoldMetrics.tuck);
  double get height =>
      BoldMetrics.nameHeight(board.nameSize, names[name].lines.length);

  Rect get card => Rect.fromCenter(
    center: centre,
    width: board.card.width,
    height: board.card.height,
  );

  double get home => centre.dx - names[name].width / 2;
  double get bottom =>
      card.bottom -
      BoldMetrics.overCard +
      BoldMetrics.nameHeight(board.nameSize, 1) +
      down;

  Rect get paper =>
      Rect.fromLTWH(left, bottom - height, names[name].width, height);
  Rect? get arrowBox => arrows.isEmpty
      ? null
      : Rect.fromLTWH(
          paper.right - BoldMetrics.tuck,
          bottom - BoldMetrics.arrowTop(board.nameSize),
          arrowWidth,
          BoldMetrics.arrowHeight(board.nameSize),
        );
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

  void reset() {
    name = arrow = 0;
    down = 0;
  }

  BoldPlace place(Set<int> hanged, double roleUp) {
    final box = arrowBox;
    return BoldPlace(
      paper: paper,
      lines: names[name].lines,
      roleUp: roleUp,
      arrow: box == null
          ? null
          : BoldArrow(
              box: box,
              red: hanged.contains(seat.vote!.seat),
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
  }
  final fits = _pack(row, lo, hi);
  _clearMiddleWords(board, row);
  return fits;
}

/// Gives way until [row] fits between [lo] and [hi], and places it.
bool _pack(List<_Piece> row, double lo, double hi, {bool breakAll = false}) {
  if (row.isEmpty) return true;
  bool fits() => _fits(row, lo, hi);
  if (!fits()) {
    for (final p in row) {
      if (p.seat.name.characters.length > BoldMetrics.longName || breakAll) {
        p.name = p.names.length - 1;
      }
    }
  }
  while (!fits()) {
    _Piece? widest;
    for (final p in row) {
      if (p.arrow + 1 >= p.arrows.length) continue;
      if (widest == null || p.arrowWidth > widest.arrowWidth) widest = p;
    }
    if (widest == null) break;
    widest.arrow++;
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

/// A paper on two lines grows up over its card; under a middle card's role
/// word it grows down, by as much as it must.
void _clearMiddleWords(BoldBoard board, List<_Piece> row) {
  final one = BoldMetrics.nameHeight(board.nameSize, 1);
  for (final p in row) {
    for (final word in board.middleWords) {
      if (!word.overlaps(p.paper)) continue;
      final by = word.bottom + BoldMetrics.wordGap - p.paper.top;
      if (by <= p.height - one) p.down += by;
    }
  }
}

/// A row that has no room on one height: as few names as can go up a paper's
/// height, and each height is packed as a row of its own. Never lower than the
/// board's lowest name. Where no way is free of every word, the one that covers
/// fewest middle words, then pushes role words least far off their cards.
/// Returns what the way it took costs.
double _layOnHeights(BoldBoard board, List<_Piece> row, List<_Piece> settled) {
  const lo = BoldMetrics.edge;
  final hi = board.width - BoldMetrics.edge;
  final others = [for (final p in settled) ...p.boxes];
  final both = [...settled, ...row];
  final lowest =
      board.seats.map((s) => s.dy).reduce(math.max) +
      board.card.height / 2 -
      BoldMetrics.overCard +
      BoldMetrics.nameHeight(board.nameSize, 1);

  double lay(List<int> heights, {required bool breakAll}) {
    List<_Piece> at(int height) => [
      for (final (i, p) in row.indexed)
        if (heights[i] == height) p,
    ];
    for (final p in row) {
      p.reset();
    }
    var cost = 0.0;
    var top = double.infinity;
    for (final height in [0, 1, 2, -1]) {
      final level = at(height);
      if (level.isEmpty) continue;
      if (!_pack(level, lo, hi, breakAll: breakAll)) cost += _never;
      if (height == 0) _clearMiddleWords(board, level);
      final under = at(0).map((p) => p.bottom).reduce(math.max);
      for (final p in level) {
        if (height > 0) p.down = top - p.bottom;
        if (height < 0) p.down = under - p.paper.top;
        if (height < 0 && p.bottom > lowest) cost += _never;
      }
      top = level.map((p) => p.paper.top).reduce(math.min);
    }
    for (final box in [for (final p in row) ...p.boxes]) {
      cost += _never * others.where(box.overlaps).length;
      cost += _covered * board.middleWords.where(box.overlaps).length;
    }
    return both.fold(cost, (sum, p) => sum + _wordOff(board, p, both));
  }

  var least = double.infinity;
  var best = (heights: <int>[], breakAll: false);
  for (final heights in _heights(row.length)) {
    for (final breakAll in [false, true]) {
      final cost = lay(heights, breakAll: breakAll);
      if (cost == 0) return 0;
      if (cost >= least) continue;
      least = cost;
      best = (heights: heights, breakAll: breakAll);
    }
  }
  return lay(best.heights, breakAll: best.breakAll);
}

/// What a way costs, where a role word one pixel off its card costs one.
const _covered = 1e3, _never = 1e6;

/// Every way to keep some of [count] names (0), move others up one paper's
/// height or two, or down one (-1): the least moved first, down after up.
List<List<int>> _heights(int count) {
  var ways = [<int>[]];
  for (var i = 0; i < count; i++) {
    ways = [
      for (final way in ways)
        for (final height in i.isOdd ? [1, 0, 2, -1] : [0, 1, 2, -1])
          [...way, height],
    ];
  }
  int cost(List<int> way) =>
      way.fold(0, (sum, h) => sum + (h < 0 ? count * 2 : h));
  return [
    for (var c = 0; c <= count * 2 + 2; c++)
      ...ways.where((way) => way.contains(0) && cost(way) == c),
  ];
}

double _roleUp(BoldBoard board, _Piece piece, List<_Piece> all) {
  final boxes = [for (final p in all) ...p.boxes];
  var up = BoldMetrics.wordRest;
  while (true) {
    final word = piece.word(up);
    final over = boxes.where(word.overlaps);
    if (over.isEmpty) return up;
    final top = over.map((b) => b.top).reduce(math.min);
    up = piece.card.bottom - top + BoldMetrics.wordGap;
  }
}

/// How far [piece]'s role word is pushed off its card.
double _wordOff(BoldBoard board, _Piece piece, List<_Piece> all) => math.max(
  0,
  _roleUp(board, piece, all) + piece.seat.roleWord.height - board.card.height,
);
