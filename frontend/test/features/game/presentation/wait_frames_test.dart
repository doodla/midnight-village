import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/layered_art.dart';
import 'package:midnight_village/design_system/primitives/mood.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/skin.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/night_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/contract/server_json.dart' show serverMyTable;
import '../../../helpers/finger.dart';
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/sent_screens.dart' show buttonSays;
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';

// 04's and 05's waits are their screens' own place, empty: the banner and the
// village stand in the same place on both, so what arrives lands on a place
// already there. What is compared is where the village's layers are drawn, not
// the box they are given: the box can be the same and the houses not.

const _phones = [
  Size(412, 915),
  Size(360, 640),
  Size(390, 844),
  Size(360, 560),
];

void _phone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Rect _place(WidgetTester tester, Type screen, Type part) => tester.getRect(
  find.descendant(of: find.byType(screen), matching: find.byType(part)).first,
);

/// The village behind [screen] as it is drawn: each layer's place and size,
/// then the box its fade into the ground is measured in.
List<Rect> _village(WidgetTester tester, Type screen) {
  final art = find.descendant(
    of: find.byType(screen),
    matching: find.byType(LayeredArt),
  );
  if (art.evaluate().isEmpty) {
    final mood = find.descendant(
      of: find.byType(screen),
      matching: find.byType(Mood),
    );
    final box = Mood.sceneBox(
      tester.widget<Mood>(mood).kind,
      tester.getSize(mood),
    );
    return [
      box.shift(tester.getTopLeft(mood)),
      for (final e
          in find
              .descendant(of: mood, matching: find.byType(RawImage))
              .evaluate())
        MatrixUtils.transformRect(
          (e.renderObject! as RenderBox).getTransformTo(null),
          Offset.zero & (e.renderObject! as RenderBox).size,
        ),
    ];
  }
  final layers = find.descendant(of: art, matching: find.byType(Image));
  return [
    for (var i = 0; i < layers.evaluate().length; i++)
      _whole(tester.getRect(layers.at(i))),
    _whole(tester.getRect(art)),
  ];
}

/// [rect] to a hundredth, so two sums of the same thing are the same.
Rect _whole(Rect rect) {
  double at(double v) => (v * 100).roundToDouble() / 100;
  return Rect.fromLTRB(
    at(rect.left),
    at(rect.top),
    at(rect.right),
    at(rect.bottom),
  );
}

typedef _Place = ({
  Rect banner,
  List<Rect> village,
  bool? villageInMood,
  bool paper,
});

/// The banner, the village behind it as it is drawn, whether the mood draws
/// it (null: no mood), and the dress of [screen].
_Place _nightPlace(WidgetTester tester, Type screen) => (
  banner: _place(tester, screen, ClockBanner),
  village: _village(tester, screen),
  villageInMood: tester
      .widgetList<Mood>(
        find.descendant(of: find.byType(screen), matching: find.byType(Mood)),
      )
      .firstOrNull
      ?.scene,
  paper: DressScope.of(
    tester.element(
      find
          .descendant(
            of: find.byType(screen),
            matching: find.byType(ClockBanner),
          )
          .first,
    ),
  ).isPaper,
);

void _expectSamePlace(_Place screen, _Place wait) {
  expect(wait.paper, isTrue);
  expect(screen.paper, isTrue);
  expect(screen.banner, wait.banner);
  expect(wait.village, isNotEmpty);
  expect(screen.village, wait.village);
  expect(screen.villageInMood, wait.villageInMood);
}

Map<String, dynamic> _lookOf(int players) {
  final me = recordedMe('me_look_stage');
  if (players >= 5) return sheet.tableOf(me, add: players - 5);
  final seated = (me['players'] as List)..removeRange(players, 5);
  (me['progress'] as Map)
    ..['needed'] = players
    ..['pending'] = [for (final p in seated) (p as Map)['player_id']];
  return me;
}

void main() {
  for (final size in _phones) {
    final at = '${size.width.toInt()} x ${size.height.toInt()}';

    testWidgets('05 is 06\'s own frame at $at', (tester) async {
      _phone(tester, size);
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_choose_prompt_seer'),
        learned: Cue.values.toSet(),
        holdMe: true,
      );
      await s.settle(tester);
      final wait = _nightPlace(tester, NightWaitScreen);
      s.meReplies!.releaseAll();
      await s.settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byType(NightWaitScreen), findsNothing);
      final board = _nightPlace(tester, NightBoard);
      expect(board.villageInMood, isTrue);
      _expectSamePlace(board, wait);
      await s.close(tester);
    });

    testWidgets('04\'s wait is 04\'s own frame at $at', (tester) async {
      _phone(tester, size);
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_look_stage'),
        learned: const {Cue.hold},
      );
      await s.settle(tester);
      final code = s.me['lobby_code'] as String;
      s
        ..answerLobby(code)
        ..answerTable(
          serverMyTable(
            code: code,
            isHost: true,
            gameId: s.gameId,
            phase: 'results',
          ),
        )
        ..resume();
      await s.settle(tester);
      await s.settle(tester);
      expect(find.byType(AtTableScreen), findsOneWidget);
      s.hearsTheDeal(tester);
      final held = s.http.hold(
        method: 'GET',
        path: '/onuw/games/${s.gameId}/me/',
      );
      s
        ..answerMe(recordedMe('me_look_stage'))
        ..resume();
      for (var i = 0; i < 40 && find.byType(CardWait).evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 5));
      }
      await tester.pump(Motion.nightfall + const Duration(milliseconds: 300));
      await tester.pump();
      final wait = _nightPlace(tester, CardWait);
      held.releaseAll();
      await s.settle(tester);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.byType(CardWait), findsNothing);
      _expectSamePlace(_nightPlace(tester, YourCardScreen), wait);
      await s.close(tester);
    });

    for (final players in const [3, 5, 10]) {
      testWidgets('04\'s wait is 04\'s own frame at $at, $players at the '
          'table', (tester) async {
        _phone(tester, size);
        await pumpSkinned(tester, CardWait(failing: false, onRetry: () {}));
        await tester.pump(Motion.signAfter);
        final wait = _nightPlace(tester, CardWait);
        await tester.pumpWidget(const SizedBox());
        final s = await ShellSetup.pump(
          tester,
          _lookOf(players),
          learned: Cue.values.toSet(),
        );
        await s.settle(tester);
        _expectSamePlace(_nightPlace(tester, YourCardScreen), wait);
        await s.close(tester);
      });
    }

    testWidgets('04\'s village stays where it is when Ready got lost and its '
        'button says "Try again" at $at', (tester) async {
      _phone(tester, size);
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_look_stage'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      final before = _village(tester, YourCardScreen);
      final hold = await holdDown(tester, find.byType(FaceDownCard));
      await hold.up();
      await tester.pump();
      s.failPost('/ready/');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      expect(buttonSays(BannerCopy.tryAgain), isTrue);
      expect(_village(tester, YourCardScreen), before);
      await s.close(tester);
    });

    testWidgets('the nightfall\'s moon comes home to the moon of 04\'s wait '
        'at $at', (tester) async {
      _phone(tester, size);
      await pumpSkinned(tester, CardWait(failing: false, onRetry: () {}));
      await tester.pump(Motion.signAfter);
      final skin = tester.element(find.byType(LayeredArt)).skin;
      final home = SkyStage.homeOf(skin, MoonHome.backdrop, size, 0)!;
      expect(_village(tester, CardWait), contains(_whole(home)));
      await tester.pumpWidget(const SizedBox());
    });
  }
}
