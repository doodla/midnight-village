import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/night_card.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';
import 'package:midnight_village/features/settings/presentation/settings_sheet.dart';

import '../../helpers/finger.dart';
import '../../helpers/game_events.dart';
import '../../helpers/shell_setup.dart';

// A card opened by a tap stays up with no finger on it, and the board's card
// goes on over the morning: the cog is away exactly as long as a face is up,
// however it goes down, and no face leaves it away for good.

final _cog = find.byType(SettingsOpener);
final _face = find.byType(HeldFace);

bool get _cogThere => _cog.hitTestable().evaluate().isNotEmpty;
bool get _faceUp => _face.evaluate().isNotEmpty;

/// My night, which 08 draws on its own board.
bool get _nightUp =>
    (find.byType(SealedNote).evaluate().single.widget as SealedNote).open;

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
  expect(_cogThere, isTrue);
  return s;
}

void _dawn(ShellSetup s) {
  final talk = recordedMe('me_discussion_choose_seer');
  s
    ..answerMe(talk)
    ..ws.addServerEvent(GameEvents.ownView(talk))
    ..ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
}

void main() {
  for (final (screen, sample, card, up) in [
    ('04', 'me_look_stage', find.byType(FaceDownCard), () => _faceUp),
    (
      '06',
      'me_choose_prompt_werewolf_pack',
      find.byType(OwnNightCard),
      () => _faceUp,
    ),
    ('08', 'me_talk_results_seen', find.byType(SealedNote), () => _nightUp),
  ]) {
    Future<(ShellSetup, Offset)> opened(WidgetTester tester) async {
      final s = await _screen(tester, sample);
      final at = tester.getCenter(card);
      await pressAtLikeAFinger(tester, at);
      await _pass(tester, 600);
      expect(up(), isTrue);
      expect(_cogThere, isFalse);
      return (s, at);
    }

    Future<void> cogBack(WidgetTester tester) async {
      await _pass(tester, 600);
      expect(up(), isFalse);
      expect(_cogThere, isTrue);
    }

    testWidgets('$screen: opened by a tap, the cog is away until the next '
        'tap', (tester) async {
      final (_, at) = await opened(tester);
      await _pass(tester, 1000);
      expect(_cogThere, isFalse);
      await pressAtLikeAFinger(tester, at);
      await cogBack(tester);
    });

    testWidgets('$screen: a touch where the cog was opens no settings', (
      tester,
    ) async {
      await opened(tester);
      await pressAtLikeAFinger(tester, tester.getCenter(_cog));
      await _pass(tester, 600);
      expect(find.byType(SettingsSheet), findsNothing);
      expect(_cogThere, !up());
    });

    testWidgets('$screen: held while it is open, the cog stays away until it '
        'is let go', (tester) async {
      final (_, at) = await opened(tester);
      final finger = await tester.startGesture(at);
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        // 08 covers at the touch itself, and the hold shows it again.
        expect(_cogThere && up(), isFalse);
      }
      expect(up(), isTrue);
      await finger.up();
      await cogBack(tester);
    });

    testWidgets('$screen: a slow tap, held first and then open, keeps the cog '
        'away', (tester) async {
      await _screen(tester, sample);
      final at = tester.getCenter(card);
      final finger = await tester.startGesture(at);
      for (var i = 0; i < 25; i++) {
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(up(), isTrue);
      await finger.up(timeStamp: const Duration(milliseconds: 200));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(up(), isTrue);
        expect(_cogThere, isFalse);
      }
      await pressAtLikeAFinger(tester, at);
      await cogBack(tester);
    });

    testWidgets('$screen: it covers by itself and the cog is back', (
      tester,
    ) async {
      await opened(tester);
      for (var i = 0; i < 400 && up(); i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await cogBack(tester);
    });

    testWidgets('$screen: the app leaves the front with it open: the cog is '
        'back', (tester) async {
      await opened(tester);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
        await tester.pump();
      }
      await cogBack(tester);
    });
  }

  for (final late in [0, 100, 250]) {
    testWidgets('04: $late ms after the card covered itself a tap where the '
        'cog was opens nothing, as on the button beside it', (tester) async {
      await _screen(tester, 'me_look_stage');
      await pressLikeAFinger(tester, find.byType(FaceDownCard));
      await _pass(tester, 600);
      expect(_faceUp, isTrue);
      for (var i = 0; i < 4000 && _faceUp; i++) {
        await tester.pump(const Duration(milliseconds: 10));
        expect(_cogThere, isFalse);
      }
      expect(_faceUp, isFalse);
      await tester.pump(Duration(milliseconds: late));
      expect(_cogThere, isFalse);
      expect(find.byType(PrimaryButton).hitTestable(), findsNothing);
      await pressAtLikeAFinger(tester, tester.getCenter(_cog));
      await _pass(tester, 600);
      expect(find.byType(SettingsSheet), findsNothing);
      expect(_cogThere, isTrue);
      expect(find.byType(PrimaryButton).hitTestable(), findsOneWidget);
    });
  }

  testWidgets('a card taken off the screen while it is up leaves the cog', (
    tester,
  ) async {
    final s = await _screen(tester, 'me_look_stage');
    await pressLikeAFinger(tester, find.byType(FaceDownCard));
    await _pass(tester, 600);
    expect(_cogThere, isFalse);
    final board = recordedMe('me_choose_prompt_seer');
    s
      ..answerMe(board)
      ..ws.addServerEvent(GameEvents.ownView(board));
    await s.settle(tester);
    await _pass(tester, 1000);
    expect(_faceUp, isFalse);
    expect(_cogThere, isTrue);
  });

  testWidgets('the night\'s card over the morning: the cog is away from the '
      'board on, with no moment between, and back once it is in', (
    tester,
  ) async {
    final s = await _screen(tester, 'me_choose_prompt_seer');
    s.answerPost('/action/', 'game/choose_submitted_seer');
    await pressLikeAFinger(tester, find.text('Cleo').last);
    await tester.pump();
    await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
    await _pass(tester, 600);
    expect(_faceUp, isTrue);
    expect(_cogThere, isFalse);

    _dawn(s);
    final over = find.descendant(
      of: find.byType(CustomSingleChildLayout),
      matching: _face,
    );
    var seen = 0;
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      if (over.evaluate().isNotEmpty) seen++;
      expect(_faceUp, isTrue);
      expect(_cogThere, isFalse, reason: 'frame $i');
    }
    expect(seen, greaterThan(0));

    for (var i = 0; i < 20 && _faceUp; i++) {
      await pressLikeAFinger(tester, over);
      await _pass(tester, 600);
    }
    await _pass(tester, NightCardOver.goesIn.inMilliseconds);
    expect(_faceUp, isFalse);
    expect(_cogThere, isTrue);
  });

  testWidgets('the night\'s card over the morning goes into the envelope by '
      'itself and the cog is back', (tester) async {
    final s = await _screen(tester, 'me_choose_prompt_seer');
    s.answerPost('/action/', 'game/choose_submitted_seer');
    await pressLikeAFinger(tester, find.text('Cleo').last);
    await tester.pump();
    await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
    await _pass(tester, 300);
    _dawn(s);
    await _pass(tester, 1500);
    expect(_faceUp, isTrue);
    expect(_cogThere, isFalse);
    for (var i = 0; i < 400 && _faceUp; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await _pass(tester, 600);
    expect(_faceUp, isFalse);
    expect(_cogThere, isTrue);
    expect(find.text(TalkCopy.myNight), findsWidgets);
  });

  testWidgets('a night\'s card that opens only in the morning lies clear of '
      'the cog, and the cog stays', (tester) async {
    final s = await _screen(tester, 'me_choose_prompt_seer');
    _dawn(s);
    final over = find.descendant(
      of: find.byType(CustomSingleChildLayout),
      matching: _face,
    );
    var seen = 0;
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(_cogThere, isTrue, reason: 'frame $i');
      if (over.evaluate().isEmpty) continue;
      seen++;
      expect(
        tester
            .getRect(over)
            .overlaps(tester.getRect(find.byType(SettingsOpener))),
        isFalse,
        reason: 'frame $i',
      );
    }
    expect(seen, greaterThan(0));
  });
}
