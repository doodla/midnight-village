import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';
import 'package:midnight_village/features/settings/presentation/settings_sheet.dart';

import '../../helpers/finger.dart';
import '../../helpers/shell_setup.dart';

// A double tap that closes the settings: the second tap must not reach what
// lies under the first.

final _sheet = find.byType(SettingsSheet);

Future<void> _pass(WidgetTester tester, int milliseconds) async {
  for (var i = 0; i < milliseconds; i += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<ShellSetup> _screen(WidgetTester tester, String sample) async {
  tester.view.physicalSize = const Size(360, 560);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe(sample),
    learned: {...Cue.values},
    appRoutes: true,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  return s;
}

void main() {
  final cleo = NightCopy.see.fill({'cards': 'Cleo'});
  for (final (screen, sample, pick) in [
    ('06, a card picked', 'me_choose_prompt_seer', 'Cleo'),
    ('08', 'me_talk_results_seen', null),
    ('09, a name picked', 'me_voting_picked', null),
    ('12', 'me_results', null),
  ]) {
    for (final way in ['Close', 'beside the sheet']) {
      testWidgets('$screen: two quick taps, $way, close the sheet and do '
          'nothing else; after them the screen\'s button is there again', (
        tester,
      ) async {
        final s = await _screen(tester, sample);
        if (pick != null) {
          await pressLikeAFinger(tester, find.text(pick).last);
          await _pass(tester, 600);
        }
        int sent() => s.http.requests.where((r) => r.method != 'GET').length;
        final own = tester
            .widget<PrimaryButton>(find.byType(PrimaryButton).hitTestable())
            .label;
        if (sample == 'me_choose_prompt_seer') expect(own, cleo);

        await pressLikeAFinger(tester, find.byType(SettingsOpener));
        await _pass(tester, 600);
        expect(_sheet, findsOneWidget);
        final at = way == 'Close'
            ? tester.getCenter(
                find.widgetWithText(PrimaryButton, RoleSheetCopy.close),
              )
            : tester.getRect(_sheet).topCenter - const Offset(0, 40);
        final was = sent();
        final on = s.screenOn(tester);
        await pressAtLikeAFinger(tester, at);
        await _pass(tester, 50);
        await pressAtLikeAFinger(tester, at);
        await _pass(tester, 600);

        expect(_sheet, findsNothing);
        expect(sent(), was);
        expect(s.screenOn(tester), on);
        final button = find.byType(PrimaryButton).hitTestable();
        expect(tester.widget<PrimaryButton>(button).label, own);
        expect(tester.widget<PrimaryButton>(button).busy, isFalse);

        if (way == 'Close') {
          expect(Touch.at(at)?.action.widget, tester.widget(button));
        }
        await s.close(tester);
      });
    }
  }
}
