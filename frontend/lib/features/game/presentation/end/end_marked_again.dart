import 'package:flutter/widgets.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/press.dart';
import '../../../../design_system/primitives/death_mark.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/skin/skin.dart';

/// A guest's "Play again" once they have marked it: no longer the amber, the
/// "Go again" stamp their card now wears, as wide and tall as the button. A
/// tap clears the mark.
class MarkedAgain extends StatelessWidget {
  const MarkedAgain({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final type = ButtonSize.large.label(skin.typography);
    return Semantics(
      button: true,
      toggled: true,
      label: EndCopy.playAgain,
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        builder: (context, press, child) => PressSink(
          press: press,
          by: PressSink.dip,
          child: PressFade(press: press, to: skin.dimmed, child: child),
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: double.infinity,
            height: ButtonSize.large.primaryHeight,
            child: InkStamp(
              label: EndCopy.againTag,
              burst: false,
              turn: 0,
              plate: skin.parts.againStamp,
              style: type,
              inner: false,
            ),
          ),
        ),
      ),
    );
  }
}
