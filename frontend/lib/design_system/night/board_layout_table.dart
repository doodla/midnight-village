part of 'board_layout.dart';

/// How wide a name is at the base size.
class _Need {
  const _Need(this.oneLine, this.narrowest);

  factory _Need.of(String name, TextStyle style, TextScaler scaler) {
    final oneLine = BoardLayout._widthOf(name, style, scaler);
    var narrowest = oneLine;
    final words = name.split(' ');
    for (var at = 1; at < words.length; at++) {
      final top = BoardLayout._widthOf(words.take(at).join(' '), style, scaler);
      final rest = BoardLayout._widthOf(
        words.skip(at).join(' '),
        style,
        scaler,
      );
      narrowest = math.min(narrowest, math.max(top, rest));
    }
    return _Need(oneLine, narrowest);
  }

  /// On one line.
  final double oneLine;

  /// On its narrowest one or two lines (broken between words).
  final double narrowest;
}

/// What a board gives up to keep its names readable, a step at a time.
enum _Give {
  /// Nothing: the board as designed.
  nothing,

  /// A row's columns are shared by what its names need, not alike.
  columns(share: true),

  /// And the board's words are no larger than at the phone's own text size:
  /// a larger one leaves no room for the names it was to make larger.
  largeWords(share: true, wordScale: 1),

  /// And the gaps close up to a picked card's lift, a tap reaching into
  /// them; a row has two lines for its names only where one of them wraps.
  gaps(share: true, wordScale: 1, tight: true),

  /// And, only for the names, a tap in the band is as low as its small cards
  /// and their words are.
  bandTaps(share: true, wordScale: 1, tight: true, thumbs: false);

  const _Give({
    this.share = false,
    this.wordScale,
    this.tight = false,
    this.thumbs = true,
  });

  final bool share;
  final double? wordScale;
  final bool tight;
  final bool thumbs;
}

/// A table's words, measured, and the room they and the cards share.
class _Table {
  _Table({
    required this.names,
    required this.you,
    required this.nameStyle,
    required this.captionHeight,
    required this.ruleRoom,
    required this.words,
    required this.room,
    required this.turn,
    required this.plate,
    required this.give,
  }) : closed = give.tight ? 1 : 0;

  /// [table] with its gaps [closed] as far as this.
  _Table._closing(_Table table, this.closed)
    : names = table.names,
      you = table.you,
      nameStyle = table.nameStyle,
      captionHeight = table.captionHeight,
      ruleRoom = table.ruleRoom,
      words = table.words,
      room = table.room,
      turn = table.turn,
      plate = table.plate,
      give = table.give;

  /// About a pixel of a row's gap at each step.
  static const _closings = 4;

  /// Every seat's name, in seat order.
  final List<_Need> names;
  final _Need you;
  final TextStyle nameStyle;
  final double captionHeight;

  /// The room the Seer's rule needs: its words and their paper.
  final double ruleRoom;
  final TextScaler words;
  final Size room;
  final double turn;
  final double plate;
  final _Give give;

  /// How far the gaps have closed up: 0 as designed, 1 all the way.
  final double closed;

  double _between(double open, double shut) => open + (shut - open) * closed;

  late final double _base = nameStyle.fontSize!;
  late final double _gap = _between(BoardLayout.rowGap, FaceDownCard.lift);
  late final double _inset = _between(BoardLayout.bandPadding, Space.xxs);

  // The strip's "Center" label is a caption line and its gap.
  // Clear of a picked card's lift (Space.sm) and the table's tilt.
  late final double _labelRoom =
      captionHeight + Space.sm + _between(Space.xxs, 0);

  // The Seer's "1 player" above the seats, and her rule between them and
  // the band, its paper both sides: room on every board, so none moves a
  // card.
  late final double _seatLabelRoom =
      captionHeight + _between(Space.md, Space.sm);
  // Closed up, the last row's own cells reach into the rule's room.
  late final double _ruleRoom = math.max(
    ruleRoom,
    captionHeight + 2 * _seatTap,
  );
  late final double _seatTap = _gap * closed;

