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

/// The cards in their rows, centred, as tall as they are.
class _TeamCards extends StatelessWidget {
  const _TeamCards(this.layout);

  final _TeamLayout layout;

  @override
  Widget build(BuildContext context) {
    final tilt = context.skin.tilt;
    final paper = BoardPaper.atNight(layout.role);
    return Center(
      heightFactor: 1,
      child: Column(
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

  factory _TeamLayout.of(BuildContext context, FaceTeam team, Size room) {
    final type = context.skin.typography;
    final parts = context.skin.parts;
    final role = team.role;
    final stripLine = _measure(context, role.displayName, type.tag);
    final strip = math.max(
      BoardCard.defaultStripHeight,
      stripLine.height + 2 * BoardCard.stripUp,
    );
    final names = {
      for (final name in team.names) name: _measure(context, name, type.name),
    };
    final header = math.max(
      BoardCard.defaultHeaderHeight,
      names.values.fold(0.0, (most, s) => math.max(most, s.height)) +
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
      for (final MapEntry(key: name, value: line) in names.entries) {
        final width = math.min(
          room.width,
          [
            portrait + 2 * BoardCard.inset,
            line.width + 2 * BoardCard.namePad,
            stripWidth,
          ].reduce(math.max),
        );
        if (rows.isEmpty || used + gap + width > room.width) {
          rows.add([]);
          used = -gap;
        }
        rows.last.add((name, Size(width, height)));
        used += gap + width;
      }
      return _TeamLayout._(role, portrait, header, strip, rows);
    }

    final widest = (room.width - gap) / 2 - 2 * BoardCard.inset;
    for (
      var portrait = widest;
      portrait >= parts.squarePortraitLeast;
      portrait -= parts.squarePortraitStep
    ) {
      final layout = at(portrait);
      if (layout.height <= room.height) return layout;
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
