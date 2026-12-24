import 'package:flutter/widgets.dart';

import '../faces/role_steps.dart';
import '../faces/role_steps_card.dart';
import '../faces/spoken_pieces.dart';
import '../models/role.dart';

/// The role sheet's words (03b, opened by holding any role card): the role's
/// card as picture steps, the one the 04 face shows (`RoleStepsCard`), on the
/// sheet's own paper, saying "At night" where no night is being played.
class RoleSheetBody extends StatelessWidget {
  const RoleSheetBody(this.role, {super.key});

  final RoleId role;

  @override
  Widget build(BuildContext context) {
    final steps = RoleSteps.sheet(role);
    return Semantics(
      container: true,
      label: spokenInTurn(steps.spoken),
      child: RoleStepsCard(steps),
    );
  }
}
