import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/primitives/setting_row.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/lobby/presentation/show_code_page.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';

import '../../helpers/finger.dart';
import '../../helpers/game_events.dart';
import '../../helpers/shell_setup.dart';

// The phone is held out to a neighbour as "Show the code" closes over the
// morning: My night's flap does the same on a phone whose role woke and on one
// that slept, whenever the day came. My night was never opened on either.

final _page = find.byType(ShowCodePage);
final _face = find.byType(HeldFace);

Future<void> _pass(WidgetTester tester, int milliseconds) async {
  for (var i = 0; i < milliseconds; i += 10) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

Future<void> _settings(WidgetTester tester) async {
  await pressLikeAFinger(tester, find.byType(SettingsOpener));
  await _pass(tester, 600);
}

Future<void> _code(WidgetTester tester) async {
  await pressLikeAFinger(
    tester,
    find.widgetWithText(SettingRow, SettingsCopy.showCode),
  );
  await _pass(tester, 600);
  expect(_page, findsOneWidget);
}

typedef _Phone = ({WidgetTester tester, void Function() dawn});

/// What the phone does before Close; what it gives back is done as the page
/// goes out.
typedef _Before = Future<void Function()?> Function(_Phone phone);

SealedNote? _note(WidgetTester tester) => tester
    .widgetList<SealedNote>(find.byType(SealedNote, skipOffstage: false))
    .firstOrNull;

/// The frames from Close on, 10 ms each, at which the flap stirs.
Future<List<int>> _stirsFromClose(
  WidgetTester tester,
  String role,
  _Before before,
) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_prompt_$role'),
    learned: {...Cue.values}..remove(Cue.myNight),
    appRoutes: true,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  s.answerPost('/action/', 'game/choose_submitted_seer');
  final answer = s.http.hold(
    method: 'POST',
    path: '/onuw/games/${s.gameId}/action/',
  );
  final asItGoes = await before((
    tester: tester,
    dawn: () {
      final talk = recordedMe('me_discussion_choose_$role');
      s
        ..answerMe(talk)
        ..ws.addServerEvent(GameEvents.ownView(talk))
        ..ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
    },
  ));
  var stood = _note(tester)?.stir ?? 0;
  await pressLikeAFinger(
    tester,
    find.descendant(of: _page, matching: find.byType(PrimaryButton)),
  );
  await tester.pump(const Duration(milliseconds: 10));
  expect(_page, findsOneWidget);
  asItGoes?.call();
  final stirs = <int>[];
  for (var i = 0; i < 400; i++) {
    final note = _note(tester);
    expect(_face, findsNothing, reason: '$role, frame $i');
    if (_page.evaluate().isEmpty) {
      expect(note?.open ?? false, isFalse, reason: '$role, frame $i');
    }
    final stir = note?.stir ?? 0;
    if (stir > stood) stirs.add(i);
    stood = stir;
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(_page, findsNothing);
  answer.releaseAll();
  await s.close(tester);
  return stirs;
}

void main() {
  _Before underTheSettings(int milliseconds) => (phone) async {
    await _settings(phone.tester);
    phone.dawn();
    await _pass(phone.tester, milliseconds);
    await _code(phone.tester);
    return null;
  };

  final days = <String, (int, _Before)>{
    'before the page, a card standing over the talk': (
      0,
      (phone) async {
        phone.dawn();
        await _pass(phone.tester, 6000);
        await _settings(phone.tester);
        await _code(phone.tester);
        return null;
      },
    ),
    'just before the page, a card on its way out': (0, underTheSettings(100)),
    'under the page': (
      1,
      (phone) async {
        await _settings(phone.tester);
        await _code(phone.tester);
        phone.dawn();
        await _pass(phone.tester, 3000);
        return null;
      },
    ),
    'as the page goes out': (
      1,
      (phone) async {
        await _settings(phone.tester);
        await _code(phone.tester);
        return phone.dawn;
      },
    ),
  };
  for (final MapEntry(key: day, value: (stirs, before)) in days.entries) {
    testWidgets('the day comes $day: the flap does the same with a card and '
        'without one', (tester) async {
      final woke = await _stirsFromClose(tester, 'insomniac', before);
      final slept = await _stirsFromClose(tester, 'villager', before);
      expect(woke, slept);
      expect(slept, hasLength(stirs));
    });
  }

  testWidgets('the page comes with a card on its way into the envelope: the '
      'flap is shut and still as it closes', (tester) async {
    // The Seer's own look, its answer still out as the day comes: once read,
    // it goes in by itself.
    Future<void> day(_Phone phone) async {
      await pressLikeAFinger(tester, find.text('Cleo').last);
      await tester.pump();
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await _pass(tester, 100);
      await _settings(tester);
      phone.dawn();
      await _pass(tester, 3000);
    }

    final stirs = await _stirsFromClose(tester, 'seer', (phone) async {
      await day(phone);
      final lay = tester.getRect(_face);
      for (var i = 0; i < 3000 && tester.getRect(_face) == lay; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(tester.getRect(_face), isNot(lay), reason: 'on its way in');
      await _code(tester);
      return null;
    });
    expect(stirs, isEmpty);
  });
}
