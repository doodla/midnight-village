import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/mood.dart';
import 'package:midnight_village/design_system/primitives/sliced_art.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/shell/night_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../../helpers/contract/server_json.dart' show serverMyTable;
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/shell_setup.dart';

// A wait is its screen's own place, empty: what the two share stands in the
// same place on both, so what arrives lands on a place already there.

const _phones = [Size(412, 915), Size(360, 640)];

void _phone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Rect _place(WidgetTester tester, Type screen, Type part) => tester.getRect(
  find.descendant(of: find.byType(screen), matching: find.byType(part)).first,
);

/// The banner, the village behind it and the dress of [screen].
(Rect, Rect, bool) _nightPlace(WidgetTester tester, Type screen) => (
  _place(tester, screen, ClockBanner),
  _place(tester, screen, Mood),
  DressScope.of(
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
      expect(wait.$3, isTrue);
      s.meReplies!.releaseAll();
      await s.settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byType(NightWaitScreen), findsNothing);
      expect(_nightPlace(tester, NightBoard), wait);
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
      expect(wait.$3, isTrue);
      held.releaseAll();
      await s.settle(tester);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.byType(CardWait), findsNothing);
      expect(_nightPlace(tester, YourCardScreen), wait);
      await s.close(tester);
    });

    testWidgets('the end board\'s wait is its own sky, roof and frame at $at', (
      tester,
    ) async {
      _phone(tester, size);
      final results = recordedResults('results');
      late HeldReplies held;
      final s = await ShellSetup.pump(
        tester,
        resultsMeFor(results, viewer: 'Ben', host: 'Ana'),
        learned: Cue.values.toSet(),
        before: (s) {
          s.answerResults(results);
          held = s.http.hold(
            method: 'GET',
            path: '/onuw/games/${s.gameId}/results/',
          );
        },
      );
      await s.settle(tester);
      (Rect, Rect) roof(Type screen) =>
          (_place(tester, screen, EndSky), _place(tester, screen, BoardRoof));
      final wait = roof(EndWaiting);
      final waitBoard = _place(tester, EndWaiting, BoardFrame);
      final waitFoot = _place(tester, EndWaiting, BoardFoot);
      held.releaseAll();
      await s.settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byType(EndWaiting), findsNothing);
      expect(roof(EndBoardView), wait);
      final scrollers = tester.stateList<ScrollableState>(
        find.descendant(
          of: find.byType(EndBoardView),
          matching: find.byType(Scrollable),
        ),
      );
      final scroll = scrollers.isEmpty ? 0.0 : scrollers.first.position.pixels;
      final board = _place(
        tester,
        EndBoardView,
        BoardFrame,
      ).translate(0, scroll);
      expect(board.topLeft, waitBoard.topLeft);
      expect(board.right, waitBoard.right);
      expect(
        _place(tester, EndBoardView, BoardFoot).top,
        closeTo(waitFoot.top, 40),
      );
      await s.close(tester);
    });
  }
}
