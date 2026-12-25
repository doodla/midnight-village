import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/host/app_download.dart';
import '../../../core/host/vibration.dart';
import '../../../design_system/copy/copy.dart';
import '../../../design_system/feel/haptics.dart';
import '../../../design_system/feel/sounds.dart';
import '../../../design_system/feel/press.dart';
import '../../../design_system/layout/space.dart';
import '../../../design_system/primitives/paper_card.dart';
import '../../../design_system/primitives/qr_picture.dart';
import '../../../design_system/primitives/setting_row.dart';
import '../../../design_system/primitives/sound_switch.dart';
import '../../../design_system/skin/skin.dart';
import '../phone_settings.dart';

/// This phone's settings, one row each. A row is there only where it does
/// something on this phone; a new setting is one more row here. [atTable]: a
/// phone sounds at a table and nowhere else. [onShowCode] opens the table's
/// code; null where there is none.
List<Widget> settingRows(
  BuildContext context,
  WidgetRef ref, {
  required bool atTable,
  VoidCallback? onShowCode,
}) {
  final set = ref.watch(phoneSettingsProvider);
  final store = ref.read(phoneSettingsProvider.notifier);
  final moves = !MediaQuery.disableAnimationsOf(context);
  final app = ref.watch(appDownloadProvider);
  return [
    if (onShowCode != null)
      SettingRow(
        label: SettingsCopy.showCode,
        onTap: onShowCode,
        control: (press) => PressFade(
          press: press,
          to: context.skin.dimmed,
          child: Builder(
            builder: (context) => CodeGlyph(color: context.ground.text),
          ),
        ),
      ),
    if (Sounds.available && atTable)
      ValueListenableBuilder(
        valueListenable: Sounds.heard,
        builder: (context, on, _) => SettingRow(
          label: SpokenCopy.sound,
          on: on,
          onTap: () => Sounds.turnHeard(on: !on),
          control: (press) => SoundSwitch.mark(on: on, press: press),
        ),
      ),
    if (ref.watch(phoneVibratesProvider))
      SettingRow(
        label: SettingsCopy.vibration,
        on: set.vibration,
        onTap: () {
          store.setVibration(on: !set.vibration);
          if (!set.vibration) Haptics.light(context);
        },
        control: (press) => PaperSwitch(on: set.vibration, press: press),
      ),
    SettingRow(
      label: SettingsCopy.lessMovement,
      on: !moves,
      onTap: () => store.setLessMovement(on: moves),
      control: (press) => PaperSwitch(on: !moves, press: press),
    ),
    if (app != null)
      SettingRow(
        label: SettingsCopy.androidApp,
        spoken: SettingsCopy.get,
        onTap: app.open,
        control: (press) => SlipWord(SettingsCopy.get, press: press),
      ),
  ];
}

/// The sheet the settings are on: bone paper, pinned, as high as its [rows]
/// and never higher than [room]. With more rows than fit it scrolls, and the
/// last one in sight is cut through its middle, so it is seen to go on.
class SettingsSheet extends StatelessWidget {
  const SettingsSheet({super.key, required this.rows, required this.room});

  final List<Widget> rows;
  final double room;

  static const _rim = Space.xs;

  @override
  Widget build(BuildContext context) {
    final row = SettingRow.heightOf(context);
    final free = room - 2 * _rim;
    final all = row * rows.length;
    final shown = all <= free ? all : ((free / row - 0.5).floor() + 0.5) * row;
    return PaperCard(
      pinned: true,
      id: #settings,
      padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: _rim),
      child: SizedBox(
        height: shown,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          ),
        ),
      ),
    );
  }
}
