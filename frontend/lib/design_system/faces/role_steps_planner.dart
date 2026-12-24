part of 'role_steps_plan.dart';

/// Works a [RoleStepsPlan] out: the text size every role shares, then the
/// widest portrait it leaves this card.
class _Planner {
  _Planner(
    this.steps,
    this.room,
    this.skin,
    this.direction, {
    required this.artShape,
    required this.fills,
    required this.named,
  }) : height = room.height;

  final RoleSteps steps;
  final Size room;
  final SkinType skin;
  final TextDirection direction;

  /// A role's art, width over height.
  final double artShape;

  /// Whether it takes all of its room's height.
  final bool fills;

  /// The size the role's name is set at.
  final double named;

  /// Everything but the words and their size that a plan depends on.
  Object get _place => (room, skin, direction, artShape, fills, named);

  double get width => room.width;

  /// The most height it has: past it, it slides.
  double height;
  double scale = 1;
  StepType type = StepType.large;

  var _balanced = true;

  /// Over the heading beside the portrait, where a picture stands on it.
  double over = Space.xs;

  /// The portrait's width, as shares of the card's: at most; what it keeps
  /// while the type can still step down; less; the least beside words; the
  /// least of all; and the most where the card is as tall as it likes.
  static const _most = 0.6;
  static const _good = 0.42;
  static const _fair = 0.35;
  static const _least = 0.27;
  static const _smallest = 0.22;
  static const _free = 0.42;

  /// The least portrait on any phone, its art large enough to tell a face.
  static const _face = 56.0 + 2 * RoleStepsPlan.portraitRim;

  /// The least of the card's width the words beside the portrait keep.
  static const _column = 0.36;

  /// The least of its size a name is set at before its tag goes under it.
  static const _nameLeast = 0.6;

  /// How much larger than a sleeper's words its name is at least.
  static const _nameOver = 1.2;

  /// How much wider than a normal small card a name makes one before it
  /// stands beside its art.
  static const _wideCard = 1.25;

  /// The most a small card's art grows to fill it, and what the portrait and
  /// the text give up at a time.
  static const _artMost = 1.2;
  static const _step = 4.0;
  static const _scaleStep = 0.05;

  /// [over] where there is room for it.
  static const _overRoomy = Space.smPlus;

  /// The ways to set the fullest cards, the best first: the type, the least
  /// portrait, and whether the words go under it.
  static const _ways = [
    (StepType.large, _good, false),
    (StepType.regular, _good, false),
    (StepType.large, _fair, false),
    (StepType.compact, _good, false),
    (StepType.least, _good, false),
    (StepType.compact, _fair, false),
    (StepType.least, _fair, false),
    (StepType.compact, _least, false),
    (StepType.least, _least, false),
    (StepType.least, _smallest, false),
    (StepType.least, _least, true),
  ];

  /// The roles whose words can be the fullest on a phone: what these have
  /// room for, every role has.
  static const _fullest = [
    RoleId.minion,
    RoleId.hunter,
    RoleId.robber,
    RoleId.doppelganger,
    RoleId.drunk,
    RoleId.seer,
  ];

  /// The best plan at a text size of [asked] at most. The size and the type
  /// are the ones every role has here; partners with long names, which no
  /// other card has, may still step the type down.
  RoleStepsPlan best(double asked) {
    final shared = KeptMeasures.of((
      #roleType,
      _place,
      steps.over == null,
      asked,
    ), () => _shared(asked));
    scale = shared.scale;
    if (shared.slides) height = double.infinity;
    for (final kind in StepType.values.skip(shared.type.index)) {
      type = kind;
      if (_own() case final plan?) return plan;
    }
    // A name wider than any room beside the portrait is set smaller there.
    over = Space.xs;
    for (final under in [false, true]) {
      for (final kind in StepType.values.skip(shared.type.index)) {
        type = kind;
        final plan = _draw(_smallest * width, under: under, force: true);
        if (_fits(plan)) return plan!;
      }
    }
    height = double.infinity;
    return _own() ?? _draw(_smallest * width, under: true, force: true)!;
  }

