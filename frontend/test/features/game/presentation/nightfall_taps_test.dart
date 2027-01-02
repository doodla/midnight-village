import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';
import 'package:midnight_village/design_system/primitives/role_sheet_body.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/contract/server_json.dart' show serverMyTable;
import '../../../helpers/finger.dart';
import '../../../helpers/shell_setup.dart';

// No touch on 04 is lost to the nightfall, as none is to the dawn
// (dawn_taps_test.dart): the card and Ready answer the first touch on them,
// whenever 04's own `/me/` comes and with reduce motion. A touch on a part
// that has not stood ends the nightfall at once and is that control's press.
// Ready alone takes none in the first half second (`FootGuard`).

const _ms = Duration(milliseconds: 1);

typedef _Control = ({
  String name,
  Finder Function() find,
  Future<bool> Function(WidgetTester tester, ShellSetup s, Offset at) press,
});

Finder _inCard(Finder found) =>
    find.descendant(of: find.byType(YourCardScreen), matching: found).first;

final _controls = <_Control>[
  (
    name: 'the card',
    find: () => _inCard(find.byType(FaceDownCard)),
    press: (tester, s, at) async {
      final finger = await tester.startGesture(at);
      await tester.pump(HoldToReveal.holdDelay);
      await tester.pump(HoldToReveal.flip);
      final shown = find.text('Seer').evaluate().isNotEmpty;
      await finger.up();
      await tester.pump(fingerFrame);
      return shown;
    },
  ),
  (
    name: 'Ready',
    find: () => _inCard(find.byType(PrimaryButton)),
    press: (tester, s, at) async {
      await pressAtLikeAFinger(tester, at);
      await tester.pump(_ms * 20);
      return s.posts('/ready/') == 1;
    },
  ),
];

bool _reaches(WidgetTester tester, Finder found, Offset at) {
  final box = tester.renderObject<RenderBox>(found);
  final hit = HitTestResult();
  tester.binding.hitTestInView(hit, at, tester.view.viewId);
  return hit.path.any((entry) => entry.target == box);
}

/// At the table (02), on a phone that has seen the card of the stage the
/// deal brings (so Ready is open on it).
Future<ShellSetup> _atTable(WidgetTester tester, {bool still = false}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final me = recordedMe('me_look_stage');
  final s = await ShellSetup.pump(
    tester,
    me,
    learned: const {Cue.hold},
    disableAnimations: still,
    before: (_) => SharedPreferences.setMockInitialValues({
      '${YourCardScreen.lookedPrefix}${me['player_id']}.${me['stage']}': '1',
    }),
  );
  await s.settle(tester);
  final code = s.me['lobby_code'] as String;
  s.answerLobby(code);
  s.answerTable(
    serverMyTable(code: code, isHost: true, gameId: s.gameId, phase: 'results'),
  );
  s.resume();
  await s.settle(tester);
  await s.settle(tester);
  expect(find.byType(AtTableScreen), findsOneWidget);
  s.hearsTheDeal(tester);
  return s;
}

/// The deal, 04's `/me/` coming [late] after it (held until then): pumps to
/// the frame that starts the nightfall and returns the ms from then to 04's
/// data being drawn.
Future<int> _nightfall(
  WidgetTester tester,
  ShellSetup s, {
  required Duration late,
}) async {
  final held = late > Duration.zero
      ? s.http.hold(method: 'GET', path: '/onuw/games/${s.gameId}/me/')
      : null;
  s
    ..answerPost('/ready/', 'game/ready_look')
    ..answerMe(recordedMe('me_look_stage'))
    ..resume();
  final first = held == null
      ? find.byType(YourCardScreen)
      : find.byType(CardWait);
  for (var i = 0; i < 40 && first.evaluate().isEmpty; i++) {
    await tester.pump(_ms * 5);
  }
  expect(first, findsOneWidget);
  await tester.pump();
  if (held == null) return 0;
  await tester.pump(late);
  held.releaseAll();
  var ms = late.inMilliseconds;
  while (find.byType(YourCardScreen).evaluate().isEmpty) {
    await tester.pump(_ms);
    ms++;
    expect(ms, lessThan(late.inMilliseconds + 200), reason: '04 comes');
  }
  return ms;
}

