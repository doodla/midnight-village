import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';
import 'package:midnight_village/features/settings/presentation/settings_sheet.dart';

import '../../helpers/finger.dart';
import '../../helpers/shell_setup.dart';

// A new screen's foot takes no press for a moment (`FootGuard`). The settings'
// cog and Close are the same button on every screen: they answer all the while.

final _cog = find.byType(SettingsOpener);
final _sheet = find.byType(SettingsSheet);
final _close = find.widgetWithText(PrimaryButton, RoleSheetCopy.close);

const _ms = Duration(milliseconds: 1);

Future<ShellSetup> _atNight(WidgetTester tester) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_prompt_troublemaker'),
    learned: Cue.values.toSet(),
    appRoutes: true,
  );
  await s.settle(tester);
  s.answerPost('/ready/', 'game/ready_talk');
  return s;
}

/// The night's clock runs out: pumps to the talk's first frame.
Future<void> _nightEnds(WidgetTester tester, ShellSetup s) async {
  s
    ..answerMe(recordedMe('me_discussion_choose_troublemaker'))
    ..resume();
  for (var i = 0; i < 60 && find.byType(TalkScreen).evaluate().isEmpty; i++) {
    await tester.pump(_ms * 5);
  }
  expect(find.byType(TalkScreen), findsOneWidget);
}

Future<void> _pass(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(_ms * 50);
  }
}

void main() {
  testWidgets('Close pressed as the night turns to the talk closes the '
      'settings, and marks nobody ready to vote', (tester) async {
    final s = await _atNight(tester);
    await pressLikeAFinger(tester, _cog);
    await _pass(tester);
    expect(_sheet, findsOneWidget);
    final close = tester.getCenter(_close);

    await _nightEnds(tester, s);
    await tester.pump(_ms * 50);
    await pressAtLikeAFinger(tester, close);
    await _pass(tester);
    expect(_sheet, findsNothing);
    expect(s.posts('/ready/'), 0);
  });

  testWidgets('the cog pressed as the night turns to the talk opens the '
      'settings', (tester) async {
    final s = await _atNight(tester);
    final cog = tester.getCenter(_cog);

    await _nightEnds(tester, s);
    await tester.pump(_ms * 50);
    await pressAtLikeAFinger(tester, cog);
    await _pass(tester);
    expect(_sheet, findsOneWidget);
    expect(s.posts('/ready/'), 0);
  });
}
