part of 'held_face.dart';

/// A team in the portrait's place: its word over one end-board card per
/// other member ([BoardCard]: their name, the team's role on its strip, on
/// the paper the end board's night gives it), all with one portrait as large
/// as the room allows and never wider than two to a row, each card as wide
/// as its name needs. With no room for portraits the cards are their words.
/// Nobody to show: the word in their place ("Only you", "No one").
class _TeamPicture extends StatelessWidget {
  const _TeamPicture(this.team);

  final FaceTeam team;

  /// The least height it is drawn in at [width]: the word over the cards
  /// with no portraits.
  static double leastHeight(BuildContext context, FaceTeam team, double width) {
    final type = context.skin.typography;
    final label = _measure(context, team.label, type.headline).height;
    final below = switch (team.alone) {
      final word? => _measure(context, word, type.display).height,
      null => _TeamLayout.of(context, team, Size(width, 0)).height,
    };
    return label + Space.sm + below;
  }

  @override
  Widget build(BuildContext context) {
    final type = context.skin.typography;
    final ink = context.ground.text;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: Space.sm,
      children: [
        FitLine(team.label, style: type.headline.copyWith(color: ink)),
        if (team.alone case final word?)
          FitWords(
            word,
            style: type.display.copyWith(color: ink),
            textAlign: TextAlign.center,
            floor: ReadingFloor.act,
          )
        else
          Flexible(
            child: LayoutBuilder(
              builder: (context, constraints) => _TeamCards(
                _TeamLayout.of(context, team, constraints.biggest),
              ),
            ),
          ),
      ],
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
  const _TeamCards(this.layout, {this.start = false});

  final _TeamLayout layout;
  final bool start;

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
                    strip: layout.role.displayName,
                    paper: paper,
                    size: size,
                    portraitWidth: layout.portrait,
                    rect: Offset.zero & size,
                    angle: tilt.angle(Tilt.seededCard(name)),
                    headerHeight: layout.header,
                    stripHeight: layout.strip,
                    decodeAt: HeldFace.portraitBox,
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
    this.portrait,
    this.header,
    this.strip,
    this.rows,
  );

  /// The largest cards that fill [room].
  factory _TeamLayout.of(BuildContext context, FaceTeam team, Size room) {
    final widest = (room.width - gap) / 2 - 2 * BoardCard.inset;
    return _TeamLayout._largest(
      context,
      team,
      room.width,
      widest,
      (layout) => layout.height <= room.height,
    );
  }

  /// Small cards in one row as wide as [width].
  factory _TeamLayout.row(BuildContext context, FaceTeam team, double width) =>
      _TeamLayout._largest(
        context,
        team,
        width,
        context.skin.parts.squarePortraitMany,
        (layout) => layout.rows.length == 1,
      );

  factory _TeamLayout._largest(
    BuildContext context,
    FaceTeam team,
    double width,
    double widest,
    bool Function(_TeamLayout layout) fits,
  ) {
    final type = context.skin.typography;
    final parts = context.skin.parts;
    final role = team.role;
    final stripLine = _measure(context, role.displayName, type.tag);
    final strip = math.max(
      BoardCard.defaultStripHeight,
      stripLine.height + 2 * BoardCard.stripUp,
    );
    final names = [
      for (final name in team.names) (name, _measure(context, name, type.name)),
    ];
    final header = math.max(
      BoardCard.defaultHeaderHeight,
      names.fold(0.0, (most, n) => math.max(most, n.$2.height)) +
          BoardCard.inset,
    );
    final stripWidth =
        stripLine.width + 2 * (BoardCard.stripPad + BoardCard.inset);

    _TeamLayout at(double portrait) {
      final height = portrait > 0
          ? header + portrait * 3 / 4 + foot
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
      return _TeamLayout._(role, portrait, header, strip, rows);
    }

    for (
      var portrait = widest;
      portrait >= parts.squarePortraitLeast;
      portrait -= parts.squarePortraitStep
    ) {
      final layout = at(portrait);
      if (fits(layout)) return layout;
    }
    return at(0);
  }

  /// Between cards, side by side and row under row (the end board's).
  static const gap = Space.md;

  /// The paper under a portrait, the strip lying over it (the end board's).
  static const foot = Space.smPlus;

  final RoleId role;

  /// Every card's portrait width; 0: the cards are their words.
  final double portrait;
  final double header;
  final double strip;
  final List<List<(String, Size)>> rows;

  double get height =>
      rows.fold(0.0, (sum, row) => sum + row.first.$2.height) +
      gap * math.max(0, rows.length - 1);
}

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
