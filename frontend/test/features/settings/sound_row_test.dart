import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/audio/sound_set.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/sounds.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/setting_row.dart';
import 'package:midnight_village/design_system/primitives/sound_switch.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/audio/fake_audio_backend.dart';
import '../../helpers/finger.dart';
import '../../helpers/shell_setup.dart';
import '../../helpers/table_setup.dart';

// "Sound" in the settings and the loudspeaker on 02 are one switch.

const _tune = SoundSet(
  theme: {
    ThemeVariant.table: SoundFile(['assets/sounds/n.ogg']),
  },
);

final _row = find.widgetWithText(SettingRow, SettingsCopy.sound);
final _on02 = find.byType(SoundSwitch);

/// The page opened (again): only what the phone kept is left of before.
Future<TableSetup> _opened(WidgetTester tester, {bool atTable = true}) async {
  Sounds.reset();
  addTearDown(Sounds.reset);
  await Sounds.startWith(_tune, FakeAudioBackend.new, watchLifecycle: false);
  return TableSetup.pump(
    tester,
    lobby: atTable ? v2Lobby('detail_auto_deck_5') : null,
    viewer: atTable ? 'Ben' : null,
  );
}

Future<void> _settings(WidgetTester tester, TableSetup s) async {
  await pressLikeAFinger(tester, find.byType(SettingsOpener));
  await s.settle(tester);
}

Future<void> _close(WidgetTester tester, TableSetup s) async {
  await pressLikeAFinger(
    tester,
    find.widgetWithText(PrimaryButton, RoleSheetCopy.close),
  );
  await s.settle(tester);
}

void _bothShow(WidgetTester tester, {required bool on}) {
  expect(Sounds.on.value, on);
  expect(tester.widget<SettingRow>(_row).on, on);
  expect(tester.widget<SoundSwitch>(_on02).on, on);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('turned in the settings or on 02, the other shows it, also '
      'after a reload', (tester) async {
    var s = await _opened(tester);
    await _settings(tester, s);
    expect(find.byType(SettingRow).at(1).evaluate(), _row.evaluate());
    _bothShow(tester, on: false);

    await pressLikeAFinger(tester, _row);
    await s.settle(tester);
    _bothShow(tester, on: true);
    await s.close(tester);

    s = await _opened(tester);
    await _settings(tester, s);
    _bothShow(tester, on: true);
    await _close(tester, s);
    await tester.ensureVisible(_on02);
    await pressLikeAFinger(tester, _on02);
    await _settings(tester, s);
    _bothShow(tester, on: false);
    await s.close(tester);

    s = await _opened(tester);
    await _settings(tester, s);
    _bothShow(tester, on: false);
    await s.close(tester);
  });

  for (final (screen, sample) in [
    ('06', 'me_choose_prompt_seer'),
    ('08', 'me_talk_results_seen'),
    ('09', 'me_voting_picked'),
    ('12', 'me_results'),
  ]) {
    testWidgets('$screen has the row too, and it turns the sound on', (
      tester,
    ) async {
      Sounds.reset();
      addTearDown(Sounds.reset);
      final s = await ShellSetup.pump(
        tester,
        recordedMe(sample),
        learned: {...Cue.values},
        appRoutes: true,
        before: (s) => s.answerNightResultsSeen(),
      );
      await s.settle(tester);
      await pressLikeAFinger(tester, find.byType(SettingsOpener));
      await s.settle(tester);
      expect(find.byType(SettingRow).at(1).evaluate(), _row.evaluate());
      expect(tester.widget<SettingRow>(_row).on, isFalse);

      await pressLikeAFinger(tester, _row);
      await s.settle(tester);
      expect(Sounds.on.value, isTrue);
      expect(tester.widget<SettingRow>(_row).on, isTrue);
    });
  }

  testWidgets('no row on 01, at no table, nor on a phone that cannot sound', (
    tester,
  ) async {
    addTearDown(() => Sounds.available = true);
    var s = await _opened(tester, atTable: false);
    await _settings(tester, s);
    expect(find.byType(SettingRow), findsWidgets);
    expect(_row, findsNothing);
    await s.close(tester);

    Sounds.available = false;
    s = await _opened(tester);
    await _settings(tester, s);
    expect(find.byType(SettingRow), findsWidgets);
    expect(_row, findsNothing);
    await s.close(tester);
  });
}
