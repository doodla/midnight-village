import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/mock_http_client.dart' show HeldReplies;
import '../../../helpers/screen_sweep.dart' show sizeLabel;
import '../../../helpers/sheet/became_samples.dart';
import '../../../helpers/shell_setup.dart';

/// The Doppelganger's look comes back: the role she is now opens on the
/// board by itself, once, whichever way the news reaches her phone.

const _look = 'me_choose_prompt_doppelganger_look';
const _followUp = 'me_choose_doppelganger_followup';
const _windowTwo = 'me_window_2_doppelganger_acted';

Finder get _held => find.byType(HeldFace);

Finder get _youAreNow =>
    find.descendant(of: _held, matching: find.text(NightCopy.youAreNow));

NightBoard _board(WidgetTester tester) =>
    tester.widget<NightBoard>(find.byType(NightBoard));

Future<ShellSetup> _at(
  WidgetTester tester,
  Map<String, dynamic> me, {
  DateTime? clock,
}) async {
  final s = await ShellSetup.pump(
    tester,
    me,
    learned: Cue.values.toSet(),
    clock: clock,
  );
  await s.settle(tester);
  return s;
}

/// Her board with the look sent, its answer held, and time to read it.
Future<(ShellSetup, HeldReplies)> _looked(WidgetTester tester) async {
  final s = await _at(
    tester,
    roomToRead(recordedMe(_look)),
    clock: herEnd.subtract(herWindow),
  );
  s.answerPost('/action/', 'game/choose_submitted_doppelganger_look');
  final held = s.http.hold(
    method: 'POST',
    path: '/onuw/games/${s.gameId}/action/',
  );
  await pressLikeAFinger(tester, find.text('Ben').last);
  await tester.pump();
  await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
  await tester.pump();
  return (s, held);
}

void _windowTwoOpens(ShellSetup s, Map<String, dynamic> me) {
  s.answerMe(me);
  s.ws
    ..addServerEvent(ContractSamples.map('ws/game/night_window_2_doppelganger'))
    ..addServerEvent(GameEvents.ownView(me));
}

/// Window 2 with her look back and no follow-up result: a look that closed
/// window 1, or one the server made for her when the time ran out.
Map<String, dynamic> _windowTwoAfterLook() {
  final me = recordedMe(_windowTwo);
  me['night_results'] = [(me['night_results'] as List).first];
  return me;
}

Future<void> _touch(WidgetTester tester, ShellSetup s) async {
  await pressAtLikeAFinger(tester, const Offset(10, 300));
  await s.settle(tester);
}

