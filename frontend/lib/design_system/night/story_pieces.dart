part of 'story_plan.dart';

/// The cards set out from the top of their own box.
class _Picture {
  const _Picture({
    required this.cards,
    required this.height,
    this.headers = const {},
    this.window = 0,
    this.strip = 0,
    this.threads = const [],
    this.chips = false,
  });

  final List<(StoryRef, Rect)> cards;
  final double height;
  final Map<StoryRef, double> headers;
  final double window;
  final double strip;
  final List<(TwineRoute, TwineKind, bool)> threads;
  final bool chips;
}

/// One story's cards at one text size: measured, then set out.
class _Pieces {
  _Pieces(this.context, this.story, this.scaler)
    : shape = StoryCardFace.shapeOf(context);

  final BuildContext context;
  final NightStory story;
  final TextScaler scaler;
  final double shape;

  /// The picture's margin: the slip's words', so the two line up.
  static final double _margin = StorySlip.padding.left;

  SkinType get _type => context.skin.typography;

  Size _line(String words, TextStyle style) => SetWords.line(
    words,
    style,
    scaler: scaler,
    direction: TextDirection.ltr,
  ).size;

  Iterable<StoryRef> get _refs => [
    for (final (i, row) in story.rows.indexed)
      for (var j = 0; j < row.length; j++) (row: i, col: j),
  ];

  /// [style] at the least a player's words are drawn at.
  double _floored(double width, TextStyle style, double floor) =>
      width * math.min(1, floor / scaler.scale(style.fontSize!));

  /// The least width of a card's words, no word of them broken or under the
  /// reading floor: its name's longest word, its role.
  double _leastWords(StoryCard card) => math.max(
    _floored(
      SetWords.line(
        card.label,
        _type.name,
        scaler: scaler,
        direction: TextDirection.ltr,
      ).widestWord,
      _type.name,
      ReadingFloor.act,
    ),
    card.role == null
        ? 0
        : _floored(
            _line(card.role!.displayName, _type.tag).width,
            _type.tag,
            ReadingFloor.caption,
          ),
  );

  /// The rows the cards can stand in: all in one, where every other card
  /// hangs on your own; and the story's own.
  List<List<List<StoryRef>>> get _ways {
    final own = [
      for (final (i, row) in story.rows.indexed)
        [for (var j = 0; j < row.length; j++) (row: i, col: j)],
    ];
    final linked = {
      for (final link in story.links)
        if (link.from == NightStory.youRef && link.pair == null) link.to,
    };
    final others = _refs.skip(1);
    final copied = story.rows.first.length > 1;
    return [
      if (own.length > 1 && !copied && others.every(linked.contains))
        [_refs.toList()],
      own,
      // Your card on the other side of the copied one, over what it took.
      if (copied && _swapped != null)
        [own.first.reversed.toList(), ...own.skip(1)],
    ];
  }

  /// The card your own traded places with: the two stand in line.
  StoryRef? get _swapped {
    for (final link in story.links) {
      if (link.kind == StoryLinkKind.swap && link.from == NightStory.youRef) {
        return link.to;
      }
    }
    return null;
  }

  /// Where each of [rows] starts in a room [width] wide, for its cards'
  /// [widths] and [gaps]: in the middle, or as near to it as puts your card
  /// straight over the one it traded places with; null where they cannot.
  List<double>? _starts(
    List<List<StoryRef>> rows,
    List<List<double>> widths,
    List<List<double>> gaps,
    double width,
  ) {
    double upTo(int row, int col) => [
      ...widths[row].take(col),
      ...gaps[row].take(col),
    ].fold(0.0, (a, b) => a + b);
    final spare = [
      for (var i = 0; i < rows.length; i++)
        width - 2 * _margin - upTo(i, rows[i].length),
    ];
    final starts = [for (final s in spare) _margin + s / 2];
    final to = _swapped;
    final under = to == null ? 0 : rows.indexWhere((row) => row.contains(to));
    if (under == 0) return starts;
    double middle(int row, StoryRef ref) {
      final col = rows[row].indexOf(ref);
      return upTo(row, col) + widths[row][col] / 2;
    }

    final shift = middle(0, NightStory.youRef) - middle(under, to!);
    final least = math.max(_margin, _margin - shift);
    final most = math.min(_margin + spare[0], _margin + spare[under] - shift);
    if (least > most) return null;
    starts[0] = clampDouble(
      (starts[0] + starts[under] - shift) / 2,
      least,
      most,
    );
    starts[under] = starts[0] + shift;
    return starts;
  }

