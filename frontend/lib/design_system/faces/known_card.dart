import 'package:flutter/foundation.dart';

import '../copy/copy.dart';
import '../models/role.dart';
import 'face_content.dart';
import 'night_report.dart';

/// A player's own card as that player knows it (the painted board, issue
/// #583, "MY CARD"): never what is true and unknown to them.
@immutable
class KnownCard {
  KnownCard._(this.face, List<Words> lines) : lines = List.unmodifiable(lines);

  /// The role drawn on it; null is a back, a card its player knows was
  /// swapped for one they have not seen. A Doppelganger's own card shows the
  /// role she copied, as the end board draws it.
  final RoleId? face;

  /// What it says, in reading order; empty when the face says it all.
  final List<Words> lines;

  bool get isBack => face == null;

  @override
  bool operator ==(Object other) =>
      other is KnownCard &&
      other.face == face &&
      listEquals(other.lines, lines);

  @override
  int get hashCode => Object.hash(face, Object.hashAll(lines));

  @override
  String toString() => '${face?.name ?? 'back'}: ${lines.join(' ')}';
}

/// The card [report]'s player knows lies before them, at any moment from the
/// first look to the vote. The report is this phone's own `/me/`, so a swap
/// the player was not told of cannot be shown, or hinted at.
KnownCard knownCard(NightReport report) {
  final copy = switch (report.windowOne) {
    final CopiedResult look => look,
    _ => null,
  };
  final own = copy?.role ?? report.dealt;
  final copied = [
    if (copy != null) NightCopy.copied.fill({'name': copy.name}),
  ];
  // Her card has moved: the face no longer says which role she copied.
  final copiedCard = [
    if (copy != null)
      NightCopy.copiedCard.fill({
        'name': copy.name,
        'role': copy.role.displayName,
      }),
  ];
  final told = copy?.followUp ?? report.saw ?? SleptResult.none;
  return switch (told) {
    DrunkResult(:final center) => KnownCard._(null, [
      if (copy == null) SawCopy.were.fill({'role': own.displayName}),
      ...copiedCard,
      NightStoryCopy.drunk.fill({'pos': centerName(center).toLowerCase()}),
    ]),
    RobbedResult(:final role) => KnownCard._(role, [
      ...copiedCard,
      ...told.lines,
    ]),
    NewCardResult(:final role) when role != report.dealt => KnownCard._(role, [
      ...copiedCard,
      ...told.lines,
    ]),
    // Her look found the Doppelganger card, which plays as the Insomniac.
    NewCardResult() when copy != null => KnownCard._(own, [
      NightStoryCopy.copiedStill.fill({
        'copied': copy.name,
        'role': NightStoryCopy.oneVowel.fill({'role': own.displayName}),
      }),
    ]),
    NewCardResult() ||
    SeerPlayerResult() ||
    SeerCenterResult() ||
    WerewolvesResult() ||
    LoneWerewolfResult() ||
    MinionResult() ||
    MasonsResult() => KnownCard._(own, [
      ...copied,
      // A lone Werewolf who did not look is told so in My night, not here.
      for (final line in told.lines)
        if (line != SawCopy.didNothing) line,
    ]),
    // Nothing about this card: what they did stays in My night.
    SwappedResult() ||
    DidNothingResult() ||
    SleptResult() => KnownCard._(own, copied),
  };
}
