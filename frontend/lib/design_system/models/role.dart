enum TeamId { werewolf, village, independent }

enum RoleId {
  werewolf,
  minion,
  villager,
  seer,
  robber,
  troublemaker,
  drunk,
  insomniac,
  mason,
  hunter,
  tanner,
  doppelganger;

  /// The role the server names [name] ("Werewolf", "Doppelganger"), or null
  /// for a name it does not use.
  static RoleId? fromServer(String name) =>
      values.where((role) => role.displayName == name).firstOrNull;
}

/// The roles that wake at night, in the order they wake (the rules' wake
/// order, `docs/specs/onuw/night-phase.md`). The server sends no order before
/// the end board, so the app keeps this one table (the talk's `NightRail`).
const nightOrder = [
  RoleId.doppelganger,
  RoleId.werewolf,
  RoleId.minion,
  RoleId.mason,
  RoleId.seer,
  RoleId.robber,
  RoleId.troublemaker,
  RoleId.drunk,
  RoleId.insomniac,
];

extension RoleIdX on RoleId {
  TeamId get team => switch (this) {
    RoleId.werewolf => TeamId.werewolf,
    RoleId.minion => TeamId.werewolf,
    RoleId.tanner => TeamId.independent,
    _ => TeamId.village,
  };

  String get displayName => switch (this) {
    RoleId.werewolf => 'Werewolf',
    RoleId.minion => 'Minion',
    RoleId.villager => 'Villager',
    RoleId.seer => 'Seer',
    RoleId.robber => 'Robber',
    RoleId.troublemaker => 'Troublemaker',
    RoleId.drunk => 'Drunk',
    RoleId.insomniac => 'Insomniac',
    RoleId.mason => 'Mason',
    RoleId.hunter => 'Hunter',
    RoleId.tanner => 'Tanner',
    RoleId.doppelganger => 'Doppelganger',
  };

  /// More than one of it in a deck ("3 Villagers", "2 Werewolves").
  String get pluralName =>
      this == RoleId.werewolf ? 'Werewolves' : '${displayName}s';
}
