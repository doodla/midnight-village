import 'package:flutter/widgets.dart';

import '../faces/role_steps.dart';
import '../faces/role_steps_card.dart';
import '../faces/spoken_pieces.dart';
import '../models/role.dart';

/// The role sheet's words (03b, opened by holding any role card): the role's
/// card as picture steps, the one the 04 face shows (`RoleStepsCard`), on the
/// sheet's own paper, saying "At night" where no night is being played. In the
/// sheet's [room] it is whole; only large text makes it slide.
class RoleSheetBody extends StatelessWidget {
  const RoleSheetBody(this.role, {super.key, required this.inGame, this.room});

  final RoleId role;

  /// The roles in the deck the sheet is opened over, the only ones it names
  /// and draws; null where there is no deck: any role.
  final Set<RoleId>? inGame;

  /// The height the sheet has for it (`SheetScaffold.sized`).
  final double? room;

  @override
  Widget build(BuildContext context) {
    final steps = RoleSteps.sheet(role, inGame: inGame);
    return Semantics(
      container: true,
      label: spokenInTurn(steps.spoken),
      child: RoleStepsCard(steps, most: room),
    );
  }
}
