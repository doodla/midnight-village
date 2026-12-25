import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/face_up.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/setting_row.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/lobby/presentation/show_code_page.dart';
import 'package:midnight_village/features/settings/presentation/settings_layer.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';
import 'package:midnight_village/features/settings/presentation/settings_sheet.dart';

import '../../helpers/finger.dart';
import '../../helpers/shell_setup.dart';

// Once "Show the code" covers the phone, the settings it came from are gone,
// not only unseen: no sheet, no second "Close", no cog. They do not come back
// as it closes.

final _cog = find.byType(SettingsOpener);
final _sheet = find.byType(SettingsSheet);
final _dim = find.byType(BoardDim);
final _row = find.widgetWithText(SettingRow, SettingsCopy.showCode);
final _page = find.byType(ShowCodePage);
final _close = find.widgetWithText(PrimaryButton, RoleSheetCopy.close);
final _onPage = find.descendant(of: _page, matching: _close);

Future<ShellSetup> _sheetOpen(
  WidgetTester tester, {
  bool still = false,
  String at = 'me_talk_ready',
}) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe(at),
    learned: {...Cue.values},
    disableAnimations: still,
    appRoutes: true,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  await pressLikeAFinger(tester, _cog);
  await _pass(tester, 600);
  expect(_sheet, findsOneWidget);
  return s;
}

Future<void> _pass(WidgetTester tester, int milliseconds) async {
  for (var i = 0; i < milliseconds; i += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

double _seen(WidgetTester tester) => tester
    .widget<FadeTransition>(
      find.ancestor(of: _page, matching: find.byType(FadeTransition)).first,
    )
    .opacity
    .value;

bool _over(WidgetTester tester) =>
    tester.widget<PageOver>(find.byType(PageOver)).over;

void _pageAlone(WidgetTester tester) {
  expect(_page, findsOneWidget);
  expect(_sheet, findsNothing);
  expect(_dim, findsNothing);
  expect(_cog, findsNothing);
  expect(_close.evaluate(), _onPage.evaluate());
  expect(_over(tester), isTrue);
}

/// Frame by frame until the page is gone: the sheet is in none of them, and
/// the page is all the time over what is under it.
Future<void> _goesWithNoSheet(WidgetTester tester) async {
  var frames = 0;
  while (_page.evaluate().isNotEmpty) {
    expect(_sheet, findsNothing);
    expect(_dim, findsNothing);
    expect(_over(tester), isTrue);
    expect(++frames, lessThan(60), reason: 'the page does not go');
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(_sheet, findsNothing);
  expect(_over(tester), isFalse);
  expect(_cog.hitTestable(), findsOneWidget);
}

void main() {
  testWidgets('the sheet stays until the page is all there, and takes no '
      'finger; then the page is alone', (tester) async {
    final s = await _sheetOpen(tester);
    final under = [
      tester.getCenter(find.byType(SettingRow).last),
      tester.getCenter(_cog),
    ];
    await pressLikeAFinger(tester, _row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(_seen(tester), lessThan(1));
    expect(_sheet, findsOneWidget);
    expect(_over(tester), isTrue);
    for (final at in under) {
      final reached = tester.hitTestOnBinding(at).path.map((e) => e.target);
      for (final part in [_sheet, _cog]) {
        expect(reached, isNot(contains(tester.renderObject(part))));
      }
    }
    await _pass(tester, 600);
    expect(_seen(tester), 1);
    _pageAlone(tester);
    await s.close(tester);
  });

  testWidgets(
    'with less movement the page is alone at once, and gone at once',
    (tester) async {
      final s = await _sheetOpen(tester, still: true);
      await pressLikeAFinger(tester, _row);
      await tester.pump();
      _pageAlone(tester);
      await pressLikeAFinger(tester, _onPage);
      await tester.pump();
      expect(_page, findsNothing);
      await _goesWithNoSheet(tester);
      await s.close(tester);
    },
  );

  for (final (there, wait) in [('still coming', 16), ('all there', 600)]) {
    for (final way in ['Close', 'Back']) {
      testWidgets(
        '$way while the page is $there: it goes, and the sheet is not '
        'seen again',
        (tester) async {
          final s = await _sheetOpen(tester);
          await pressLikeAFinger(tester, _row);
          await tester.pump();
          await tester.pump(Duration(milliseconds: wait));
          expect(_seen(tester), wait == 600 ? 1 : lessThan(1));
          final page = _page.evaluate().single;
          if (way == 'Back') {
            await tester.binding.handlePopRoute();
          } else {
            final finger = await tester.startGesture(tester.getCenter(_onPage));
            await tester.pump(const Duration(milliseconds: 16));
            expect(_seen(tester), wait == 600 ? 1 : lessThan(1));
            await finger.up();
          }
          await tester.pump();
          expect(_page.evaluate().single, same(page), reason: 'not a new one');
          await _goesWithNoSheet(tester);
          await _pass(tester, 600);
          expect(_sheet, findsNothing);
          await s.close(tester);
        },
      );
    }
  }

  testWidgets('it is one page from its first frame to its last: a screen '
      'reader on "Close" stays there as the sheet goes', (tester) async {
    final semantics = tester.ensureSemantics();
    final s = await _sheetOpen(tester);
    await pressLikeAFinger(tester, _row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final page = _page.evaluate().single;
    final close = tester.getSemantics(_onPage).id;
    await _pass(tester, 600);
    _pageAlone(tester);
    expect(_page.evaluate().single, same(page));
    expect(tester.getSemantics(_onPage).id, close);
    tester.semantics.dismiss(find.semantics.byAction(SemanticsAction.dismiss));
    await tester.pump();
    expect(_page.evaluate().single, same(page));
    await _goesWithNoSheet(tester);
    semantics.dispose();
    await s.close(tester);
  });

  testWidgets('the night ends under the page: the dawn plays to its end there, '
      'and the page closes on the talk alone', (tester) async {
    final s = await _sheetOpen(tester, at: 'me_choose_prompt_seer');
    // The screens', not the page's own.
    List<String> clocks() => [
      for (final clock in tester.widgetList<ClockBanner>(
        find.descendant(
          of: find.byType(TableShell, skipOffstage: false),
          matching: find.byType(ClockBanner, skipOffstage: false),
          skipOffstage: false,
        ),
      ))
        clock.title,
    ];
    await pressLikeAFinger(tester, _row);
    await _pass(tester, 600);
    s
      ..answerMe(recordedMe('me_discussion_choose_seer'))
      ..resume();
    await s.settle(tester);
    expect(clocks(), hasLength(2), reason: 'the dawn is under way');
    await _pass(tester, Motion.dawn.inMilliseconds);
    expect(clocks(), [TalkCopy.headline]);
    _pageAlone(tester);
    await pressLikeAFinger(tester, _onPage);
    await _goesWithNoSheet(tester);
    expect(clocks(), [TalkCopy.headline]);
    await s.close(tester);
  });
}
