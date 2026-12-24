part of 'held_face.dart';

/// A team in the portrait's place: the team's word over one end-board card
/// each ([BoardCard]: a name over the team's portrait, on the paper the end
/// board's night gives it), "You" first where the viewer is one of them, all
/// with one portrait as large as the room allows and never wider than two to
/// a row, each card as wide as its name needs and its picture as wide as the
/// card where the face stays whole. With no room for portraits the
/// cards are their names. Nobody else: "Only you" under the viewer's own
/// card; for a Minion one line, "No Werewolves".
class _TeamPicture extends StatelessWidget {
  const _TeamPicture(this.team);

  final FaceTeam team;

  /// Under the viewer's own card, when it is the only one.
  static String? _under(FaceTeam team) => team.withYou ? team.alone : null;

  /// Every height it can have, [width] wide: with the largest cards first,
  /// with the cards their names last. A Minion's own picture goes before her
  /// Werewolves' do: until hers is gone ([compact]) theirs are never names.
  static List<double> heights(
    BuildContext context,
    FaceTeam team,
    double width, {
    required bool compact,
  }) {
    final type = context.skin.typography;
    final around = [
      _measure(context, team.heading, type.headline).height,
      if (_under(team) case final under?)
        _measure(context, under, type.headline).height,
    ];
    final pictured = !compact && !team.withYou && team.names.isNotEmpty;
    return [
      for (final cards in _TeamLayout.all(context, team, width))
        if (cards.portrait > 0 || !pictured)
          [
            ...around,
            if (cards.rows.isNotEmpty) cards.height,
          ].reduce((sum, part) => sum + Space.sm + part),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final type = context.skin.typography;
    final ink = context.ground.text;
    return Column(
      spacing: Space.sm,
      children: [
        FitLine(team.heading, style: type.headline.copyWith(color: ink)),
        if (team.withYou || team.names.isNotEmpty)
          Flexible(
            child: LayoutBuilder(
              builder: (context, constraints) => _TeamCards(
                _TeamLayout.of(context, team, constraints.biggest),
              ),
            ),
          ),
        if (_under(team) case final word?)
          FitLine(word, style: type.headline.copyWith(color: ink)),
      ],
    );
  }
}

/// The viewer's own card on a page whose team she is not in (a Minion's):
/// small, "You" over it as on a team's own, her role on its strip. The strip
/// stands under the portrait, not over its foot: so small, it would hide her
/// face. [compact]: her words alone.
class _OwnCard extends StatelessWidget {
  const _OwnCard(this.page, {required this.compact});

  final FacePage page;
  final bool compact;

  /// Where the small portrait is cut: on her face, not on the hood.
  static const _focus = Alignment(0, 0.2);

  @override
  Widget build(BuildContext context) {
    final parts = context.skin.parts;
    final role = (page.portrait as RoleFacePortrait).role;
    return LayoutBuilder(
      builder: (context, constraints) => _TeamCards(
        _TeamLayout.own(
          context,
          role,
          page,
          constraints.maxWidth,
          compact ? 0 : parts.squarePortraitMany,
        ),
        picture: ArtPicture(
          context.roleArt(role),
          focus: _focus,
          decodeAt: HeldFace.portraitBox,
        ),
      ),
    );
  }
}

/// The others of her team under a role's text ([FacePage.mates]): the same
/// cards, small, in one row, their words alone where long names need more.
/// Nobody: the team's word and "Only you" or "No one".
class _TeamRow extends StatelessWidget {
  const _TeamRow(this.team);

  final FaceTeam team;

  @override
  Widget build(BuildContext context) {
    final type = context.skin.typography;
    final ink = context.ground.text;
    if (team.alone case final word?) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(team.label, style: type.tag.copyWith(color: ink)),
          FitWords(word, style: type.heading.copyWith(color: ink)),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: LayoutBuilder(
        builder: (context, constraints) => _TeamCards(
          _TeamLayout.row(context, team, constraints.maxWidth),
          start: true,
        ),
      ),
    );
  }
}

