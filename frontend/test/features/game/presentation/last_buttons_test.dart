// A press on its way to the last screen's button presses nothing that came in
// its place (`FootGuard.lastButton`): on Ready as the night began it
// ticked the centre card that lay there.

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/feel/press.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/contract/server_json.dart' show withValues;
import '../../../helpers/finger.dart';
import '../../../helpers/sheet/sheet_data.dart' show tenLong;
import '../../../helpers/shell_setup.dart';

const _ms = Duration(milliseconds: 1);

Map<String, dynamic> _night() => recordedMe('me_choose_prompt_werewolf_lone');

/// The look of the same Werewolf, the card seen: Ready is open.
Map<String, dynamic> _look() {
  final look = recordedMe('me_look_stage');
  return withValues(_night(), {
    for (final key in [
      'stage',
      'ready',
      'action_prompt',
      'current_wave',
      'progress',
      'night_results',
    ])
      key: look[key],
  });
}

typedef _Change = ({
  String name,
  Map<String, dynamic> Function() from,
  Map<String, dynamic> Function() to,
  AppScreen lands,
});

final _changes = <_Change>[
  (name: 'the look to the night', from: _look, to: _night, lands: .nightBoard),
  (
    name: 'the night to the talk',
    from: _night,
    to: () => recordedMe('me_discussion_choose_werewolf_lone'),
    lands: .talk,
  ),
  (
    name: 'the talk to the vote',
    from: () => withValues(recordedMe('me_talk_ready'), {'ready': false}),
    to: () => recordedMe('me_voting_unpicked'),
    lands: .vote,
  ),
];