  /// The threads as they are drawn in [rows]: from your card to the first of
  /// a row beside it, once for them all.
  List<StoryLink> _linksIn(List<List<StoryRef>> rows) =>
      rows.length < story.rows.length ? [story.links.first] : story.links;

  double _gapAfter(List<StoryRef> row, int at, List<StoryLink> links) {
    for (final link in links) {
      if ({link.from, link.to}.containsAll([row[at], row[at + 1]])) {
        return link.kind == StoryLinkKind.swap
            ? StoryMetrics.swapGap
            : StoryMetrics.lookGap;
      }
    }
    return StoryMetrics.manyGap;
  }

  /// The cards as large as [room] lets them be; null where a portrait would
  /// be too small to read, or a name would not be whole.
  _Picture? largest(Size room) {
    _Picture? best;
    for (final rows in _ways) {
      for (
        var portrait = StoryMetrics.widest;
        portrait >= StoryMetrics.narrowest &&
            portrait * shape > (best?.window ?? 0);
        portrait -= StoryMetrics.step
      ) {
        final picture = _cards(rows, portrait, room);
        if (picture == null) continue;
        best = picture;
        break;
      }
    }
    return best;
  }

  _Picture? _cards(List<List<StoryRef>> rows, double portrait, Size room) {
    const inset = StoryCardFace.inset;
    const pad = StoryCardFace.tabPad;
    final links = _linksIn(rows);
    final inner = room.width - 2 * _margin;
    final window = portrait * shape;
    final strip = _line(NightCopy.left, _type.tag).height + Space.xs;
    final one = _line(NightCopy.you, _type.name).height;

    final widths = <List<double>>[];
    final tabs = <double>[];
    var heights = 0.0;
    for (final row in rows) {
      final gaps = [
        for (var i = 0; i < row.length - 1; i++) _gapAfter(row, i, links),
      ].fold(0.0, (a, b) => a + b);
      final cap = (inner - gaps) / row.length;
      if (portrait + 2 * inset > cap) return null;
      final of = <double>[];
      var tab = 0.0;
      for (final ref in row) {
        final card = story.cardAt(ref);
        if (_leastWords(card) + 2 * pad > cap) return null;
        final whole = _line(card.label, _type.name).width + 2 * pad;
        final role = card.role == null
            ? 0.0
            : _line(card.role!.displayName, _type.tag).width + 2 * inset + 2;
        final width = math.min(
          cap,
          [portrait + 2 * inset, whole, role].reduce(math.max),
        );
        of.add(width);
        tab = math.max(tab, whole > width ? 2 * one : one);
      }
      widths.add(of);
      tabs.add(tab + Space.xs);
      heights += StoryCardFace.heightOf(window, tab + Space.xs, strip);
    }
    final used = heights + (rows.length - 1) * StoryMetrics.rowGap;
    if (used > room.height) return null;
    final rowGap = rows.length == 1
        ? 0.0
        : StoryMetrics.rowGap +
              math.min(
                StoryMetrics.rowGapMore,
                (room.height - used) / rows.length,
              );
    final gaps = [
      for (final row in rows)
        [for (var j = 0; j < row.length - 1; j++) _gapAfter(row, j, links)],
    ];
    final starts = _starts(rows, widths, gaps, room.width);
    if (starts == null) return null;
    final rects = <StoryRef, Rect>{};
    final headers = <StoryRef, double>{};
    var y = 0.0;
    for (final (i, row) in rows.indexed) {
      var x = starts[i];
      final height = StoryCardFace.heightOf(window, tabs[i], strip);
      for (final (j, ref) in row.indexed) {
        rects[ref] = Rect.fromLTWH(x, y, widths[i][j], height);
        headers[ref] = tabs[i];
        x += widths[i][j] + (j < gaps[i].length ? gaps[i][j] : 0);
      }
      y += height + rowGap;
    }
    return _Picture(
      cards: [for (final MapEntry(:key, :value) in rects.entries) (key, value)],
      height: y - rowGap,
      headers: headers,
      window: window,
      strip: strip,
      threads: [
        for (final link in links)
          ..._threads(link, rects, context.skin.parts.storyLookSag),
      ],
    );
  }