  // The band's four cells share what its paddings leave of the width.
  late final double _bandMost = (room.width - BoardLayout.bandWidth(0)) / 4;

  double _fitIn(_Need n, double width) =>
      _base * width * BoardLayout._safety / n.narrowest;

  /// [board], its gaps closed up as far as its cards need to be
  /// [BoardLayout.smallest]; where they are still under [BoardLayout.sign],
  /// the friends' signs in their place, unless the room is so low that the
  /// band's cards would go under [BoardLayout.small] for it.
  /// The rows and the names stay as they are.
  BoardLayout closedUp(BoardLayout board) {
    var best = board;
    for (var step = 1; step <= _closings; step++) {
      if (closed == 1 || best.cardWidth >= BoardLayout.smallest) break;
      final next = _Table._closing(this, step / _closings).lay(board.rows);
      if (next.layout.cardWidth > best.cardWidth) best = next.layout;
    }
    if (best.cardWidth >= BoardLayout.sign) return best;
    final signs = _Table._closing(this, 1).lay(board.rows, signs: true).layout;
    final seen = math.min(BoardLayout.small, best.bandCard);
    return signs.bandCard >= seen ? signs : best;
  }

  /// The names a place in the rows may hold: every phone leaves its own seat
  /// out, so the seat in place [i] is the [i]th or the one after it. Asking
  /// for both keeps every phone's board the same.
  Iterable<_Need> _at(int i) => names.skip(i).take(2);

  /// The width the places [from] to [to] need for names at [size].
  List<double> _needed(int from, int to, double size) => [
    for (var i = from; i < to; i++)
      [
        BoardLayout.minTap,
        for (final n in _at(i))
          n.narrowest * size / _base / BoardLayout._safety,
      ].reduce(math.max),
  ];

  /// [needed] widths in [width], as alike as they go and none over [most]
  /// but where it needs more.
  static List<double> _shared(List<double> needed, double width, double most) {
    var low = 0.0;
    var high = most;
    double total(double level) =>
        needed.fold(0.0, (sum, n) => sum + math.max(n, level));
    if (total(high) <= width) low = high;
    for (var i = 0; i < 30 && low < high; i++) {
      final mid = (low + high) / 2;
      total(mid) <= width ? low = mid : high = mid;
    }
    return [for (final n in needed) math.max(n, low)];
  }

