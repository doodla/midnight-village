import '../faces/face_content.dart';
import '../faces/night_report.dart';
import '../models/role.dart';

/// The roles that can move a card in front of another player, in the order
/// they act (`docs/specs/onuw/night-phase.md`): the Doppelganger as whom she
/// copied, at once and before everyone. The Drunk moves only their own.
const _swappers = [RoleId.doppelganger, RoleId.robber, RoleId.troublemaker];

/// Who may have moved this phone's own card since it last knew it, for My
/// night (08). Read only from what its player knows already, their own night
/// ([report]) and the deck everybody sees ([deck]): never from what
/// happened.
///
/// A card is last known as dealt, or as its player's own act left it (a
/// Robber who took one is past the others' turns but the Troublemaker's).
/// Nobody moves a card after the Drunk, and the Insomniac looks last.
List<RoleId> cardMovers(NightReport report, Map<RoleId, int> deck) {
  final acted = switch ((report.dealt, report.windowOne, report.saw)) {
    (RoleId.drunk || RoleId.insomniac, _, _) => _swappers.length,
    (_, CopiedResult(role: RoleId.insomniac), _) => _swappers.length,
    (RoleId.doppelganger, _, _) => 1,
    (_, _, RobbedResult()) => 2,
    _ => 0,
  };
  return [
    for (final role in _swappers.skip(acted))
      if (_canMove(role, report.dealt, deck)) role,
  ];
}

/// Whether the card this phone's player gave away in their own swap may not
/// have been the one they were dealt: somebody who acts before them can have
/// moved it, and nobody looks at the card they give. A Doppelganger who
/// swaps is before everyone.
bool gaveUnknown(RoleId dealt, Map<RoleId, int> deck) => _swappers
    .take(switch (dealt) {
      RoleId.drunk => _swappers.length,
      RoleId.robber => 1,
      _ => 0,
    })
    .any((role) => _canMove(role, dealt, deck));

/// Whether somebody else than the player dealt [dealt] can move a card as
/// [role] in a game of [deck].
bool _canMove(RoleId role, RoleId dealt, Map<RoleId, int> deck) {
  int held(RoleId role) => deck[role] ?? 0;
  if (held(role) <= (role == dealt ? 1 : 0)) return false;
  return role != RoleId.doppelganger ||
      held(RoleId.robber) + held(RoleId.troublemaker) > 0;
}