  /// The cards the night was about, as chips: those your own is joined to,
  /// or your own where it is joined to none.
  List<StoryRef> get _about {
    final joined = {
      for (final link in story.links) ...[link.from, link.to, ?link.pair],
    }..remove(NightStory.youRef);
    return joined.isEmpty
        ? const [NightStory.youRef]
        : [
            for (final ref in _refs)
              if (joined.contains(ref)) ref,
          ];
  }

  /// The chips of one line each, as many to a row as have room; null where a
  /// name would not be whole, unless they must [fit].
  _Picture? lines(double width, {bool tight = false, bool fit = false}) {
    const face = StoryMetrics.lineFace;
    final inner = width - 2 * StoryMetrics.over;
    final beside = StoryChip.besideOf(context, face, line: true);
    final style = StoryChip.lineName(_type);
    final sizes = <(StoryRef, Size)>[];
    for (final ref in _about) {
      final name = _line(story.cardAt(ref).label, style);
      final whole = (name.width + beside + 1).ceilToDouble();
      if (whole > inner && !fit) return null;
      sizes.add((
        ref,
        Size(
          math.min(whole, inner),
          math.max(face, name.height).ceilToDouble() + 2 * StoryChip.lineInset,
        ),
      ));
    }
    return _inRows(
      sizes,
      width,
      inner,
      tight ? StoryMetrics.lineGapTight : StoryMetrics.lineGap,
      face,
    );
  }

  /// The chips in a room [width] wide, as many to a row as have room: each
  /// as wide as its words, or two to a row where that is lower.
  _Picture chips(double width, double face) {
    final inner = width - 2 * _margin;
    final beside = StoryChip.besideOf(context, face);
    final half = (inner - StoryMetrics.chipGap) / 2;
    final about = _about;
    final wide = _chipRows(width, inner, beside, face);
    if (!about.every((r) => _leastWords(story.cardAt(r)) + beside <= half)) {
      return wide;
    }
    final paired = _chipRows(width, half, beside, face);
    return paired.height < wide.height ? paired : wide;
  }

  _Picture _chipRows(double width, double most, double beside, double face) {
    return _inRows(
      [
        for (final ref in _about)
          (ref, _chip(story.cardAt(ref), most, beside, face)),
      ],
      width,
      width - 2 * _margin,
      StoryMetrics.chipGap,
      face,
    );
  }

  /// Chips of these [sizes], [gap] apart, in rows no wider than [inner].
  static _Picture _inRows(
    List<(StoryRef, Size)> sizes,
    double width,
    double inner,
    double gap,
    double face,
  ) {
    final rows = <List<(StoryRef, Size)>>[];
    var used = double.infinity;
    for (final (ref, box) in sizes) {
      if (used + gap + box.width > inner) {
        rows.add([]);
        used = -gap;
      }
      rows.last.add((ref, box));
      used += gap + box.width;
    }
    final rects = <(StoryRef, Rect)>[];
    var y = 0.0;
    for (final row in rows) {
      final height = row.map((one) => one.$2.height).reduce(math.max);
      final total =
          row.fold(0.0, (sum, one) => sum + one.$2.width) +
          (row.length - 1) * gap;
      var x = (width - total) / 2;
      for (final (ref, box) in row) {
        rects.add((ref, Rect.fromLTWH(x, y, box.width, height)));
        x += box.width + gap;
      }
      y += height + gap;
    }
    return _Picture(cards: rects, height: y - gap, window: face, chips: true);
  }

