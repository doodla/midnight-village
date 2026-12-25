import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/sounds.dart';
import 'package:midnight_village/design_system/primitives/deck_pile.dart';
import 'package:midnight_village/design_system/primitives/hold_press.dart';
import 'package:midnight_village/design_system/primitives/night_rail.dart';
import 'package:midnight_village/design_system/primitives/role_sheet_body.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/primitives/sound_board.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';

import '../../../core/audio/fake_audio_backend.dart';
import '../../../helpers/shell_setup.dart';

const _ms = Duration(milliseconds: 1);

Future<ShellSetup> _atTalk(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_talk_ready'),
    learned: Cue.values.toSet(),
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  for (var i = 0; i < 40; i++) {
    await tester.pump(_ms * 50);
  }
  expect(find.byType(TalkScreen), findsOneWidget);
  return s;
}

/// The vote comes with [finger] down: [closed] in every frame of the change
/// and after it, then with the finger lifted.
Future<void> _through(
  WidgetTester tester,
  ShellSetup s,
  TestGesture finger,
  void Function() closed,
) async {
  s
    ..answerMe(recordedMe('me_voting_unpicked'))
    ..resume();
  for (var i = 0; i < 40 && !tester.any(find.byType(VoteScreen)); i++) {
    await tester.pump(_ms * 5);
  }
  expect(find.byType(VoteScreen), findsOneWidget);
  expect(find.byType(TalkScreen), findsOneWidget, reason: 'going');
  for (var ms = 0; ms < 2400; ms += 16) {
    closed();
    await tester.pump(_ms * 16);
  }
  expect(find.byType(TalkScreen), findsNothing);
  await finger.up();
  for (var i = 0; i < 20; i++) {
    await tester.pump(_ms * 20);
    closed();
  }
  expect(s.posts('/vote/'), 0);
  expect(s.posts('/ready/'), 0);
  expect(tester.takeException(), isNull);
}

void main() {
  group('what a finger holds in the talk as the vote comes', () {
    testWidgets('My night open: closed from the first frame, and stays '
        'closed', (tester) async {
      final s = await _atTalk(tester);
      final finger = await tester.startGesture(
        tester.getCenter(find.byType(SealedNote)),
      );
      await tester.pump(_ms * 200);
      await tester.pump();
      expect(find.byType(MyNightPanel), findsOneWidget);
      await _through(tester, s, finger, () {
        expect(find.byType(MyNightPanel), findsNothing);
        for (final rail in tester.widgetList<NightRail>(
          find.byType(NightRail),
        )) {
          expect(rail.you, isNull);
        }
      });
      await s.close(tester);
    });

    testWidgets('My night pressed, not yet open: never opens', (tester) async {
      final s = await _atTalk(tester);
      final finger = await tester.startGesture(
        tester.getCenter(find.byType(SealedNote)),
      );
      await tester.pump(_ms * 60);
      expect(find.byType(MyNightPanel), findsNothing);
      await _through(tester, s, finger, () {
        expect(find.byType(MyNightPanel), findsNothing);
        for (final hold in tester.widgetList<HoldPress>(
          find.byType(HoldPress),
        )) {
          expect(hold.held, isFalse, reason: 'the hold itself is refused');
        }
      });
      await s.close(tester);
    });

    testWidgets('a card held: no role comes up over the vote', (tester) async {
      final s = await _atTalk(tester);
      final finger = await tester.startGesture(
        tester.getCenter(find.byType(DeckPile).first),
      );
      await tester.pump(_ms * 60);
      await _through(
        tester,
        s,
        finger,
        () => expect(find.byType(RoleSheetBody), findsNothing),
      );
      await s.close(tester);
    });

    testWidgets('the horn pressed: its strip does not open over the vote', (
      tester,
    ) async {
      Sounds.reset();
      addTearDown(Sounds.reset);
      await Sounds.startWith(
        Sounds.catalogue,
        () => FakeAudioBackend()..resumeNeedsGesture = false,
        watchLifecycle: false,
      );
      final s = await _atTalk(tester);
      final finger = await tester.startGesture(
        tester.getCenter(find.byType(SoundHorn)),
      );
      await tester.pump(_ms * 60);
      s
        ..answerMe(recordedMe('me_voting_unpicked'))
        ..resume();
      for (var i = 0; i < 40 && !tester.any(find.byType(VoteScreen)); i++) {
        await tester.pump(_ms * 5);
      }
      expect(find.byType(TalkScreen), findsOneWidget, reason: 'going');
      await finger.up();
      for (var ms = 0; ms < 2400; ms += 16) {
        await tester.pump(_ms * 16);
        expect(find.byType(SoundKey), findsNothing);
      }
      await s.close(tester);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
