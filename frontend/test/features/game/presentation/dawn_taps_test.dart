import 'package:flutter/rendering.dart';
import 'package:midnight_village/design_system/primitives/waiting_sign.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/deck_pile.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/hanging_lantern.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/role_sheet_body.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/said.dart';
import '../../../helpers/shell_setup.dart';

// No touch on the talk is lost to the dawn, and none answers later than on
// main (#273's review): every control of the talk's board answers the first
// touch on it, whenever the talk's own `/me/` comes (with the table's word,
// or later) and with reduce motion. A touch on a part that has not stood
// ends the dawn at once and is that control's press. Main answered Ready
// 311 ms, "My night" 197, a name tag 108 and a deck pile 49 ms after the
// table's word (the review at 310501a7b). Ready alone takes none in the first
// half second (`FootGuard`): it stands where the night's button was.

const _ms = Duration(milliseconds: 1);

/// One control of the talk's board: where it is, and whether the touch
/// that reached it did what it does.
typedef _Control = ({
  String name,
  Finder Function() find,
  Future<bool> Function(WidgetTester tester, ShellSetup s, Offset at) press,
});

Finder _inTalk(Finder found) =>
    find.descendant(of: find.byType(TalkScreen), matching: found).first;

final _controls = <_Control>[
  (
    name: 'Ready',
    find: () => _inTalk(find.byType(PrimaryButton)),
    press: (tester, s, at) async {
      await pressAtLikeAFinger(tester, at);
      await tester.pump(_ms * 20);
      return s.posts('/ready/') == 1;
    },
  ),
  (
    name: 'My night',
    find: () => _inTalk(find.byType(SealedNote)),
    press: (tester, s, at) async {
      final finger = await tester.startGesture(at);
      for (var i = 0; i < 20; i++) {
        tester.binding.scheduleFrame();
        await tester.pump(fingerFrame);
      }
      final shown = find.byType(MyNightPanel).evaluate().isNotEmpty;
      await finger.up();
      await tester.pump(fingerFrame);
      return shown;
    },
  ),
  (
    name: 'a name tag',
    find: () => _inTalk(find.byType(NameTag)),
    press: (tester, s, at) async {
      await pressAtLikeAFinger(tester, at);
      return true;
    },
  ),
  (
    name: 'a deck pile',
    find: () => _inTalk(find.byType(DeckPile)),
    press: (tester, s, at) async {
      await pressAtLikeAFinger(tester, at);
      for (var i = 0; i < 20; i++) {
        await tester.pump(fingerFrame);
      }
      return find.byType(RoleSheetBody).evaluate().isNotEmpty;
    },
  ),
];

/// Whether a touch at [at] now reaches [found]'s own box.
bool _reaches(WidgetTester tester, Finder found, Offset at) {
  final box = tester.renderObject<RenderBox>(found);
  final hit = HitTestResult();
  tester.binding.hitTestInView(hit, at, tester.view.viewId);
  return hit.path.any((entry) => entry.target == box);
}

/// A Seer who chose nothing; with reduce motion ([still]) a sleeper, since
/// the Seer's night card stands over the talk from its first frame there
/// (its own touches: night_result_at_dawn_test.dart).
Future<ShellSetup> _atNight(WidgetTester tester, {bool still = false}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_prompt_${still ? 'villager' : 'seer'}'),
    learned: const {Cue.hold, Cue.myNight},
    disableAnimations: still,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  expect(find.byType(NightBoard), findsOneWidget);
  return s;
}

/// The table's word that the night is over, the talk's `/me/` coming
/// [late] after it (held until then): pumps to the frame that starts the
/// dawn and returns the ms from then to the talk's data being drawn.
Future<int> _dawn(
  WidgetTester tester,
  ShellSetup s, {
  required Duration late,
  bool still = false,
}) async {
  final held = late > Duration.zero
      ? s.http.hold(method: 'GET', path: '/onuw/games/${s.gameId}/me/')
      : null;
  s
    ..answerPost('/ready/', 'game/ready_talk')
    ..answerMe(
      recordedMe('me_discussion_choose_${still ? 'villager' : 'seer'}'),
    )
    ..resume();
  final first = held == null ? find.byType(TalkScreen) : find.byType(TalkWait);
  for (var i = 0; i < 40 && first.evaluate().isEmpty; i++) {
    await tester.pump(_ms * 5);
  }
  expect(first, findsOneWidget);
  await tester.pump();
  if (held == null) return 0;
  await tester.pump(late);
  held.releaseAll();
  var ms = late.inMilliseconds;
  while (find.byType(TalkScreen).evaluate().isEmpty) {
    await tester.pump(_ms);
    ms++;
    expect(ms, lessThan(late.inMilliseconds + 200), reason: 'the talk comes');
  }
  return ms;
}

