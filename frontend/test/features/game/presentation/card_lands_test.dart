import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/part_mark.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../../helpers/contract/server_json.dart' show serverMyTable;
import '../../../helpers/shell_setup.dart';

// 04's data late past the nightfall lands on the waiting frame: the village
// and the title stay, the wait's lantern folds away as the card stands from
// the frame the data lands on; no frame changes it all.

const _ms = Duration(milliseconds: 1);

Future<ShellSetup> _atTable(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_look_stage'),
    learned: const {Cue.hold},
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

RenderPartedScreen? _parted(Finder screen) {
  final found = screen.evaluate();
  if (found.isEmpty) return null;
  RenderObject? at = found.first.renderObject;
  while (at != null && at is! RenderPartedScreen) {
    at = at.parent;
  }
  return at as RenderPartedScreen?;
}

/// How much of [screen]'s body (the village, under its parts) was drawn at
/// the last paint.
double _body(Finder screen) => [
  for (final (name, _, ink) in _parted(screen)!.drawnParts)
    if (name == ScreenPart.body) ink,
].single;

/// How each part [screen] marks looks now at its centre, by name.
Map<Object, PartLook> _looks(Finder screen) {
  final parted = _parted(screen);
  if (parted == null) return {};
  final found = screen.evaluate();
  final looks = <Object, PartLook>{};
  void visit(RenderObject node) {
    if (node is RenderPartMark && node.hasSize) {
      final centre = parted.globalToLocal(
        node.localToGlobal(node.size.center(Offset.zero)),
      );
      looks.putIfAbsent(node.name, () => parted.lookAt(centre));
    }
    node.visitChildren(visit);
  }

  found.first.renderObject!.visitChildren(visit);
  return looks;
}

void main() {
  testWidgets('04\'s data past the nightfall: the card stands on the waiting '
      'frame from the frame it lands on, the wait folding away', (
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
    await tester.pump(Motion.nightfall + _ms * 300);
    await tester.pump();
    expect(find.byType(SkyStage), findsNothing);
    expect(find.byType(CardWait), findsOneWidget);

    held.releaseAll();
    var ms = 0;
    while (find.byType(YourCardScreen).evaluate().isEmpty) {
      await tester.pump(_ms);
      expect(++ms, lessThan(50), reason: 'the data shows as it lands');
    }
    expect(find.byType(CardWait), findsOneWidget, reason: 'the wait stays');
    final first = _looks(find.byType(YourCardScreen));
    expect(first[ScreenPart.board]!.height, lessThan(0.5), reason: '$first');
    expect(first[ScreenPart.header]!.height, 1, reason: 'the title stays');
    expect(first[ScreenPart.header]!.alpha, 1, reason: 'the title stays');
    expect(first[ScreenPart.foot]!.height, lessThan(0.01));
    expect(_body(find.byType(YourCardScreen)), 1, reason: 'the village');

    final title = tester.getRect(
      find.descendant(
        of: find.byType(CardWait),
        matching: find.byType(ClockBanner),
      ),
    );
    int? cardUp, waitGone;
    for (var at = 0; find.byType(CardWait).evaluate().isNotEmpty; at += 16) {
      final card = _looks(find.byType(YourCardScreen));
      final wait = _looks(find.byType(CardWait));
      if (card[ScreenPart.board]!.height >= 0.95) cardUp ??= at;
      expect(card[ScreenPart.header]!.height, 1, reason: 'the title at $at');
      expect(card[ScreenPart.header]!.alpha, 1, reason: 'the title at $at');
      expect(
        tester.getRect(
          find.descendant(
            of: find.byType(YourCardScreen),
            matching: find.byType(ClockBanner),
          ),
        ),
        title,
        reason: 'the title moved at $at',
      );
      if (wait[ScreenPart.board]!.height < 0.01) waitGone ??= at;
      expect(_body(find.byType(CardWait)), 1, reason: 'the village stays');
      expect(at, lessThan(1000));
      await tester.pump(_ms * 16);
    }
    expect(cardUp, lessThanOrEqualTo(Motion.cardStand.inMilliseconds));
    expect(waitGone, lessThanOrEqualTo(Motion.cardStand.inMilliseconds));
    for (final look in _looks(find.byType(YourCardScreen)).values) {
      expect(look.height, 1);
      expect(look.alpha, 1);
    }
    await s.close(tester);
  });
}
