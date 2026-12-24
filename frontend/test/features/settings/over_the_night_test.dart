import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/feel/card_flight.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/settings/presentation/settings_layer.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';
import 'package:midnight_village/features/settings/presentation/settings_sheet.dart';

import '../../helpers/component_sheet.dart' show holdDown;
import '../../helpers/finger.dart';
import '../../helpers/game_events.dart';
import '../../helpers/shell_setup.dart';

// A secret's face and the card that flies between two screens are drawn over
// their screen, never over this phone's settings; and while a face is up the
// cog is out of the way, as the screen's own button is.

final _cog = find.byType(SettingsOpener);
final _sheet = find.byType(SettingsSheet);
final _spoken = find.semantics.byLabel(SettingsCopy.spoken);

/// The press the cog offers a finger.
final _press = find.descendant(
  of: _cog,
  matching: find.byWidgetPredicate(
    (w) => w is GestureDetector && w.onTap != null,
  ),
);
final _face = find.byType(HeldFace);
final _close = find.widgetWithText(PrimaryButton, RoleSheetCopy.close);

Future<void> _pass(WidgetTester tester, int milliseconds) async {
  for (var i = 0; i < milliseconds; i += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<ShellSetup> _screen(WidgetTester tester, String sample) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe(sample),
    learned: {...Cue.values},
    appRoutes: true,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  return s;
}

Future<void> _openSettings(WidgetTester tester) async {
  await pressLikeAFinger(tester, _cog);
  await _pass(tester, 600);
  expect(_sheet, findsOneWidget);
}

/// What is drawn where the sheet lies, inside its torn edges.
Future<Uint8List> _drawnAtTheSheet(WidgetTester tester) async {
  final at = tester.getRect(_sheet).deflate(12);
  final bytes = await tester.runAsync(() async {
    final app = await captureImage(tester.binding.rootElement!);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(app, at, Offset.zero & at.size, Paint());
    final cut = await recorder.endRecording().toImage(
      at.width.floor(),
      at.height.floor(),
    );
    return (await cut.toByteData())!.buffer.asUint8List();
  });
  return bytes!;
}

/// The Seer's look at Cleo's card, its answer still on its way.
Future<(ShellSetup, void Function())> _choosing(WidgetTester tester) async {
  final s = await _screen(tester, 'me_choose_prompt_seer');
  s.answerPost('/action/', 'game/choose_submitted_seer');
  final post = s.http.hold(
    method: 'POST',
    path: '/onuw/games/${s.gameId}/action/',
  );
  await pressLikeAFinger(tester, find.text('Cleo').last);
  await tester.pump();
  await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
  await _pass(tester, 100);
  return (s, post.release);
}

void main() {
  testWidgets('a night result that comes while the settings are open lies '
      'under them, dimmed to its top; closed, it is up and a touch puts it '
      'away', (tester) async {
    final (_, answer) = await _choosing(tester);
    await _openSettings(tester);
    final before = await _drawnAtTheSheet(tester);

    answer();
    await _pass(tester, 600);
    expect(_face, findsOneWidget);
    expect(await _drawnAtTheSheet(tester), before);
    expect(
      tester.getRect(find.byType(BoardDim)).top,
      lessThanOrEqualTo(tester.getRect(_face).top),
    );

    await pressLikeAFinger(tester, _close);
    await _pass(tester, 600);
    expect(_sheet, findsNothing);
    expect(_face, findsOneWidget);
    expect(_cog.hitTestable(), findsNothing);
    await pressAtLikeAFinger(tester, const Offset(180, 200));
    await _pass(tester, 300);
    expect(_face, findsNothing);
    expect(_cog.hitTestable(), findsOneWidget);
  });

  testWidgets('with a night result up, a touch where the cog was puts the '
      'result away and opens nothing', (tester) async {
    final (_, answer) = await _choosing(tester);
    final at = tester.getCenter(_cog);
    answer();
    await _pass(tester, 600);
    expect(_face, findsOneWidget);
    expect(_cog.hitTestable(), findsNothing);

    await pressAtLikeAFinger(tester, at);
    await _pass(tester, 600);
    expect(_face, findsNothing);
    expect(_sheet, findsNothing);
    await _openSettings(tester);
  });

  testWidgets('the card that flies from 04 to 06 goes under the open '
      'settings', (tester) async {
    final s = await _screen(tester, 'me_look_stage');
    await _openSettings(tester);
    final before = await _drawnAtTheSheet(tester);
    final lies = tester.getRect(_sheet);
    final board = recordedMe('me_choose_prompt_seer');
    s
      ..answerMe(board)
      ..ws.addServerEvent(GameEvents.ownView(board));

    final flying = find.byKey(CardFlight.flyingKey);
    var crossed = 0;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (flying.evaluate().isEmpty) continue;
      if (!tester.getRect(flying).overlaps(lies)) continue;
      crossed++;
      expect(await _drawnAtTheSheet(tester), before);
    }
    expect(crossed, greaterThan(0));
  });

  for (final (screen, sample, card) in [
    ('04', 'me_look_stage', find.byType(FaceDownCard)),
    (
      '06',
      'me_choose_prompt_seer',
      find.ancestor(
        of: find.text(NightCopy.you),
        matching: find.byType(FaceDownCard),
      ),
    ),
    ('08', 'me_talk_results_seen', find.byType(SealedNote)),
  ]) {
    testWidgets('$screen: while the card is held the cog is out of sight and '
        'offers no press; let go, it is back at once', (tester) async {
      final s = await _screen(tester, sample);
      final at = tester.getCenter(_cog);
      expect(_cog.hitTestable(), findsOneWidget);
      expect(_press, findsOneWidget);
      expect(_spoken, findsOne);

      final finger = await holdDown(tester, card);
      expect(_cog.hitTestable(), findsNothing);
      expect(_press, findsNothing);
      expect(_spoken, findsNothing);
      await pressAtLikeAFinger(tester, at);
      await _pass(tester, 300);
      expect(_sheet, findsNothing);

      await finger.up();
      await s.settle(tester);
      expect(_cog.hitTestable(), findsOneWidget);
      expect(_press, findsOneWidget);
      expect(_spoken, findsOne);
      expect(tester.getCenter(_cog), at);
    });
  }

  for (final way in ['Close', 'the card itself, beside the sheet']) {
    testWidgets('a hold 60 ms after the settings were closed, by $way, shows '
        'the card', (tester) async {
      await _screen(tester, 'me_look_stage');
      await _openSettings(tester);
      final card = tester.getRect(find.byType(FaceDownCard));
      final beside = Offset(card.center.dx, tester.getRect(_sheet).top - 60);
      expect(card.contains(beside), isTrue);
      await pressAtLikeAFinger(
        tester,
        way == 'Close' ? tester.getCenter(_close) : beside,
      );
      await tester.pump(const Duration(milliseconds: 60));

      final finger = await tester.startGesture(beside);
      await _pass(tester, 400);
      expect(_face, findsOneWidget);
      await finger.up();
      await _pass(tester, 300);
    });
  }

  testWidgets('a tap elsewhere 60 ms after Close counts', (tester) async {
    await _screen(tester, 'me_choose_prompt_seer');
    await _openSettings(tester);
    await pressLikeAFinger(tester, _close);
    await tester.pump(const Duration(milliseconds: 60));
    await pressLikeAFinger(tester, find.text('Cleo').last);
    await _pass(tester, 300);
    expect(find.text(NightCopy.see.fill({'cards': 'Cleo'})), findsOneWidget);
  });
}