void main() {
  final paths = [
    (name: 'the talk with the table\'s word', late: 0, still: false),
    for (final late in [201, 401, 701])
      (
        name: 'the talk $late ms after the table\'s word',
        late: late,
        still: false,
      ),
    (name: 'reduce motion', late: 0, still: true),
  ];
  for (final control in _controls) {
    for (final path in paths) {
      for (final wait in [0, 20, 100, 200, 300, 500]) {
        if (control.name == 'Ready' &&
            path.late + wait < Motion.footWakes.inMilliseconds) {
          testWidgets('Ready, ${path.name}: a touch ${wait}ms after it is '
              'there was the night\'s, and does nothing', (tester) async {
            final s = await _atNight(tester, still: path.still);
            await _dawn(tester, s, late: _ms * path.late);
            await tester.pump(_ms * wait);
            final found = control.find();
            final at = tester.getCenter(found);
            expect(_reaches(tester, found, at), isFalse);
            expect(await control.press(tester, s, at), isFalse);
            expect(
              find.byType(SkyStage),
              path.still ? findsNothing : findsOneWidget,
              reason: 'the dawn goes on',
            );
            await s.close(tester);
          });
          continue;
        }
        testWidgets('${control.name}, ${path.name}: a touch ${wait}ms after '
            'it is there answers at once', (tester) async {
          final s = await _atNight(tester, still: path.still);
          final arrived = await _dawn(
            tester,
            s,
            late: _ms * path.late,
            still: path.still,
          );
          await tester.pump(_ms * wait);
          final found = control.find();
          final at = tester.getCenter(found);
          expect(
            _reaches(tester, found, at),
            isTrue,
            reason:
                '${control.name} takes a touch ${arrived + wait} ms after '
                'the table\'s word',
          );
          expect(await control.press(tester, s, at), isTrue);
          expect(find.byType(SkyStage), findsNothing, reason: 'the dawn ended');
          expect(find.byType(NightBoard), findsNothing);
          await s.close(tester);
        });
      }
    }
  }

  testWidgets('with reduce motion the dawn is a cut: the talk alone from its '
      'first frame', (tester) async {
    final s = await _atNight(tester, still: true);
    await _dawn(tester, s, late: Duration.zero, still: true);
    expect(find.byType(NightBoard), findsNothing);
    expect(find.byType(SkyStage), findsNothing);
    expect(find.byType(TalkScreen), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('the talk\'s /me/ failing: the dawn lands on the talk\'s own '
      'waiting frame, its wait drawn whole, the lantern out, as on main', (
    tester,
  ) async {
    final s = await _atNight(tester);
    s
      ..answerMe(recordedMe('me_discussion_choose_seer'))
      ..failMe()
      ..resume();
    for (var i = 0; i < 40 && find.byType(TalkWait).evaluate().isEmpty; i++) {
      await tester.pump(_ms * 5);
    }
    await tester.pump();
    var at = Duration.zero;
    for (final check in [
      Motion.dawn + _ms * 100,
      Motion.dawn + _ms * 1500,
      Motion.dawn + _ms * 6500,
    ]) {
      await tester.pump(check - at);
      at = check;
      expect(find.byType(SkyStage), findsNothing, reason: 'landed by $check');
      _whole(tester, find.byType(Waiting), '$check');
    }
    _whole(tester, find.byType(HangingLantern), 'the end');
    expect(said(BannerCopy.offline), findsOneWidget);
    await s.close(tester);
  });
}

/// [found], inside the talk's waiting frame, is drawn whole.
void _whole(WidgetTester tester, Finder found, String when) {
  final inWait = find.descendant(of: find.byType(TalkWait), matching: found);
  expect(inWait, findsOneWidget, reason: 'there at $when');
  final box = tester.renderObject<RenderBox>(inWait);
  RenderObject? node = box;
  while (node != null && node is! RenderPartedScreen) {
    node = node.parent;
  }
  final screen = node! as RenderPartedScreen;
  final look = screen.lookAt(
    screen.globalToLocal(box.localToGlobal(box.size.center(Offset.zero))),
  );
  expect((look.height, look.alpha), (1, 1), reason: 'whole at $when');
}
