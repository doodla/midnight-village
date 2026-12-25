import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/night_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/role_sheet_body.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/shell_setup.dart';

// "Chosen" gives its place to "Ready to vote" as the morning comes, the
// night's card open over the talk: a finger already on its way to "Chosen"
// presses nothing and leaves the card (`FootGuard`, `NightCardOver`).

const _ms = Duration(milliseconds: 1);

Finder get _card => find.byType(HeldFace);
Finder get _ready => find.descendant(
  of: find.byType(TalkScreen),
  matching: find.byType(PrimaryButton),
);

/// The Seer has chosen, her card is open, and [read] later the night ends:
/// the talk's first picture, and where "Chosen" was.
Future<(ShellSetup, Offset)> _morning(
  WidgetTester tester, {
  required Duration read,
  required bool still,
}) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_prompt_seer'),
    learned: Cue.values.toSet(),
    disableAnimations: still,
  );
  await s.settle(tester);
  s
    ..answerPost('/action/', 'game/choose_submitted_seer')
    ..answerPost('/night-results/seen/', 'game/night_results_seen')
    ..answerPost('/ready/', 'game/ready_talk');
  await pressLikeAFinger(tester, find.text('Cleo').last);
  await tester.pump();
  final choose = tester.getCenter(find.byType(PrimaryButton).last);
  await pressAtLikeAFinger(tester, choose);
  for (var i = 0; i < 40 && _card.evaluate().isEmpty; i++) {
    await tester.pump(_ms * 10);
  }
  expect(_card, findsOneWidget);
  await tester.pump(read);
  s
    ..answerMe(recordedMe('me_discussion_choose_seer'))
    ..resume();
  for (var i = 0; i < 60 && find.byType(TalkScreen).evaluate().isEmpty; i++) {
    await tester.pump(_ms * 5);
  }
  expect(find.byType(TalkScreen), findsOneWidget);
  // The first picture that shows any of it.
  await tester.pump(fingerFrame);
  return (s, choose);
}

/// The talk alone: no card, no role's sheet over it, and nobody is ready.
void _nothingOpened(ShellSetup s) {
  expect(_card, findsNothing);
  expect(find.byType(RoleSheetBody), findsNothing);
  expect(s.posts('/ready/'), 0);
}

/// Over the whole of where the card lay.
final _spots = [
  for (final dy in [0.05, 0.3, 0.5, 0.7, 0.95])
    for (final dx in [0.1, 0.5, 0.9]) (dx, dy),
];

/// The card is up, and lies where it [lay].
bool _lies(Rect lay) =>
    _card.evaluate().isNotEmpty &&
    (_card.evaluate().last.renderObject! as RenderBox).localToGlobal(
          Offset.zero,
        ) ==
        lay.topLeft;