  /// The one text size and type of every role's card in this room, by the
  /// fullest whole texts, never by the card at hand: a neighbour learns
  /// nothing from it. Text that slides is at the reading floor on a card that
  /// [fills], and as large as asked on a sheet.
  ({double scale, StepType type, bool slides}) _shared(double asked) {
    final cards = [
      for (final role in _fullest)
        _Planner(
          RoleSteps(
            RoleText.of(role),
            act: RoleSteps.actOf(role),
            over: steps.over == null ? null : NightCopy.youAreNow,
          ),
          room,
          skin,
          direction,
          artShape: artShape,
          fills: fills,
          named: named,
        ),
    ];
    StepType? typeAt(double scale, {int slide = 0}) => _ways
        .where(
          (way) =>
              cards.where((card) => !card._takes(way, scale)).length <= slide,
        )
        .firstOrNull
        ?.$1;
    final least = math.min(asked, 1.0);
    final sizes = [
      if (fills)
        for (var s = asked; s > least; s -= _scaleStep) s
      else if (asked > least)
        asked,
      if (fills || asked == least) least,
    ];
    // Less text never takes more height: found by halves, the size asked for
    // first (the one nearly every phone has).
    StepType? found;
    var low = 0, high = sizes.length;
    while (low < high) {
      final middle = high == sizes.length && low == 0 ? 0 : (low + high) ~/ 2;
      final kind = typeAt(sizes[middle]);
      if (kind == null) {
        low = middle + 1;
      } else {
        found = kind;
        high = middle;
      }
    }
    // One role alone does not take large text back from every other: at the
    // size the phone asks for, its card slides.
    if (fills && asked > least && low > 0) {
      if (typeAt(asked, slide: 1) case final kind?) {
        return (scale: asked, type: kind, slides: false);
      }
    }
    if (found != null) return (scale: sizes[low], type: found, slides: false);
    return fills || asked == least
        ? (scale: least, type: StepType.least, slides: false)
        : (scale: asked, type: StepType.large, slides: true);
  }

  bool _fits(RoleStepsPlan? plan) => plan != null && plan.size.height <= height;

  bool _takes((StepType, double, bool) way, double size) {
    final (kind, least, under) = way;
    type = kind;
    scale = size;
    return _fits(_draw(least * width, under: under, probe: true));
  }

  /// The card in this [type]: its words beside the portrait, or where they
  /// have no room there, under it. The heading stands well clear of the
  /// picture unless the portrait would pay for it.
  RoleStepsPlan? _own() {
    for (final (least, under) in [
      (_smallest, false),
      if (type == StepType.least) (_least, true),
      if (type == StepType.least && steps.act.any(_aside)) (_smallest, true),
    ]) {
      over = Space.xs;
      final tight = _widest(least, under: under);
      if (tight == null) continue;
      over = _overRoomy;
      final roomy = _widest(least, under: under);
      if (roomy == null) return tight;
      return roomy._portrait < math.min(tight._portrait, _fair * width)
          ? tight
          : roomy;
    }
    return null;
  }

