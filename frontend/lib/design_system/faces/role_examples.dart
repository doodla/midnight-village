import '../models/role.dart';

/// The roles on the example cards of [holder]'s drawing, in its order: roles
/// in tonight's set [inGame], never [holder], no role twice, so no drawing
/// reads as "this role is in play" of one that is not. A null among them is a
/// card face down: the set has no other role left. With no set known, the
/// drawing as first made ([_drawn]), which a set keeps wherever it can.
///
/// The same set gives the same cards on every phone. The set is what every
/// player sees, so the drawing tells nothing about who was dealt what.
List<RoleId?> examplesFor(RoleId holder, Set<RoleId>? inGame) {
  final drawn = _drawn[holder] ?? const <RoleId>[];
  if (inGame == null) return drawn;
  final spare = [
    for (final role in _plainestFirst)
      if (role != holder && inGame.contains(role) && !drawn.contains(role))
        role,
  ].iterator;
  return [
    for (final role in drawn)
      if (inGame.contains(role))
        role
      else
        spare.moveNext() ? spare.current : null,
  ];
}

/// The Seer's: a player's card, then two in the center.
const _drawn = {
  RoleId.seer: [RoleId.robber, RoleId.villager, RoleId.mason],
  RoleId.robber: [RoleId.troublemaker],
  RoleId.insomniac: [RoleId.villager],
  RoleId.doppelganger: [RoleId.seer],
};

/// What stands in for a role that is not in the set: the village first, since
/// a Werewolf, a Minion or a Tanner in a drawing reads as a hint.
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
  RoleId.minion,
  RoleId.tanner,
  RoleId.werewolf,
];