  /// The best board of these [rows]; with [signs], a seat is its sign and
  /// not a card, and the cards laid out are the band's.
  _Candidate lay(List<int> rows, {bool signs = false}) {
    double seat(double card) =>
        signs ? card.clamp(BoardLayout.sign, BoardLayout.signMost) : card;
    double seatHeight(double card) => signs
        ? seat(card)
        : BoardLayout.heightOf(card) + FaceDownCard.ownerTokenFor(card) / 2;
    double across(int count) =>
        room.width - (count - 1) * BoardLayout.columnGap;
    final column = across(rows.first) / rows.first;
    final starts = [
      for (var i = 0; i < rows.length; i++)
        rows.take(i).fold(0, (sum, n) => sum + n),
    ];

    // The one name size: the largest at which every name fits its column
    // (and "You" its card in the band).
    var size = [
      _base,
      for (final n in names) _fitIn(n, column),
      _fitIn(you, column),
    ].reduce(math.min);

    // Under the floor in columns alike: up to it in columns shared by need.
    final alike = size;
    final floor = math.min(
      _base,
      BoardLayout.nameFloor * _base / words.scale(_base),
    );
    bool fits(double size) => [
      for (final (r, count) in rows.indexed)
        _needed(starts[r], starts[r] + count, size).reduce((a, b) => a + b) <=
            across(count),
    ].every((fits) => fits);
    if ((give.share || words.scale(size) >= BoardLayout.near) && size < floor) {
      var high = floor;
      if (fits(high)) size = high;
      for (var i = 0; i < 30 && size < high; i++) {
        final mid = (size + high) / 2;
        fits(mid) ? size = mid : high = mid;
      }
    }
    final share = size > alike;

    final oneLine = BoardLayout._lineHeight(
      nameStyle.copyWith(fontSize: size),
      words,
    );
    final fullColumns = [
      for (final (r, count) in rows.indexed)
        share
            ? _shared(
                _needed(starts[r], starts[r] + count, size),
                across(count),
                across(count),
              )
            : List.filled(count, column),
    ];
    bool wraps(int row) => [
      for (final (i, width) in fullColumns[row].indexed)
        for (final n in _at(starts[row] + i)) n.oneLine * size / _base > width,
    ].any((wraps) => wraps);
    final wrapping = [for (var r = 0; r < rows.length; r++) wraps(r)];
    final anyWraps = share || closed > 0
        ? wrapping.contains(true)
        : names.any((n) => n.oneLine * size / _base > column);
    final twoLines = [
      for (final wraps in wrapping) closed > 0 ? wraps : anyWraps,
    ];
    final nameHeights = [
      for (final two in twoLines) two ? 2 * oneLine : oneLine,
    ];

    double band(double card) => math.min(card, _bandMost);
    ({double height, double tap}) bandFor(double card) {
      final b = band(card);
      final place =
          BoardLayout.heightOf(b) +
          FaceDownCard.ownerTokenFor(b) / 2 +
          FaceDownCard.nameGap +
          oneLine;
      final cell =
          BoardLayout.heightOf(b) + FaceDownCard.captionGap + captionHeight;
      final strip = cell + BoardLayout.heightOf(b) * (turn - 1);
      final tallest = math.max(place, strip);
      final tap = [
        _inset,
        // However far the gaps close, the paper ends below the plate of "You".
        BoardLayout.bandPadding - (tallest - place),
        if (give.thumbs) BoardLayout.thumb - math.min(place, cell),
      ].reduce(math.max);
      return (height: _inset + _labelRoom + tallest + tap, tap: tap);
    }

    double heightFor(double card) =>
        rows.length * (seatHeight(card) + FaceDownCard.nameGap) +
        nameHeights.reduce((a, b) => a + b) +
        (rows.length - 1) * _gap +
        _seatLabelRoom +
        _ruleRoom +
        bandFor(card).height;

    // The widest card that fits its column, [largest] and the height with
    // [extra] to spare.
    double cardFor(double extra) {
      var card = math.min(column, BoardLayout.largest);
      if (heightFor(card) + extra > room.height) {
        var low = 0.0;
        var high = card;
        for (var i = 0; i < 30; i++) {
          final mid = (low + high) / 2;
          (heightFor(mid) + extra <= room.height) ? low = mid : high = mid;
        }
        card = low;
      }
      return card;
    }

    // Up to the mocks' board card as tight as the room needs; beyond it
    // only where each gap keeps its breath.
    final card = math.max(
      cardFor(BoardLayout.breath * (rows.length + 1)),
      math.min(cardFor(0), FaceDownSize.board.mock.width),
    );
    // A column is no narrower than its names as they are laid out: on one
    // line in a row that has one, else on their narrowest two.
    double drawn(int row, int place) => _at(starts[row] + place)
        .map((n) => (twoLines[row] ? n.narrowest : n.oneLine) * size / _base)
        .fold(0.0, math.max);
    final widestName = [
      for (final (r, count) in rows.indexed)
        for (var i = 0; i < count; i++) drawn(r, i),
    ].reduce(math.max);
    final seatColumn = [
      seat(card) + BoardLayout.seatGap,
      widestName / BoardLayout._safety + plate,
      BoardLayout.minTap,
    ].reduce(math.max);
    final columns = [
      for (final (r, count) in rows.indexed)
        share
            ? _shared(
                [
                  for (final (i, need) in _needed(
                    starts[r],
                    starts[r] + count,
                    size,
                  ).indexed)
                    math.max(need, drawn(r, i)),
                ],
                across(count),
                seatColumn,
              )
            : List.filled(count, math.min(column, seatColumn)),
    ];
    final narrowest = columns.expand((row) => row).reduce(math.min);
    return _Candidate(
      BoardLayout._(
        rows: rows,
        columns: columns,
        cardWidth: seat(card),
        signs: signs,
        bandCard: band(card),
        bandCell: math.min(_bandMost, math.max(band(card), BoardLayout.minTap)),
        bandHeight: bandFor(card).height,
        labelRoom: _labelRoom,
        seatLabelRoom: _seatLabelRoom,
        ruleRoom: _ruleRoom - _seatTap,
        nameSize: size,
        nameHeights: nameHeights,
        youNameHeight: oneLine,
        betweenRows: _gap - _seatTap,
        seatTapExtra: _seatTap,
        bandInset: _inset,
        bandTapExtra: bandFor(card).tap,
        wordScale: give.wordScale ?? double.infinity,
        used: heightFor(card),
      ),
      name: math.min(words.scale(size), BoardLayout.nameFloor),
      short:
          math.min(1.0, card / BoardLayout.smallest) *
          math.min(
            1.0,
            math.min(narrowest, math.max(band(card), BoardLayout.minTap)) /
                BoardLayout.minTap,
          ) *
          (give.share
              ? 1
              : math.pow(
                  math.min(1.0, words.scale(alike) / BoardLayout.nameFloor),
                  2,
                )),
      spare: math.max(0.0, room.height - heightFor(card)),
      tapHeight:
          seatHeight(card) +
          FaceDownCard.nameGap +
          nameHeights.reduce(math.min) +
          _seatTap,
      thumbs: give.thumbs,
    );
  }
}