  /// The widest portrait, [least] at least, with which the whole is in the
  /// room; where nothing bounds it, a fair one.
  RoleStepsPlan? _widest(double least, {required bool under}) {
    var best = _draw(least * width, under: under);
    if (!_fits(best)) return null;
    final widest = fills && height.isFinite ? _most : _free;
    var low = 0, high = ((widest - least) * width / _step).floor();
    while (low < high) {
      final middle = (low + high + 1) ~/ 2;
      final plan = _draw(least * width + middle * _step, under: under);
      if (_fits(plan)) {
        best = plan;
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return best;
  }

  SetWords _words(
    String words,
    StepWords how, {
    bool line = false,
    double size = 1,
  }) => SetWords(
    TextSpan(text: words, style: type.style(how, skin)),
    scaler: TextScaler.linear(scale * size),
    direction: direction,
    maxLines: line ? 1 : null,
  );

  double _wide(String words, StepWords how) =>
      _words(words, how, line: true).width.ceilToDouble();

  double _line(StepWords how, {double size = 1}) =>
      _words(NightCopy.you, how, size: size).lineHeight.ceilToDouble();

  double _stripOf(StepWords how) => _line(how) + Space.xxs;
  double get _portraitStrip => _line(StepWords.word) + Space.xs;

  double _portraitTall(double wide) =>
      _portraitStrip +
      (wide - 2 * RoleStepsPlan.portraitRim) / artShape +
      RoleStepsPlan.portraitRim;

  double _labelWide(String label, {bool dead = false}) {
    final how = RoleStepsPlan.labelHow(label);
    return _wide(label, how) +
        2 *
            (how == StepWords.mark
                ? RoleStepsPlan.markPad
                : RoleStepsPlan.stripPad) +
        (dead ? RoleStepsPlan.ribbonRoom : 0);
  }

  /// A small card. The art of "Player" and "You" fills a card as wide as
  /// "Player" asks for, or nearly, so the two are one size and neither has a
  /// wide frame.
  Size _cardSize(String label, {bool dead = false}) {
    final how = RoleStepsPlan.labelHow(label);
    final art = how == StepWords.mark
        ? (_labelWide(RoleCopy.player) - 2 * type.rim).clamp(
            type.art,
            type.art * _artMost,
          )
        : type.art;
    return Size(
      math.max(art + 2 * type.rim, _labelWide(label, dead: dead)),
      (_stripOf(how) + art / artShape + type.rim).ceilToDouble(),
    );
  }

  Size _sizeOf(StepPiece piece, double room, {required bool squeeze}) {
    switch (piece) {
      case LookPiece():
        return RoleStepsPlan.look;
      case SwapPiece():
        return RoleStepsPlan.swap;
      case MoonPiece():
        return Size.square(type.moon);
      case WordPiece(:final word):
        final size = _words(word, StepWords.word).sizeIn(room);
        return Size(size.width.ceilToDouble() + 1, size.height.ceilToDouble());
      case CardPiece(:final label, :final dead):
        return _aside(piece)
            ? _asideSize(label, squeeze ? room : double.infinity)
            : _cardSize(label, dead: dead);
      case CenterPiece():
        const rims = 2 * RoleStepsPlan.centerRim;
        return Size(
          (type.center + rims) * 3 + RoleStepsPlan.centerGap * 2,
          type.center / artShape + rims,
        );
    }
  }

  /// A name that makes its card clearly wider than a normal small one stands
  /// beside its art: a line of its own, never a wide frame round a small
  /// picture.
  bool _aside(StepPiece piece) =>
      piece is CardPiece &&
      RoleStepsPlan.labelHow(piece.label) == StepWords.card &&
      _labelWide(piece.label) > _wideCard * _cardSize(RoleCopy.player).width;

  /// A card with its name beside its art; in a [room] too narrow for that
  /// after the arrow before it, the name on two lines: a name is never set
  /// under the reading floor.
  Size _asideSize(String label, double room) {
    final beside = type.aside + 2 * type.rim + 2 * RoleStepsPlan.stripPad;
    final art = type.aside / artShape + 2 * type.rim;
    final one = beside + _wide(label, StepWords.card);
    final most = room - RoleStepsPlan.look.width - Space.xs + Space.sm;
    if (one <= most) return Size(one, art);
    final words = _words(label, StepWords.card).sizeIn(most - beside);
    return Size(
      math.min(most, beside + words.width.ceilToDouble() + 1),
      math.max(art, words.height.ceilToDouble() + 2 * type.rim),
    );
  }

  /// The picture in [room], and its height ([StepRows]).
  (List<PlacedPiece>, double)? _picture(double room, {required bool squeeze}) =>
      StepRows.place(
        [
          for (final piece in steps.act)
            (piece, _sizeOf(piece, room, squeeze: squeeze)),
        ],
        room: room,
        most: width - math.max(_smallest * width, _face) - Space.md,
        back: Space.sm,
        squeezed: squeeze,
        aside: _aside,
      );

  static StepWords _how(String line) =>
      line == RoleCopy.sleep ? StepWords.sleep : StepWords.line;

  /// A step's words into [placed] from [at], [room] wide; where they end.
  double _part(
    List<Placed> placed,
    String label,
    List<String> lines,
    Offset at,
    double room,
  ) {
    var top = at.dy;
    void set(String words, StepWords how) {
      final text = _words(words, how);
      final tall = text.sizeIn(room).height.ceilToDouble();
      // No paragraph ends on one word alone; a hair over the measured width,
      // so it is laid out as measured.
      final wide = _balanced
          ? text.ask((
              #balanced,
              room,
            ), (painter) => FitWords.widowFreeWidth(painter, room))
          : room;
      placed.add(
        PlacedWords(
          Rect.fromLTWH(at.dx, top, math.min(room, wide + 0.5), tall),
          words,
          how,
        ),
      );
      top += tall;
    }

    set(label, StepWords.label);
    for (final (i, line) in lines.indexed) {
      top += i == 0 ? Space.hairline : Space.xxs;
      set(line, _how(line));
    }
    return top;
  }

  /// The size the role's name is set at, of its style at [scale]: never so
  /// near a sleeper's words that they read as the name.
  double get _nameSize =>
      math.max(
        named,
        type.style(StepWords.sleep, skin).fontSize! * scale * _nameOver,
      ) /
      (skin.heroRole.fontSize! * scale);

  /// What stands over the name, the name and the tag; or the one line of a
  /// card taken unseen.
  (List<Placed>, double) _head() {
    final placed = <Placed>[];
    var top = 0.0;
    if (steps.unseen case final unseen?) {
      final tall = _words(
        unseen,
        StepWords.sleep,
      ).sizeIn(width).height.ceilToDouble();
      placed.add(
        PlacedWords(Rect.fromLTWH(0, 0, width, tall), unseen, StepWords.sleep),
      );
      return (placed, tall);
    }
    if (steps.over case final over?) {
      final tall = _words(
        over,
        StepWords.over,
      ).sizeIn(width).height.ceilToDouble();
      placed.add(
        PlacedWords(Rect.fromLTWH(0, 0, width, tall), over, StepWords.over),
      );
      top = tall + Space.hairline;
    }
    final tag = Size(
      _wide(steps.text.tag, StepWords.over) + 2 * Space.smPlus + 1,
      _line(StepWords.over) + 2 * Space.xs,
    );
    final words = steps.role.displayName;
    final size = _nameSize;
    final nameTall = _line(StepWords.name, size: size);
    final wide = _wide(words, StepWords.name) * size + 1;
    final beside = width - tag.width - Space.sm;
    final apart = beside < wide * _nameLeast;
    final row = apart ? nameTall : math.max(nameTall, tag.height);
    placed.add(
      PlacedWords(
        Rect.fromLTWH(
          0,
          top + (row - nameTall) / 2,
          apart ? width : beside,
          nameTall,
        ),
        words,
        StepWords.name,
        size: size * math.min(1, (apart ? width : beside) / wide),
      ),
    );
    final tagTop = apart ? top + row + Space.xxs : top + (row - tag.height) / 2;
    placed.add(PlacedTag(Offset(width - tag.width, tagTop) & tag));
    return (placed, apart ? tagTop + tag.height : top + row);
  }

  /// The portrait [p] wide, the picture beside it, and tonight's words beside
  /// or [under] them; null where they have no room.
  (List<Placed>, double)? _act(
    double p, {
    required bool under,
    required bool force,
  }) {
    final night = steps.text.night;
    final x = p + Space.md;
    final side = width - x;
    if (!under) {
      final widest = [
        if (night.lines.isNotEmpty) _wide(night.label, StepWords.label),
        for (final line in night.lines)
          _words(line, _how(line)).widestWord.ceilToDouble(),
      ].fold(0.0, math.max);
      if (side < math.max(widest, _column * width)) return null;
    }
    final picture = _picture(side, squeeze: force);
    if (picture == null) return null;
    final (pieces, tall) = picture;
    final portrait = _portraitTall(p);
    final placed = <Placed>[
      PlacedPortrait(Rect.fromLTWH(0, 0, p, portrait)),
      for (final piece in pieces) piece.moved(x, 0),
    ];
    if (night.lines.isEmpty) return (placed, math.max(portrait, tall));
    final end = _part(
      placed,
      night.label,
      night.lines,
      under
          ? Offset(0, math.max(portrait, tall) + Space.xs)
          : Offset(x, pieces.isEmpty ? 0 : tall + over),
      under ? width : side,
    );
    return (placed, math.max(portrait, end));
  }

  /// A small card at the left, level with the heading of the words beside it.
  /// The ribbon on a card that dies is clear of the row over it.
  (List<Placed>, double) _row(
    CardPiece card,
    String label,
    List<String> lines,
  ) {
    final size = _cardSize(card.label, dead: card.dead);
    final top = card.dead
        ? math.max(
            0.0,
            RoleStepsPlan.ribbonOver.dy + RoleStepsPlan.ribbonClear - type.gap,
          )
        : 0.0;
    final left =
        _cardSize(RoleCopy.player, dead: true).width +
        RoleStepsPlan.ribbonOver.dx +
        math.min(type.gap, Space.sm);
    final words = <Placed>[];
    final end = _part(words, label, lines, Offset(left, top), width - left);
    return (
      [PlacedPiece(Offset(0, top) & size, card), ...words],
      math.max(end, top + size.height),
    );
  }

  /// The whole with the portrait [p] wide. A [probe] is only asked how tall it
  /// is, so its lines are not balanced.
  RoleStepsPlan? _draw(
    double p, {
    required bool under,
    bool force = false,
    bool probe = false,
  }) {
    _balanced = !probe;
    final text = steps.text;
    final wide = math.max(p, _face).ceilToDouble();
    final act = _act(wide, under: under, force: force);
    if (act == null) return null;
    final morning = <Placed>[];
    final morningTall = _part(
      morning,
      text.morning.label,
      text.morning.lines,
      Offset.zero,
      width,
    );
    final parts = [
      _head(),
      act,
      if (text.vote case final vote?)
        _row(RoleSteps.voteCard, vote.label, vote.lines),
      _row(steps.winCard, text.wins.label, text.wins.lines),
      (morning, morningTall),
    ];
    final least =
        parts.fold(0.0, (sum, part) => sum + part.$2) +
        type.gap * (parts.length - 1);
    // What the portrait could not take goes between the parts.
    final spare = fills && height.isFinite
        ? math.max(0.0, height - least)
        : 0.0;
    final gap = type.gap + spare ~/ (parts.length - 1);
    final placed = <Placed>[];
    var top = 0.0;
    for (final (part, tall) in parts) {
      placed.addAll([for (final one in part) one.down(top)]);
      top += tall + gap;
    }
    if (text.vote != null && !under) {
      final from = placed.whereType<PlacedPortrait>().single.at;
      final to = placed
          .whereType<PlacedPiece>()
          .firstWhere((one) => one.piece == RoleSteps.voteCard)
          .at;
      placed.add(
        PlacedThread(Rect.fromLTRB(to.left, from.bottom, to.right, to.top)),
      );
    }
    return RoleStepsPlan._(
      size: Size(width, least + spare),
      placed: placed,
      scale: scale,
      type: type,
      nameStrip: _stripOf(StepWords.card),
      markStrip: _stripOf(StepWords.mark),
      portraitStrip: _portraitStrip,
    );
  }
}
