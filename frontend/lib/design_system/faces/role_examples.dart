import '../models/role.dart';

/// The roles on the example cards of [holder]'s drawing, in its order: roles
/// in tonight's set [inGame], never [holder], no role twice, so no drawing
/// reads as "this role is in play" of one that is not. A null among them is a
/// card face down: the set has no role left that may stand there
/// ([_plainestFirst]). A player's card is filled before the center's. With no
/// set known, the drawing as first made ([_drawn]), which a set keeps wherever
/// it can.
///
/// The same set gives the same cards on every phone. The set is what every
/// player sees, so the drawing tells nothing about who was dealt what.
///
/// [became]: a Doppelganger holds the card. She is the only one, so no other
/// card may show her.
List<RoleId?> examplesFor(
  RoleId holder,
  Set<RoleId>? inGame, {
  bool became = false,
}) {
  final drawn = _drawn[holder] ?? const <RoleId>[];
  if (inGame == null) return drawn;
  final left = [
    for (final role in _plainestFirst)
      if (role != holder &&
          inGame.contains(role) &&
          !(became && role == RoleId.doppelganger))
        role,
  ];
  RoleId? standIn() =>
      left.where((role) => !drawn.contains(role)).firstOrNull ??
      left.firstOrNull;
  final shown = <RoleId?>[];
  for (final role in drawn) {
    final card = left.contains(role) ? role : standIn();
    left.remove(card);
    shown.add(card);
  }
  return shown;
}

/// The Seer's: a player's card, then two in the center.
const _drawn = {
  RoleId.seer: [RoleId.robber, RoleId.villager, RoleId.mason],
  RoleId.robber: [RoleId.troublemaker],
  RoleId.insomniac: [RoleId.villager],
  RoleId.doppelganger: [RoleId.seer],
};

/// Every role that may be an example. Never a Werewolf, a Minion or a Tanner:
/// on a "Player" card it reads as a hint that a player is one.
const _plainestFirst = [
  RoleId.villager,
  RoleId.hunter,
  RoleId.seer,
  RoleId.robber,
  RoleId.troublemaker,
  RoleId.drunk,
  RoleId.insomniac,
  RoleId.mason,
  RoleId.doppelganger,
];