  Size _chip(StoryCard card, double most, double beside, double face) {
    final name = SetWords.line(
      card.label,
      _type.name,
      scaler: scaler,
      direction: TextDirection.ltr,
    );
    final role = card.role == null
        ? Size.zero
        : _line(card.role!.displayName, _type.tag);
    final width = math.min(
      most,
      (math.max(name.width, role.width) + beside + 1).ceilToDouble(),
    );
    final words = SetWords(
      TextSpan(text: card.label, style: _type.name),
      scaler: scaler,
      direction: TextDirection.ltr,
    ).sizeIn(math.max(1, width - beside));
    return Size(
      width,
      math.max(face, words.height + role.height).ceilToDouble() +
          2 * StoryChip.inset,
    );
  }

  /// The upper arc of a swap between two cards of a row (A to B, a head at
  /// B) and the lower one back.
  static (TwineRoute, TwineRoute) _arcs(Rect a, Rect b) {
    const off = StoryMetrics.off;
    final u1 = Offset(a.right + off, a.top + a.height * 0.36);
    final u2 = Offset(b.left - off, b.top + b.height * 0.36);
    final l1 = Offset(b.left - off, b.top + b.height * 0.68);
    final l2 = Offset(a.right + off, a.top + a.height * 0.68);
    return (
      TwineRoute(
        u1,
        Offset.lerp(u1, u2, 0.5)! - const Offset(0, StoryMetrics.bow),
        u2,
      ),
      TwineRoute(
        l1,
        Offset.lerp(l1, l2, 0.5)! + const Offset(0, StoryMetrics.bow),
        l2,
      ),
    );
  }

  static List<(TwineRoute, TwineKind, bool)> _threads(
    StoryLink link,
    Map<StoryRef, Rect> rects,
    double lookSag,
  ) {
    const off = StoryMetrics.off;
    final a = rects[link.from]!;
    final b = rects[link.to]!;
    final across = a.top == b.top;
    TwineRoute straight(Offset p, Offset q) =>
        TwineRoute(p, Offset.lerp(p, q, 0.5)!, q);
    switch (link.kind) {
      case StoryLinkKind.look || StoryLinkKind.see:
        final head = link.kind == StoryLinkKind.look;
        final kind = TwineKind.look;
        if (across) {
          final right = b.left > a.left;
          final p = Offset(right ? a.right + off : a.left - off, a.center.dy);
          final q = Offset(right ? b.left - off : b.right + off, b.center.dy);
          return [
            (
              TwineRoute(p, Offset.lerp(p, q, 0.5)! + Offset(0, lookSag), q),
              kind,
              head,
            ),
          ];
        }
        final p = Offset(
          a.center.dx + (b.center.dx - a.center.dx) * 0.18,
          a.bottom + off,
        );
        final q = Offset(b.center.dx, b.top - off);
        return [(straight(p, q), kind, head)];
      case StoryLinkKind.swap:
        if (across) {
          final (upper, lower) = _arcs(a, b);
          return [(upper, TwineKind.move, true), (lower, TwineKind.move, true)];
        }
        final dx = b.center.dx - a.center.dx;
        if (dx.abs() < 4) {
          const s = StoryMetrics.apart;
          return [
            (
              straight(
                Offset(a.center.dx - s, a.bottom + off),
                Offset(b.center.dx - s, b.top - off),
              ),
              TwineKind.move,
              true,
            ),
            (
              straight(
                Offset(b.center.dx + s, b.top - off),
                Offset(a.center.dx + s, a.bottom + off),
              ),
              TwineKind.move,
              true,
            ),
          ];
        }
        // To a card off to the side: two bows, one each way.
        final p = Offset(a.center.dx, a.bottom + off);
        final q = Offset(b.center.dx, b.top - off);
        final mid = Offset.lerp(p, q, 0.5)!;
        final line = q - p;
        final normal = Offset(-line.dy, line.dx) / line.distance;
        const bend = StoryMetrics.apart;
        return [
          (TwineRoute(p, mid + normal * bend, q), TwineKind.move, true),
          (TwineRoute(q, mid - normal * bend, p), TwineKind.move, true),
        ];
      case StoryLinkKind.act:
        final c = rects[link.pair]!;
        final (upper, _) = _arcs(b, c);
        final p = Offset(a.center.dx, a.bottom + off);
        return [(straight(p, upper.at(0.5)), TwineKind.move, false)];
    }
  }
}
