import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/sounds.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/primitives/setting_row.dart';
import 'package:midnight_village/design_system/primitives/sound_board.dart';
import 'package:midnight_village/design_system/primitives/sound_shapes.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/lobby/presentation/show_code_page.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';
import 'package:midnight_village/features/settings/presentation/settings_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/audio/fake_audio_backend.dart';
import '../../helpers/component_sheet.dart' show holdDown;
import '../../helpers/finger.dart';
import '../../helpers/game_events.dart';
import '../../helpers/in_front.dart';
import '../../helpers/shell_setup.dart';

// 08's foot: the settings' cog at the left, the soundboard's horn at the right,
// and neither in the other's way.

final _cog = find.byType(SettingsOpener);
final _sheet = find.byType(SettingsSheet);
final _horn = find.byType(SoundHorn);
final _keys = find.byType(SoundKey);
final _ready = find.widgetWithText(PrimaryButton, TalkCopy.readyToVote);
final _sound = find.widgetWithText(SettingRow, SpokenCopy.sound);
final _close = find.widgetWithText(PrimaryButton, RoleSheetCopy.close);
final _saidHorn = find.semantics.byLabel(SpokenCopy.sounds);
final _saidKey = find.semantics.byLabel(soundNames[Sounds.board.first.name]!);

Future<void> _pass(WidgetTester tester, [int milliseconds = 600]) async {
  for (var i = 0; i < milliseconds; i += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<ShellSetup> _talk(
  WidgetTester tester, {
  Size phone = const Size(360, 640),
  Set<Cue>? learned,
  bool settle = true,
  String at = 'me_talk_results_seen',
}) async {
  tester.view.physicalSize = phone;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  Sounds.reset();
  addTearDown(Sounds.reset);
  await Sounds.startWith(
    Sounds.catalogue,
    FakeAudioBackend.new,
    watchLifecycle: false,
  );
  final s = await ShellSetup.pump(
    tester,
    recordedMe(at),
    learned: learned ?? {...Cue.values},
    appRoutes: true,
    ownMovement: true,
    before: (s) => s.answerNightResultsSeen(),
  );
  if (settle) await s.settle(tester);
  return s;
}

Future<void> _leave(WidgetTester tester, ShellSetup s) async {
  await s.close(tester);
  await tester.pump(const Duration(seconds: 5));
}

Future<void> _press(WidgetTester tester, Finder what) async {
  await pressLikeAFinger(tester, what);
  await _pass(tester);
}

Future<void> _turn(WidgetTester tester, String setting) =>
    _press(tester, find.widgetWithText(SettingRow, setting));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final phone in const [
    Size(320, 568),
    Size(360, 640),
    Size(412, 915),
    Size(800, 1000),
  ]) {
    testWidgets('the horn stands a finger wide between the button and the '
        'edge, on $phone', (tester) async {
      final s = await _talk(tester, phone: phone);
      final horn = tester.getRect(_horn);
      final button = tester.getRect(_ready);
      expect(horn.width, 48);
      expect(horn.height, greaterThanOrEqualTo(48));
      expect(button.center.dx, closeTo(phone.width / 2, 0.1));
      expect(horn.left - button.right, greaterThanOrEqualTo(Space.md - 0.1));
      expect(horn.right, lessThanOrEqualTo(phone.width));
      if (phone.width >= 360) {
        final side = (phone.width - 440).clamp(0, double.infinity) / 2;
        expect(phone.width - side - horn.right, closeTo(Space.md, 0.1));
      }
      await _leave(tester, s);
    });
  }

  testWidgets('under "Show the code" neither the horn, the sheet nor the cog '
      'is in reach, and closed the sheet is not there', (tester) async {
    final semantics = tester.ensureSemantics();
    final s = await _talk(tester);
    await _press(tester, _cog);
    await _turn(tester, SettingsCopy.showCode);
    final page = find.byType(ShowCodePage);
    expect(page, findsOneWidget);
    for (final under in [_horn, _cog, _sheet, _sound, _ready]) {
      expect(under.hitTestable(), findsNothing);
    }
    for (final said in [SpokenCopy.sounds, SpokenCopy.sound]) {
      expect(find.semantics.byLabel(said), findsNothing);
    }
    expect(underSettingsProblems(tester, const Size(360, 640)), isEmpty);

    await _press(tester, find.descendant(of: page, matching: _close));
    expect(page, findsNothing);
    expect(_sheet, findsNothing);
    expect(_horn.hitTestable(), findsOneWidget);
    expect(_cog.hitTestable(), findsOneWidget);
    semantics.dispose();
    await _leave(tester, s);
  });

  testWidgets('a tap on the cog with the strip open closes the strip and '
      'opens the sheet; under it neither is in reach', (tester) async {
    final semantics = tester.ensureSemantics();
    final s = await _talk(tester);
    final at = tester.getCenter(_horn);
    await _press(tester, _horn);
    expect(_keys, findsNWidgets(Sounds.board.length));
    final key = tester.getCenter(_keys.first);

    await pressLikeAFinger(tester, _cog);
    await tester.pump();
    expect(_keys, findsNothing);
    await _pass(tester);
    expect(_sheet, findsOneWidget);
    expect(_horn.hitTestable(), findsNothing);
    expect(_saidHorn, findsNothing);
    expect(_saidKey, findsNothing);

    await pressAtLikeAFinger(tester, key);
    await _pass(tester);
    expect(_keys, findsNothing);
    if (_sheet.evaluate().isEmpty) await _press(tester, _cog);
    await pressAtLikeAFinger(tester, at);
    await _pass(tester);
    expect(_keys, findsNothing);
    expect(_sheet, findsNothing, reason: 'a touch beside the sheet closes it');

    await _press(tester, _horn);
    expect(_keys, findsWidgets);
    await _leave(tester, s);
    semantics.dispose();
  });

  testWidgets('a finger that lands on the cog and slides off it leaves the '
      'strip open', (tester) async {
    final s = await _talk(tester);
    await _press(tester, _horn);
    expect(_keys, findsWidgets);
    final finger = await tester.startGesture(tester.getCenter(_cog));
    await _pass(tester, 100);
    await finger.moveBy(const Offset(0, -200));
    await finger.up();
    await _pass(tester);
    expect(_sheet, findsNothing);
    expect(_keys, findsWidgets);
    await _leave(tester, s);
  });

  testWidgets('a screen reader opens the settings with the strip open: the '
      'strip is gone', (tester) async {
    final semantics = tester.ensureSemantics();
    final s = await _talk(tester);
    await _press(tester, _horn);
    expect(_saidKey, findsOne);
    tester.semantics.tap(find.semantics.byLabel(SettingsCopy.spoken));
    await _pass(tester);
    expect(_sheet, findsOneWidget);
    expect(_keys, findsNothing);
    expect(_saidKey, findsNothing);
    expect(_saidHorn, findsNothing);
    await _leave(tester, s);
    semantics.dispose();
  });

  // The row says what this phone does here, where only the horn sounds: also
  // on a phone that does not play the table's tune.
  for (final (phone, turned) in [
    ('never touched', null),
    ('turned on', true),
    ('turned off', false),
  ]) {
    testWidgets('$phone, "Sound" and the horn say the same, and one tap '
        'changes both', (tester) async {
      final s = await _talk(tester);
      if (turned != null) Sounds.turn(on: turned);
      await _pass(tester);
      final tuneAt = Sounds.settings.value.playsAt;
      List<Rect> row() => [tester.getRect(_cog), tester.getRect(_ready)];
      final before = row();

      Future<void> says({required bool on}) async {
        expect(tester.widget<SettingRow>(_sound).on, on);
        await _press(tester, _close);
        expect(_horn.hitTestable(), on ? findsOneWidget : findsNothing);
        expect(row(), before);
        await _press(tester, _cog);
      }

      final on = turned ?? true;
      await _press(tester, _cog);
      await says(on: on);
      await _turn(tester, SpokenCopy.sound);
      await says(on: !on);
      await _turn(tester, SpokenCopy.sound);
      await says(on: on);
      expect(
        Sounds.settings.value.playsAt,
        tuneAt,
        reason: 'the talk\'s switch never makes this phone play the tune',
      );
      await _leave(tester, s);
    });
  }

  testWidgets('the talk ends under the open sheet: "Sound" says what the next '
      'screen\'s switch does', (tester) async {
    final s = await _talk(tester);
    await _press(tester, _cog);
    expect(tester.widget<SettingRow>(_sound).on, isTrue);
    s.answerMe(recordedMe('me_voting_picked'));
    s.ws.addServerEvent(GameEvents.phaseChange(phase: 'voting'));
    await _pass(tester, 3000);
    expect(_horn, findsNothing);
    expect(_sheet, findsOneWidget);
    expect(tester.widget<SettingRow>(_sound).on, isFalse);
    await _leave(tester, s);
  });

  testWidgets('the talk comes under the open sheet: "Sound" is the horn\'s', (
    tester,
  ) async {
    final s = await _talk(tester, at: 'me_choose_prompt_seer');
    await _press(tester, _cog);
    expect(tester.widget<SettingRow>(_sound).on, isFalse);
    s.answerMe(recordedMe('me_talk_results_seen'));
    s.ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
    await _pass(tester, 8000);
    expect(_horn, findsOneWidget);
    expect(_sheet, findsOneWidget);
    expect(tester.widget<SettingRow>(_sound).on, isTrue);
    await _leave(tester, s);
  });

  testWidgets('beside "Close" the horn is not seen and not in reach', (
    tester,
  ) async {
    final s = await _talk(tester);
    bool seen() => !tester
        .widgetList<Visibility>(
          find.ancestor(of: _horn, matching: find.byType(Visibility)),
        )
        .any((part) => !part.visible);
    expect(seen(), isTrue);
    await _press(tester, _cog);
    expect(_close.hitTestable(), findsOneWidget);
    expect(seen(), isFalse);
    expect(_horn.hitTestable(), findsNothing);
    await _press(tester, _close);
    expect(seen(), isTrue);
    await _leave(tester, s);
  });

  testWidgets('while My night is held the cog is away, and back after it; the '
      'horn is where it was', (tester) async {
    final s = await _talk(tester);
    final horn = tester.getRect(_horn);
    final finger = await holdDown(tester, find.byType(SealedNote));
    await _pass(tester);
    expect(_cog.hitTestable(), findsNothing);
    expect(tester.getRect(_horn), horn);
    await finger.up();
    await _pass(tester);
    expect(_cog.hitTestable(), findsOneWidget);
    expect(_horn.hitTestable(), findsOneWidget);
    await _leave(tester, s);
  });

  for (final less in [false, true]) {
    testWidgets(
      'the horn\'s one swing, with Less movement ${less ? 'on: it '
                'hangs still' : 'off'}',
      (tester) async {
        final s = await _talk(
          tester,
          learned: {...Cue.values}..remove(Cue.horn),
          settle: false,
        );
        await tester.pump(const Duration(milliseconds: 100));
        if (less) {
          await pressLikeAFinger(tester, _cog);
          await tester.pump(const Duration(milliseconds: 100));
          await pressLikeAFinger(
            tester,
            find.widgetWithText(SettingRow, SettingsCopy.lessMovement),
          );
          await tester.pump(const Duration(milliseconds: 16));
          await pressLikeAFinger(tester, _close);
        }
        var swung = false;
        for (var i = 0; i < 200; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          for (final turn in tester.widgetList<Transform>(
            find.descendant(of: _horn, matching: find.byType(Transform)),
          )) {
            swung = swung || turn.transform.entry(1, 0).abs() > 0.001;
          }
        }
        expect(swung, !less);
        await _leave(tester, s);
      },
    );
  }
}
