import 'package:flutter/widgets.dart';

import '../../../design_system/feel/sounds.dart';
import '../../../design_system/primitives/sound_switch.dart';

/// The table's sound on this phone, on or off (`Sounds.on`): the same switch
/// on every phone, so any of them can play and any can be silent.
class TableSoundSwitch extends StatelessWidget {
  const TableSoundSwitch({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: Sounds.on,
    builder: (context, on, _) => SoundSwitch(
      on: on,
      onPanel: true,
      onTap: () => Sounds.turn(on: !on),
    ),
  );
}