class _Candidate {
  const _Candidate(
    this.layout, {
    required this.name,
    required this.short,
    required this.spare,
    required this.tapHeight,
    required this.thumbs,
  });

  final BoardLayout layout;

  /// The names' size as drawn, counted up to [BoardLayout.nameFloor].
  final double name;

  /// How near the cards are to [BoardLayout.smallest] and a tap to
  /// [BoardLayout.minTap], multiplied: 1 when both are there. Less where the
  /// names only reach their floor by sharing the columns
  /// ([BoardLayout.near]), so a split that needs no sharing is not beaten.
  final double short;

  /// The height of the room this split leaves unused.
  final double spare;

  /// The height a tap on a seat reaches, in the lowest row.
  final double tapHeight;

  /// Whether a tap in the band is a [BoardLayout.thumb] high.
  final bool thumbs;

  bool get _drawn => layout.cardWidth >= BoardLayout.least;

  bool _roomy(double least) =>
      layout.cardWidth >= least && tapHeight >= BoardLayout.minTap;

  /// Nothing more to give for: the names at their floor over cards a finger
  /// finds.
  bool get whole =>
      _roomy(BoardLayout.small) &&
      name >= BoardLayout.nameFloor - BoardLayout.sameName;

  /// Whether giving more was worth it: names nearer the floor, or the same
  /// names over larger cards where [other]'s are [under] a width or too low
  /// to tap.
  bool gains(_Candidate other, {required double under}) {
    if (_drawn != other._drawn) return _drawn;
    if (!_drawn) return layout.cardWidth > other.layout.cardWidth;
    if ((name - other.name).abs() > BoardLayout.sameName) {
      return name > other.name;
    }
    return thumbs &&
        !other._roomy(under) &&
        layout.cardWidth > other.layout.cardWidth;
  }

  /// Whether this split is better than [other] (BoardLayout's rules).
  bool beats(_Candidate other) {
    final (mine, theirs) = (layout, other.layout);
    if (_drawn != other._drawn) return _drawn;
    if (!_drawn) return layout.cardWidth > other.layout.cardWidth;
    if ((name - other.name).abs() > BoardLayout.sameName) {
      return name > other.name;
    }
    final fewer = mine.rows.length < theirs.rows.length;
    if ((short - other.short).abs() > 0.01) return short > other.short;
    // A split that leaves the phone's height unused in every gap (a dead
    // band) is worse than one that does not, whatever its cards' size.
    final dead = spare / (mine.rows.length + 1) > BoardLayout.deadBand;
    final theirDead =
        other.spare / (theirs.rows.length + 1) > BoardLayout.deadBand;
    if (dead != theirDead) return !dead;
    final gain = mine.cardWidth / theirs.cardWidth - 1;
    return gain.abs() <= BoardLayout.sameSize ? fewer : gain > 0;
  }
}
