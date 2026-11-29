// The talk opens with My night sealed, for every role (owner, 29 November
// 2026: "Hide it until I hold"): from the dawn's first frame to rest, nobody
// beside the phone can read its night from it. Held, it shows; let go, it
// hides; the first hold is the ack. Nothing on it at rest tells a role that
// woke from one that slept: the seal stirs for the unlearned hold alone.

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_story_view.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/fit_line.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/skin/skin.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/game_events.dart';
import '../../../helpers/same_for_every_role.dart';
import '../../../helpers/shell_setup.dart';

/// Every recorded `/me/` of the talk as a night ends: one per role and
/// night the server records.
final _talks = recordedRoles('me_discussion_');

/// A role the server gives no night results: it slept.
const _slept = 'me_discussion_choose_villager';

void _answerAck(ShellSetup s) =>
    s.answerPost('/night-results/seen/', 'game/night_results_seen');

void _expectSealed(String why) {
  expect(find.byType(NightStoryView), findsNothing, reason: why);
  expect(find.byType(MyNightPanel), findsNothing, reason: why);
}

/// 08 before a hold, under each recorded night against a role that slept:
/// the same in every frame (owner, 29 November 2026: "Hide it until I hold").
final _sealed = SameForEveryRole(
  what: '08 before a hold',
  under: TalkView,
  baseline: _slept,
  fix:
      'the opening may read learned cues only, never the report or the ack '
      'count',
  allowed: const {
    'the square': Allowed(
      SquareBoard,
      'the seats and the deck are the table\'s own (the samples come from '
      'tables of different sizes), the same on every phone at one table',
    ),
    'the clock': Allowed(
      ClockBanner,
      'the table\'s deadline, the same on every phone at one table',
    ),
  },
  volatile: {
    'their sigil': Volatile(
      'the player\'s own token in the seal: whose phone it is, which the '
      'table knows, not what their night was',
      read: () {
        final at = find.byType(TalkView).evaluate().firstOrNull;
        final me = (at?.widget as TalkView?)?.me;
        final token = me?.seats
            .where((s) => s.id == me.playerId)
            .firstOrNull
            ?.token;
        return token == null ? null : at!.skin.art.token(token).path;
      },
    ),
    'd of n': Volatile(
      'how many are ready (CommonCopy.progress): the table\'s size, not the '
      'night',
      read: () => find
          .descendant(
            of: find.byType(TalkView),
            matching: find.byType(PrimaryButton),
          )
          .evaluate()
          .map((e) => (e.widget as PrimaryButton).detail)
          .firstOrNull,
      drawnBy: (w, words) => w is FitWords && w.text == words,
    ),
  },
);

/// [name]'s talk on a phone that has [learned], from its first frame.
PumpRole _talk(Set<Cue> learned) => (tester, name) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe(name),
    learned: learned,
    before: _answerAck,
  );
  return () => s.close(tester);
};

/// Every frame from now until [length] has gone by, sealed.
Future<void> _sealedThrough(WidgetTester tester, Duration length) async {
  const frame = Duration(milliseconds: 16);
  for (var t = Duration.zero; t < length; t += frame) {
    await tester.pump(frame);
    _sealedNow(t);
  }
}

void _sealedNow(Duration t) {
  if (find.byType(TalkView).evaluate().isNotEmpty) _expectSealed('at $t');
}

void main() {
  test('every role has a recorded talk', () {
    expect(_talks.length, greaterThan(20));
    expect(_talks, contains(_slept));
  });

  for (final name in _talks) {
    testWidgets('$name: sealed from the first frame and at rest; held it '
        'shows and acknowledges; let go it hides', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe(name),
        learned: Cue.values.toSet(),
        before: _answerAck,
      );
      _expectSealed('the first frame');
      await _sealedThrough(tester, SealedNote.stirTime + Motion.scene);
      await s.settle(tester);
      _expectSealed('at rest');
      expect(find.byType(SealedNote), findsOneWidget);
      expect(s.posts('/night-results/seen/'), 0, reason: 'nothing seen yet');

      final finger = await holdDown(tester, find.byType(SealedNote));
      expect(find.byType(NightStoryView), findsOneWidget, reason: 'held');
      await finger.up();
      await tester.pump();
      _expectSealed('let go');
      await s.settle(tester);
      expect(s.posts('/night-results/seen/'), 1, reason: 'the first hold');
      await s.close(tester);
    });
  }

  for (final (cues, learned) in [
    ('learned', Cue.values.toSet()),
    ('not learned', <Cue>{}),
  ]) {
    sameForEveryRole(
      _sealed,
      label: ', the hold $cues',
      roles: _talks,
      pump: _talk(learned),
      through: SealedNote.stirTime + Motion.scene,
      everyFrame: _sealedNow,
    );
  }

  const seer = 'me_discussion_choose_seer';
  sameForEveryRole(
    _sealed,
    label: ', the dawn from the night board',
    roles: const [seer],
    pump: (tester, talk) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe(
          talk == seer ? 'me_choose_chosen' : 'me_choose_prompt_villager',
        ),
        learned: Cue.values.toSet(),
        before: _answerAck,
      );
      await s.settle(tester);
      s.answerMe(recordedMe(talk));
      s.ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
      return () async {
        await s.settle(tester);
        expect(find.byType(TalkScreen), findsOneWidget);
        _expectSealed('at rest');
        expect(s.posts('/night-results/seen/'), 0);
        await s.close(tester);
      };
    },
    through: Motion.scene * 2 + SealedNote.stirTime,
    everyFrame: _sealedNow,
  );
}