void main() {
  final paths = [
    (name: 'the card with the table\'s word', late: 0, still: false),
    for (final late in [201, 701, 2401])
      (name: 'the card $late ms after the deal', late: late, still: false),
    (name: 'reduce motion', late: 0, still: true),
  ];
  for (final control in _controls) {
    for (final path in paths) {
      for (final wait in [0, 100, 300, 500]) {
        if (control.name == 'Ready' &&
            path.late + wait < Motion.footWakes.inMilliseconds) {
          testWidgets('Ready, ${path.name}: a touch ${wait}ms after it is '
              'there was the table\'s, and does nothing', (tester) async {
            final s = await _atTable(tester, still: path.still);
            await _nightfall(tester, s, late: _ms * path.late);
            await tester.pump(_ms * wait);
            final found = control.find();
            final at = tester.getCenter(found);
            expect(_reaches(tester, found, at), isFalse);
            expect(await control.press(tester, s, at), isFalse);
            await s.close(tester);
          });
          continue;
        }
        testWidgets('${control.name}, ${path.name}: a touch ${wait}ms after '
            'it is there answers at once', (tester) async {
          final s = await _atTable(tester, still: path.still);
          final arrived = await _nightfall(tester, s, late: _ms * path.late);
          await tester.pump(_ms * wait);
          final found = control.find();
          final at = tester.getCenter(found);
          expect(
            _reaches(tester, found, at),
            isTrue,
            reason:
                '${control.name} takes a touch ${arrived + wait} ms after '
                'the deal',
          );
          expect(await control.press(tester, s, at), isTrue);
          expect(find.byType(SkyStage), findsNothing, reason: 'it ended');
          expect(find.byType(AtTableScreen), findsNothing);
          await s.close(tester);
        });
      }
    }
  }

  testWidgets('a finger on a card of the deck as the deal comes opens no role '
      'over 04', (tester) async {
    final s = await _atTable(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(RoleCard).first),
    );
    await tester.pump(_ms * 60);
    await _nightfall(tester, s, late: Duration.zero);
    expect(find.byType(AtTableScreen), findsOneWidget, reason: 'going');
    for (var ms = 0; ms < Motion.nightfall.inMilliseconds + 100; ms += 20) {
      expect(find.byType(RoleSheetBody), findsNothing, reason: '$ms ms');
      await tester.pump(_ms * 20);
    }
    expect(find.byType(AtTableScreen), findsNothing);
    await finger.up();
    await tester.pump(Motion.settle);
    expect(find.byType(RoleSheetBody), findsNothing);
    await s.close(tester);
  });

  testWidgets('the nightfall stretches no part of a foot over the phone\'s '
      'own bar', (tester) async {
    const bar = 34.0;
    tester.view.padding = const FakeViewPadding(bottom: bar);
    final s = await _atTable(tester);
    await _nightfall(tester, s, late: Duration.zero);
    final lowest = tester.view.physicalSize.height - bar;
    var feet = 0;
    while (find.byType(SkyStage).evaluate().isNotEmpty) {
      final screens = tester.allRenderObjects.whereType<RenderPartedScreen>();
      for (final screen in screens) {
        for (final (part, place, _) in screen.drawnParts) {
          if (part != ScreenPart.foot) continue;
          feet++;
          expect(place.bottom, lessThan(lowest), reason: '$place');
        }
      }
      await tester.pump(_ms * 8);
    }
    expect(feet, greaterThan(0));
    await s.close(tester);
  });

  testWidgets('with reduce motion the nightfall is a cut: the card alone '
      'from its first frame', (tester) async {
    final s = await _atTable(tester, still: true);
    await _nightfall(tester, s, late: Duration.zero);
    expect(find.byType(AtTableScreen), findsNothing);
    expect(find.byType(SkyStage), findsNothing);
    expect(find.byType(YourCardScreen), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('04\'s data late: the nightfall never waits, lands on 04\'s '
      'waiting frame, and the card comes on it, its headline where it was', (
    tester,
  ) async {
    final s = await _atTable(tester);
    final held = s.http.hold(
      method: 'GET',
      path: '/onuw/games/${s.gameId}/me/',
    );
    s
      ..answerMe(recordedMe('me_look_stage'))
      ..resume();
    for (var i = 0; i < 40 && find.byType(CardWait).evaluate().isEmpty; i++) {
      await tester.pump(_ms * 5);
    }
    await tester.pump(Motion.nightfall + _ms);
    await tester.pump();
    expect(find.byType(SkyStage), findsNothing, reason: 'never waits');
    expect(find.byType(AtTableScreen), findsNothing);
    expect(find.byType(CardWait), findsOneWidget);
    final headline = find.descendant(
      of: find.byType(CardWait),
      matching: find.text(CardCopy.headline),
    );
    final place = tester.getCenter(headline);
    held.releaseAll();
    await tester.pump(_ms * 60);
    expect(
      _inCard(find.byType(FaceDownCard)),
      findsOneWidget,
      reason: 'the data swaps in',
    );
    expect(
      (tester.getCenter(_inCard(find.text(CardCopy.headline))) - place)
          .distance,
      lessThan(Space.md),
      reason: 'over the same frame',
    );
    await s.close(tester);
  });

  testWidgets('04\'s data late: the waiting frame\'s own moon is led by the '
      'stage\'s, under its clouds, and is left exactly where that one ends', (
    tester,
  ) async {
    final s = await _atTable(tester);
    final held = s.http.hold(
      method: 'GET',
      path: '/onuw/games/${s.gameId}/me/',
    );
    s
      ..answerMe(recordedMe('me_look_stage'))
      ..resume();
    for (var i = 0; i < 40 && find.byType(CardWait).evaluate().isEmpty; i++) {
      await tester.pump(_ms * 5);
    }
    final moon = SkyStage.art(SkinId.fallback.skin)[0].$1.path;
    final stage = find.byWidgetPredicate(
      (w) => w is ArtPicture && w.image.path == moon,
    );
    final follower = find.descendant(
      of: find.byType(CardWait),
      matching: find.byType(CompositedTransformFollower),
    );
    final own = find.descendant(of: follower, matching: find.byType(Image));
    final leader = find.descendant(
      of: find.byType(SkyStage),
      matching: find.byType(CompositedTransformTarget),
    );
    Rect drawn(Finder found) {
      final box = found.evaluate().first.renderObject! as RenderBox;
      return MatrixUtils.transformRect(
        box.getTransformTo(null),
        Offset.zero & box.size,
      );
    }

    var led = 0;
    Rect? last;
    while (find.byType(SkyStage).evaluate().isNotEmpty) {
      if (stage.evaluate().isNotEmpty) last = drawn(stage);
      await tester.pump(_ms * 33);
      if (leader.evaluate().isEmpty || follower.evaluate().isEmpty) continue;
      final link = tester.widget<CompositedTransformTarget>(leader).link;
      expect(tester.widget<CompositedTransformFollower>(follower).link, link);
      expect(link.leader, isNotNull, reason: 'the stage\'s moon leads');
      led++;
    }
    expect(led, greaterThan(20), reason: 'led over the scene');
    final home = drawn(own);
    expect((home.center - last!.center).distance, lessThan(0.5));
    expect((home.width - last.width).abs(), lessThan(0.5), reason: '$home');
    held.releaseAll();
    await tester.pump(_ms * 60);
    await s.close(tester);
  });

  testWidgets('a later change mid-nightfall ends it: the night board comes '
      'as it would from the card', (tester) async {
    final s = await _atTable(tester);
    await _nightfall(tester, s, late: Duration.zero);
    await tester.pump(Motion.nightfall ~/ 2);
    expect(find.byType(SkyStage), findsOneWidget, reason: 'mid-nightfall');
    s
      ..answerMe(recordedMe('me_choose_prompt_seer'))
      ..resume();
    for (var i = 0; i < 40 && find.byType(NightBoard).evaluate().isEmpty; i++) {
      await tester.pump(_ms * 5);
    }
    expect(find.byType(NightBoard), findsOneWidget);
    expect(find.byType(SkyStage), findsNothing, reason: 'the nightfall ended');
    expect(find.byType(AtTableScreen), findsNothing);
    await tester.pump(Motion.nightfall);
    await s.close(tester);
  });

  for (final (sample, screen) in [
    ('me_look_stage', YourCardScreen),
    ('me_choose_prompt_seer', NightBoard),
  ]) {
    testWidgets('a phone opened late on $screen plays only its landing: no '
        'nightfall', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe(sample),
        learned: const {Cue.hold},
        before: (s) => s.answerNightResultsSeen(),
      );
      for (var at = 0; at < 3000; at += 16) {
        expect(find.byType(SkyStage), findsNothing, reason: '$at ms');
        await tester.pump(_ms * 16);
      }
      expect(find.byType(screen), findsOneWidget);
      await s.close(tester);
    });
  }
}