Future<ShellSetup> _on(
  WidgetTester tester,
  _Change change,
  Size size, {
  required bool still,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final me = change.from();
  final s = await ShellSetup.pump(
    tester,
    me,
    learned: Cue.values.toSet(),
    disableAnimations: still,
    before: (_) => SharedPreferences.setMockInitialValues({
      '${YourCardScreen.lookedPrefix}${me['player_id']}.${me['stage']}': '1',
    }),
  );
  await s.settle(tester);
  s
    ..answerPost('/ready/', 'game/ready_look')
    ..answerNightResultsSeen();
  return s;
}

/// The table goes on by itself, [after] ms past the new screen's first frame.
Future<void> _goesOn(
  WidgetTester tester,
  ShellSetup s,
  _Change change, {
  required int after,
}) async {
  s
    ..answerMe(change.to())
    ..resume();
  for (var i = 0; i < 100 && s.screenOn(tester) != change.lands; i++) {
    await tester.pump(_ms * 5);
  }
  expect(s.screenOn(tester), change.lands);
  // The first frame that shows any of it.
  await tester.pump(fingerFrame);
  await tester.pump(_ms * after);
}

/// Whether the board has the centre card [name] picked.
bool _picked(WidgetTester tester, String name) => tester
    .widgetList<FaceDownCard>(
      find.descendant(
        of: find.byType(NightBoard),
        matching: find.byType(FaceDownCard),
      ),
    )
    .any((card) => card.selected && card.caption == name);

/// What of [parts] stands in the screen's foot now.
Finder _inFoot(Finder parts) => find
    .descendant(
      of: find.byWidgetPredicate(
        (part) => part is ChangePart && part.name == ScreenPart.foot,
      ),
      matching: parts,
    )
    .hitTestable();

/// The parts a tap on [at] would press now.
Iterable<Pressable> _under(WidgetTester tester, Offset at) {
  final hit = HitTestResult();
  tester.binding.hitTestInView(hit, at, tester.view.viewId);
  final targets = {for (final entry in hit.path) entry.target};
  return find
      .byType(Pressable)
      .hitTestable()
      .evaluate()
      .where((e) {
        var found = false;
        void look(Element e) {
          if (found) return;
          if (e.renderObject is RenderPointerListener &&
              targets.contains(e.renderObject)) {
            found = true;
          }
          if (e.widget is! Listener) e.visitChildren(look);
        }

        e.visitChildren(look);
        return found;
      })
      .map((e) => e.widget as Pressable);
}

void main() {
  for (final size in [const Size(360, 640), const Size(411, 915)]) {
    final phone = '${size.width.round()}x${size.height.round()}';
    for (final still in [false, true]) {
      final how = '$phone${still ? ', reduce motion' : ''}';

      for (final after in [0, 150, 400]) {
        testWidgets('$how: a press on Ready, $after ms after the night began, '
            'picks no centre card', (tester) async {
          final change = _changes.first;
          final s = await _on(tester, change, size, still: still);
          final ready = tester.getRect(find.byType(PrimaryButton).last);
          await _goesOn(tester, s, change, after: after);
          await pressAtLikeAFinger(tester, ready.center);
          // Still within the half second: a thumb just beside it.
          if (after < 400) {
            await pressAtLikeAFinger(
              tester,
              ready.topCenter - const Offset(0, 8),
            );
          }
          await s.settle(tester);
          for (final name in [
            NightCopy.left,
            NightCopy.middle,
            NightCopy.right,
          ]) {
            expect(_picked(tester, name), isFalse, reason: name);
          }
          await s.close(tester);
        });
      }

      testWidgets('$how: the last to press Ready presses again as the night '
          'comes: no centre card is picked', (tester) async {
        final change = _changes.first;
        final s = await _on(tester, change, size, still: still);
        final ready = tester.getRect(find.byType(PrimaryButton).last);
        await pressAtLikeAFinger(tester, ready.center);
        await tester.pump(_ms * 700);
        await _goesOn(tester, s, change, after: 150);
        await pressAtLikeAFinger(tester, ready.center);
        await s.settle(tester);
        expect(_picked(tester, NightCopy.left), isFalse);
        expect(_picked(tester, NightCopy.middle), isFalse);
        expect(_picked(tester, NightCopy.right), isFalse);
        await s.close(tester);
      });

      testWidgets('$how: half a second on, a tap on a centre card picks it', (
        tester,
      ) async {
        final change = _changes.first;
        final s = await _on(tester, change, size, still: still);
        await _goesOn(tester, s, change, after: 520);
        await pressLikeAFinger(tester, find.text(NightCopy.left).last);
        await tester.pump();
        expect(_picked(tester, NightCopy.left), isTrue);
        await s.close(tester);
      });
    }

    for (final (change, part, shows) in [
      (_changes[0], OwnNightCard, HeldFace),
      (_changes[1], SealedNote, MyNightPanel),
    ]) {
      testWidgets('$phone, ${change.name}: a hold answers at once, as the '
          'screen comes', (tester) async {
        final s = await _on(tester, change, size, still: false);
        await _goesOn(tester, s, change, after: 100);
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(part).last),
        );
        for (var i = 0; i < 40; i++) {
          await tester.pump(fingerFrame);
        }
        expect(find.byType(shows), findsOneWidget);
        await finger.up();
        await s.settle(tester);
        await s.close(tester);
      });
    }

    for (final change in _changes) {
      testWidgets('$phone, ${change.name}: nothing to tap answers where the '
          'last button was', (tester) async {
        final s = await _on(tester, change, size, still: false);
        final buttons = [
          for (final e in _inFoot(find.byType(Pressable)).evaluate())
            tester.getCenter(find.byWidget(e.widget)),
        ];
        expect(buttons, isNotEmpty);
        await _goesOn(tester, s, change, after: 200);
        final answers = [
          for (final at in buttons)
            for (final part in _under(tester, at))
              if (part.enabled && !part.holds && !part.always) '$at',
        ];
        expect(answers, isEmpty);
        await s.close(tester);
      });
    }
  }

  testWidgets('the vote of ten scrolls from its first frame', (tester) async {
    final last = _changes.last;
    final change = (
      name: last.name,
      from: () => tenLong(last.from()),
      to: () => tenLong(last.to()),
      lands: last.lands,
    );
    final s = await _on(tester, change, const Size(360, 640), still: false);
    await _goesOn(tester, s, change, after: 0);
    final list = tester
        .stateList<ScrollableState>(find.byType(Scrollable))
        .lastWhere((list) => list.position.maxScrollExtent > 0);
    final row = find.byType(VoteSlip).hitTestable().first;
    await tester.dragFrom(tester.getCenter(row), const Offset(0, -80));
    await tester.pump();
    expect(list.position.pixels, greaterThan(20));
    await s.settle(tester);
    await s.close(tester);
  });
}