void main() {
  for (final still in [false, true]) {
    for (final again in [80, 160, 250, 400]) {
      testWidgets('who chooses last taps "See Cleo" twice, $again ms apart: '
          'nobody is ready${still ? ', reduce motion' : ''}', (tester) async {
        final s = await ShellSetup.pump(
          tester,
          recordedMe('me_choose_prompt_seer'),
          learned: Cue.values.toSet(),
          disableAnimations: still,
        );
        await s.settle(tester);
        final talk = recordedMe('me_discussion_choose_seer');
        s
          ..answerPost('/action/', 'game/choose_submitted_seer')
          ..answerPost('/night-results/seen/', 'game/night_results_seen')
          ..answerPost('/ready/', 'game/ready_talk');
        await pressLikeAFinger(tester, find.text('Cleo').last);
        await tester.pump();
        final spot = tester.getCenter(find.byType(PrimaryButton).last);
        await pressAtLikeAFinger(tester, spot);
        s
          ..answerMe(talk)
          ..ws.addServerEvent(GameEvents.ownView(talk))
          ..ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
        for (var t = 0; t < again; t += 10) {
          await tester.pump(_ms * 10);
        }
        expect(find.byType(TalkScreen), findsOneWidget);
        await pressAtLikeAFinger(tester, spot);
        await tester.pump(_ms * 100);
        expect(s.posts('/ready/'), 0);
        expect(_card, findsOneWidget);
        await tester.pump(const Duration(seconds: 20));
        await s.close(tester);
      });
    }
  }

  for (final still in [false, true]) {
    for (final read in [_ms * 700, _ms * 5000]) {
      final how =
          ', ${read.inMilliseconds} ms after the card opened'
          '${still ? ', reduce motion' : ''}';

      for (final after in [0, 100, 300, 480]) {
        testWidgets('a tap on "Chosen" $after ms too late is nobody\'s$how', (
          tester,
        ) async {
          final (s, spot) = await _morning(tester, read: read, still: still);
          await tester.pump(_ms * after);
          await pressAtLikeAFinger(tester, spot);
          await tester.pump(_ms * 100);
          expect(s.posts('/ready/'), 0);
          expect(tester.widget<PrimaryButton>(_ready).phase, ButtonPhase.ready);
          expect(_card, findsOneWidget, reason: 'still to be read');
          await s.close(tester);
        });
      }

      testWidgets('half a second on, the spot is Ready to vote$how', (
        tester,
      ) async {
        final (s, spot) = await _morning(tester, read: read, still: still);
        await tester.pump(_ms * 500);
        await pressAtLikeAFinger(tester, spot);
        await tester.pump(_ms * 100);
        expect(s.posts('/ready/'), 1);
        expect(find.byType(NightBoard), findsNothing);
        expect(_card, findsOneWidget, reason: 'Ready does not put it away');
        await s.close(tester);
      });
    }

    final how = still ? ', reduce motion' : '';
    for (final late in [0, 100, 300]) {
      testWidgets('a tap on the card $late ms after it put itself away does '
          'nothing$how', (tester) async {
        final (s, _) = await _morning(tester, read: _ms * 700, still: still);
        final spot = tester.getCenter(_card.last);
        for (var i = 0; i < 3000 && _card.evaluate().isNotEmpty; i++) {
          await tester.pump(_ms * 10);
        }
        expect(_card, findsNothing);
        await tester.pump(_ms * late);
        await pressAtLikeAFinger(tester, spot);
        await tester.pump(_ms * 400);
        _nothingOpened(s);
        await s.close(tester);
      });
    }

    for (final late in [0, 100, 200, 300]) {
      testWidgets('nothing under the card takes a tap $late ms after it began '
          'to go$how', (tester) async {
        for (final (dx, dy) in _spots) {
          final (s, _) = await _morning(tester, read: _ms * 700, still: still);
          final lay = tester.getRect(_card.last);
          for (var i = 0; i < 3000 && _lies(lay); i++) {
            await tester.pump(_ms * 10);
          }
          await tester.pump(_ms * late);
          await pressAtLikeAFinger(
            tester,
            lay.topLeft + Offset(lay.width * dx, lay.height * dy),
          );
          await tester.pump(_ms * 600);
          expect(_card, findsNothing, reason: 'at $dx, $dy');
          _nothingOpened(s);
          await s.close(tester);
        }
      });
    }

    testWidgets('a double tap on the card puts it away, and no more$how', (
      tester,
    ) async {
      final (s, _) = await _morning(tester, read: _ms * 700, still: still);
      final listens = Motion.dawn + NightCardOver.firstMoment;
      for (var i = 0; i <= listens.inMilliseconds ~/ 16 + 6; i++) {
        await tester.pump(_ms * 16);
      }
      final spot = tester.getCenter(_card.last);
      await pressAtLikeAFinger(tester, spot);
      await tester.pump(_ms * 60);
      await pressAtLikeAFinger(tester, spot);
      await tester.pump(_ms * 900);
      _nothingOpened(s);
      await s.close(tester);
    });
  }
}
