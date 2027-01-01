part of 'end_board.dart';

// One card of `planEndBoard` placed, with what is pinned to it and the tags
// under it (docs/specs/frontend/end-board.md, sections 2 and 3).

/// One card placed at [rect], with what is pinned to it; [s] null is No
/// one's piece (its tags alone: no role, ribbon, seal or dealt card).
EndCard _card(
  EndSeat? s,
  SizedCard c,
  int row,
  Rect rect,
  Rect column,
  List<EndTag> tags, {
  required double roleLine,
  required Size word,
  required double wordLeast,
}) {
  final dw = EndMetrics.dealtWidth(c.pw);
  final dh = dw * EndMetrics.dealtRatio;
  final rw = EndMetrics.ribbonWidth(c.pw);
  final rh = EndMetrics.ribbonHeight(rw);
  final died = s?.died ?? false;
  final held = s == null ? null : _heldFace(s);
  final strip = EndMetrics.stripFor(roleLine);
  final seal = c.you
      ? Rect.fromLTWH(
          rect.right + EndMetrics.sealHang - EndMetrics.seal,
          math.max(
            rect.top + rect.height * EndMetrics.sealDown - EndMetrics.seal / 2,
            // Below the name, whatever the card's height.
            rect.top + c.header + 1,
          ),
          EndMetrics.seal,
          EndMetrics.seal,
        )
      : null;
  final card = EndCard(
    id: c.id,
    name: s?.seat.name ?? VoteCopy.noOne,
    token: s?.seat.token,
    row: row,
    look: s == null ? EndCardLook.loser : _lookOf(s),
    noOne: s == null,
    face: held?.face ?? RoleId.villager,
    strip: held?.strip ?? RoleId.villager,
    dealt: c.dealt ? s?.dealt : null,
    won: s?.won ?? false,
    hanged: died,
    pickedByHunter: s?.diedBy == EliminationReason.hunterChain,
    you: c.you,
    lit: (s?.won ?? false) && !died,
    rect: rect,
    portraitWidth: c.pw,
    nameWidth: c.nameWidth,
    angle: EndMetrics.angleOf(c.id, hanged: died),
    column: column,
    tags: tags,
    pin: tags.isEmpty
        ? null
        : Rect.fromLTWH(
            rect.left + EndMetrics.pinIn,
            rect.bottom - EndMetrics.pinUp,
            EndMetrics.pin,
            EndMetrics.pin,
          ),
    dealtRect: c.dealt
        ? Rect.fromLTWH(
            rect.left - EndMetrics.dealtOutX * dw,
            rect.top - EndMetrics.dealtOutY * dh,
            dw,
            dh,
          )
        : null,
    ribbonRect: died
        ? Rect.fromLTWH(
            rect.right - rw * EndMetrics.ribbonInside,
            rect.top - rh * (1 - EndMetrics.ribbonInside),
            rw,
            rh,
          )
        : null,
    header: c.header,
    stripHeight: strip,
    sealRect: seal,
  );
  return s == null
      ? card
      : card.stamped(wordOn(card, word: word, least: wordLeast));
}

/// The tags of [voters] under a card at [rect], as [SizedCard.strand] hangs
/// them: a strand of one column a little to the left each. All of them keep
/// inside the [column].
List<EndTag> _tags({
  required List<EndSeat> voters,
  required SizedCard card,
  required Rect rect,
  required Rect column,
  required double from,
  required EndMeasure measure,
}) {
  final room = column.width - 2 * EndMetrics.clear;
  final strand = card.strand;
  final first = from + EndMetrics.tagFirst;
  final lo = column.left + EndMetrics.clear;
  final hi = math.max(
    lo,
    column.right - EndMetrics.clear - math.min(strand.width, room),
  );
  return [
    for (final (t, v) in voters.indexed)
      () {
        final (:line, column: at) = strand.places[t];
        final natural =
            rect.left +
            EndMetrics.tagRoom / 4 -
            (strand.columns == 1 ? EndMetrics.tagStagger * line : 0);
        final width = math.min(
          EndMetrics.tagApron + measure(EndText.tag, v.seat.name),
          room,
        );
        return EndTag(
          voterId: v.seat.id,
          name: v.seat.name,
          token: v.seat.token,
          column: at,
          rect: Rect.fromLTWH(
            natural.clamp(lo, hi).toDouble() + strand.lefts[at],
            first + (card.tagHeight + EndMetrics.tagGap) * line,
            width,
            card.tagHeight,
          ),
        );
      }(),
  ];
}