void main() {
  testWidgets('the look answered: "You are now" is up over her live '
      'follow-up, whose clock still runs; a touch puts it away for good', (
    tester,
  ) async {
    final (s, held) = await _looked(tester);
    expect(_held, findsNothing);
    s.answerMe(roomToRead(recordedMe(_followUp)));
    held.releaseAll();
    await s.settle(tester);
    expect(_youAreNow, findsOneWidget);
    expect(_board(tester).prompt.turn, 1, reason: 'her follow-up is armed');
    expect(_board(tester).countdown?.secondsNow, isNot(0));

    await _touch(tester, s);
    expect(_held, findsNothing);
    expect(s.posts('/action/'), 1, reason: 'the touch chose nothing');
    await tester.pump(const Duration(seconds: 3));
    await s.settle(tester);
    expect(_held, findsNothing);
    await s.close(tester);
  });

  testWidgets('her look and her follow-up came in one: her two center cards '
      'still open by themselves', (tester) async {
    final (s, held) = await _looked(tester);
    s.answerMe(recordedMe(_followUp));
    held.releaseAll();
    await s.settle(tester);
    await _touch(tester, s);
    expect(_held, findsNothing);

    await pressLikeAFinger(tester, find.text(NightCopy.left).last);
    await tester.pump();
    await pressLikeAFinger(tester, find.text(NightCopy.middle).last);
    await s.settle(tester);
    _windowTwoOpens(s, recordedMe(_windowTwo));
    await s.settle(tester);
    expect(_held, findsOneWidget);
    await s.close(tester);
  });

  testWidgets('a reconnect reads her view before the answer comes: it opens '
      'once and stays', (tester) async {
    final (s, held) = await _looked(tester);
    s
      ..answerMe(roomToRead(recordedMe(_followUp)))
      ..socket(connected: false)
      ..socket(connected: true);
    await s.settle(tester);
    expect(_youAreNow, findsOneWidget);
    held.releaseAll();
    await s.settle(tester);
    expect(_youAreNow, findsOneWidget);
    await _touch(tester, s);
    expect(_held, findsNothing);
    await s.close(tester);
  });

  for (final chose in [true, false]) {
    testWidgets(
      '${chose ? 'a look that closes the window' : 'the time ran '
                'out and the server looked for her'}: it opens over window 2 and '
      'stays until her touch, then does not open it again',
      (tester) async {
        final ShellSetup s;
        if (chose) {
          final (looked, held) = await _looked(tester);
          s = looked;
          _windowTwoOpens(s, _windowTwoAfterLook());
          held.releaseAll();
        } else {
          s = await _at(tester, recordedMe(_look));
          _windowTwoOpens(s, _windowTwoAfterLook());
        }
        await s.settle(tester);
        await tester.pump(const Duration(seconds: 3));
        await s.settle(tester);
        expect(_youAreNow, findsOneWidget);
        await _touch(tester, s);
        expect(_board(tester).prompt.window, 2);
        expect(_held, findsNothing);
        await tester.pump(const Duration(seconds: 3));
        await s.settle(tester);
        expect(_held, findsNothing);
        await s.close(tester);
      },
    );
  }

  testWidgets('her new card never asks again for the look she made: the '
      'answer comes before the prompt that follows it', (tester) async {
    void asksNothing(String when) {
      expect(_youAreNow, findsOneWidget, reason: when);
      expect(
        find.descendant(
          of: _held,
          matching: find.text(RoleCopy.doppelgangerNight),
        ),
        findsNothing,
        reason: when,
      );
    }

    final (s, held) = await _looked(tester);
    final lookKind = _board(tester).prompt.kind;
    s.answerMe(roomToRead(recordedMe(_followUp)));
    final me = s.http.hold(method: 'GET', path: '/onuw/games/${s.gameId}/me/');
    held.releaseAll();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(_board(tester).prompt.kind, lookKind);
    asksNothing('the answer in, her next view not yet');
    me.releaseAll();
    await s.settle(tester);
    expect(
      find.descendant(of: _held, matching: find.text(RoleCopy.seerNight)),
      findsOneWidget,
      reason: 'her own turn leads once it is there',
    );
    await s.close(tester);

    for (final role in copiedNights.keys) {
      final (s, held) = await _looked(tester);
      _windowTwoOpens(s, afterLook(role, window: 2));
      held.releaseAll();
      await s.settle(tester);
      asksNothing('${role.name}, the window closed on her look');
      await s.close(tester);
    }
  });

  for (final screen in const [Size(412, 844), Size(360, 640)]) {
    testWidgets('on a ${sizeLabel(screen)} phone her card never covers the '
        'clock, whatever she copied: up by itself or held', (tester) async {
      tester.view.physicalSize = screen;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      void clear(String when) {
        expect(_held, findsOneWidget, reason: when);
        expect(
          tester.getRect(_held).top,
          greaterThanOrEqualTo(tester.getRect(find.byType(ClockBanner)).bottom),
          reason: when,
        );
      }

      for (final role in copiedNights.keys) {
        final (s, answer) = await _looked(tester);
        s.answerMe(roomToRead(lookAnswered(role)));
        answer.releaseAll();
        await s.settle(tester);
        clear('${role.name}, up by itself');
        await s.close(tester);

        // The Insomniac's result is the talk's: no board ever holds it.
        if (role == RoleId.insomniac) continue;
        final held = await _at(tester, nightOver(role));
        final finger = await tester.startGesture(
          tester.getCenter(
            find.ancestor(
              of: find.text(NightCopy.you),
              matching: find.byType(FaceDownCard),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        clear('${role.name}, held');
        await finger.up();
        await held.close(tester);
      }
    });
  }

  for (final name in [_followUp, _windowTwo]) {
    testWidgets('a phone that comes back at $name does not open it', (
      tester,
    ) async {
      final s = await _at(tester, recordedMe(name));
      await tester.pump(const Duration(seconds: 3));
      await s.settle(tester);
      expect(_held, findsNothing);
      await s.close(tester);
    });
  }
}
