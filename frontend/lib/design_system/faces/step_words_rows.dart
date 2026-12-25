part of 'role_steps_plan.dart';

/// The rows of words on a role's card: a step's, one beside a small card, and
/// whether the card may have moved since.
extension _Rows on _Planner {
  StepWords _how(String line) =>
      line == RoleCopy.sleep || line == NightCopy.slept
      ? StepWords.sleep
      : StepWords.line;

  /// A step's words into [placed] from [at], [room] wide; where they end.
  double _part(
    List<Placed> placed,
    String? label,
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

    if (label != null) {
      set(label, StepWords.label);
      top += Space.hairline;
    }
    for (final (i, line) in lines.indexed) {
      if (i > 0) top += Space.xxs;
      set(line, _how(line));
    }
    return top;
  }

  /// Where the words beside a small card start, the same in every row.
  double get _besideCard =>
      _cardSize(RoleCopy.player, dead: true).width +
      RoleStepsPlan.ribbonOver.dx +
      math.min(type.gap, Space.sm);

  /// A small card at the left, level with the heading of the words beside it.
  /// The ribbon on a card that dies is clear of the row over it.
  (List<Placed>, double) _row(
    CardPiece card,
    String? label,
    List<String> lines,
  ) {
    final size = _cardSize(card.label, dead: card.dead);
    final top = card.dead
        ? math.max(
            0.0,
            RoleStepsPlan.ribbonOver.dy + RoleStepsPlan.ribbonClear - type.gap,
          )
        : 0.0;
    final left = _besideCard;
    final words = <Placed>[];
    final end = _part(words, label, lines, Offset(left, top), width - left);
    return (
      [PlacedPiece(Offset(0, top) & size, card), ...words],
      math.max(end, top + size.height),
    );
  }

  /// Whether the card may have moved since: the words in the rows' column
  /// behind the swap's arrows, or alone where it cannot have.
  (List<Placed>, double) _since(List<String> lines) {
    final placed = <Placed>[];
    if (lines.single != RoleCopy.askAround) {
      return (placed, _part(placed, null, lines, Offset.zero, width));
    }
    const arrows = SwapArrows.besideWords;
    final left = _besideCard;
    final words = _part(placed, null, lines, Offset(left, 0), width - left);
    final tall = math.max(words, arrows.height);
    final column = _cardSize(RoleCopy.player).width;
    return (
      [
        PlacedArrows(
          Offset((column - arrows.width) / 2, (tall - arrows.height) / 2) &
              arrows,
        ),
        ...placed,
      ],
      tall,
    );
  }
}