/// The cards in their rows, centred (or from the [start]), as tall as they
/// are.
class _TeamCards extends StatelessWidget {
  const _TeamCards(this.layout, {this.start = false, this.picture});

  final _TeamLayout layout;
  final bool start;

  /// In the portrait's window in place of the role's art.
  final Widget? picture;

  /// The role's art cut round its face for a [window] of any shape; null for
  /// no window: as the end board cuts it.
  Widget? _face(BuildContext context, Size? window) {
    if (window == null) return null;
    final art = context.roleArt(layout.role);
    final middle = layout.role == RoleId.werewolf
        ? WerewolfPortraitScope.of(context).face
        : _masonFace;
    final seen = art.pixels.aspectRatio / window.aspectRatio;
    final from = (middle - seen / 2).clamp(0.0, 1 - seen);
    return ArtPicture(
      art,
      focus: Alignment(0, 2 * from / (1 - seen) - 1),
      decodeAt: HeldFace.portraitBox,
    );
  }

  /// [WerewolfPortrait.face] of the Mason's picture.
  static const _masonFace = 0.35;

  @override
  Widget build(BuildContext context) {
    final tilt = context.skin.tilt;
    final paper = BoardPaper.atNight(layout.role);
    return Align(
      alignment: start ? AlignmentDirectional.centerStart : Alignment.center,
      heightFactor: 1,
      child: Column(
        crossAxisAlignment: start
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        spacing: _TeamLayout.gap,
        children: [
          for (final row in layout.rows)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: _TeamLayout.gap,
              children: [
                for (final (name, size) in row)
                  BoardCard(
                    name: name,
                    role: layout.role,
                    strip: layout.tab,
                    paper: paper,
                    size: size,
                    portraitWidth: layout.portrait,
                    rect: Offset.zero & size,
                    angle: tilt.angle(Tilt.seededCard(name)),
                    headerHeight: layout.header,
                    stripHeight: layout.strip,
                    decodeAt: HeldFace.portraitBox,
                    window: layout.windowIn(size),
                    picture: picture ?? _face(context, layout.windowIn(size)),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Where a team's cards go in a room: the largest portrait (a step of the
/// skin's) at which every card, as wide as its name, fits in rows.
@immutable
class _TeamLayout {
  const _TeamLayout._(
    this.role,
    this.tab,
    this.portrait,
    this.header,
    this.strip,
    this.rows, {
    required this.wide,
  });

  /// The largest cards that fit in [room], one for everyone on [team]; the
  /// team's word over them says the role.
  factory _TeamLayout.of(BuildContext context, FaceTeam team, Size room) {
    final all = _TeamLayout.all(context, team, room.width);
    return all.firstWhere(
      (layout) => layout.height <= room.height + precisionErrorTolerance,
      orElse: () => all.last,
    );
  }

  /// One card, the viewer's own as [page] names it, [portrait] wide.
  factory _TeamLayout.own(
    BuildContext context,
    RoleId role,
    FacePage page,
    double width,
    double portrait,
  ) => _sizes(
    context,
    role,
    page.name!,
    [page.tag!],
    width,
    portrait,
    stripOver: false,
  ).first;

  /// Small cards of the others in one row as wide as [width].
  factory _TeamLayout.row(BuildContext context, FaceTeam team, double width) {
    final all = _sizes(
      context,
      team.role,
      team.role.displayName,
      team.names,
      width,
      context.skin.parts.squarePortraitMany,
    );
    return all.firstWhere(
      (layout) => layout.rows.length == 1,
      orElse: () => all.last,
    );
  }

  /// Every size [team]'s cards come in, [width] wide, the largest first.
  static List<_TeamLayout> all(
    BuildContext context,
    FaceTeam team,
    double width,
  ) => _sizes(
    context,
    team.role,
    '',
    [if (team.withYou) NightCopy.you, ...team.names],
    width,
    (width - gap) / 2 - 2 * BoardCard.inset,
    wide: true,
  );

  static List<_TeamLayout> _sizes(
    BuildContext context,
    RoleId role,
    String tab,
    List<String> members,
    double width,
    double widest, {
    bool stripOver = true,
    bool wide = false,
  }) {
    final type = context.skin.typography;
    final parts = context.skin.parts;
    final stripLine = _measure(context, tab, type.tag);
    final strip = tab.isEmpty
        ? 0.0
        : math.max(
            BoardCard.defaultStripHeight,
            stripLine.height + 2 * BoardCard.stripUp,
          );
    final names = [
      for (final name in members) (name, _measure(context, name, type.name)),
    ];
    final header = math.max(
      BoardCard.defaultHeaderHeight,
      names.fold(0.0, (most, n) => math.max(most, n.$2.height)) +
          BoardCard.inset,
    );
    final stripWidth = tab.isEmpty
        ? 0.0
        : stripLine.width + 2 * (BoardCard.stripPad + BoardCard.inset);

    _TeamLayout at(double portrait) {
      final height = portrait > 0
          ? header +
                portrait * 3 / 4 +
                (stripOver ? foot : strip + BoardCard.inset)
          : header + strip + BoardCard.inset;
      final rows = <List<(String, Size)>>[];
      var used = 0.0;
      for (final (name, line) in names) {
        final wide = math.min(
          width,
          [
            portrait + 2 * BoardCard.inset,
            line.width + 2 * BoardCard.namePad,
            stripWidth,
          ].reduce(math.max),
        );
        if (rows.isEmpty || used + gap + wide > width) {
          rows.add([]);
          used = -gap;
        }
        rows.last.add((name, Size(wide, height)));
        used += gap + wide;
      }
      return _TeamLayout._(
        role,
        tab,
        portrait,
        header,
        strip,
        rows,
        wide: wide,
      );
    }

    // Names so long that each has its own row: a picture as wide as the
    // widest of their cards.
    final rows = at(widest).rows;
    final most = wide && rows.every((row) => row.length == 1)
        ? rows.fold(widest, (most, row) {
            final inner = row.single.$2.width - 2 * BoardCard.inset;
            return math.max(most, inner * 4 / 3 / widestWindow);
          })
        : widest;
    return [
      for (
        var portrait = most;
        portrait >= parts.squarePortraitLeast;
        portrait -= parts.squarePortraitStep
      )
        at(portrait),
      at(0),
    ];
  }

  /// The portrait's window on a card [size] large: as wide as the card, as
  /// far as [widestWindow]. Null: the end board's.
  Size? windowIn(Size size) {
    if (!wide || portrait <= 0) return null;
    final height = portrait * 3 / 4;
    return Size(
      math.max(
        portrait,
        math.min(size.width - 2 * BoardCard.inset, height * widestWindow),
      ),
      height,
    );
  }

  /// The widest window, over its height, that keeps every face whole.
  static const widestWindow = 1.8;

  /// Between cards, side by side and row under row (the end board's).
  static const gap = Space.md;

  /// The paper under a portrait, the strip lying over it (the end board's).
  static const foot = Space.smPlus;

  final RoleId role;

  /// The role on every card's strip; none when empty.
  final String tab;

  /// Every card's portrait width; 0: the cards are their words.
  final double portrait;
  final double header;
  final double strip;
  final List<List<(String, Size)>> rows;

  /// The pictures are as wide as their cards.
  final bool wide;

  double get height =>
      rows.fold(0.0, (sum, row) => sum + row.first.$2.height) +
      gap * math.max(0, rows.length - 1);
}

/// [text] on one line, as large as it is drawn.
Size _measure(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final size = painter.size;
  painter.dispose();
  return Size(size.width.ceilToDouble(), size.height.ceilToDouble());
}
