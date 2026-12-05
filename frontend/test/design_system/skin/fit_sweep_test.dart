import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/amber_rule.dart';
import '../../helpers/component_sheet.dart';
import '../../helpers/fit_checks.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/truncated_text.dart';

// Nothing may rely on a fixed size to fit (design brief section 3, rule 6):
// every page of the component sheet, in every skin, at the narrow phones'
// widths and with the text made larger, lays out with no overflow, and no
// word is broken across two lines (a name or a heading is set smaller, or
// wraps between words, never inside one); and each keeps the amber rule
// (amber_rule.dart: one amber plaque on a page that is a player's screen, no
// other amber).

const _widths = [320.0, 360.0, 390.0];
const _textScales = [1.0, 1.3, 2.0];

/// A phone's height at [width] (the mocks' 390 x 844).
double _height(double width) => width * 844 / 390;

/// Where in lib/ the overflow is, from the report's creator chain.
String _culprit(FlutterErrorDetails details) {
  final match = RegExp(
    r'(?:package:midnight_village/|lib/)(design_system/[\w/]+\.dart:\d+)',
  ).firstMatch(details.toString());
  return match == null ? '' : ' (${match.group(1)})';
}

void main() {
  for (final MapEntry(key: name, value: skin) in skinsUnderTest.entries) {
    for (final width in _widths) {
      for (final scale in _textScales) {
        testWidgets('$name at $width wide, text x$scale', (tester) async {
          tester.view.physicalSize = Size(width, _height(width));
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          final findings = <String>{};
          var where = '';
          final report = FlutterError.onError;
          FlutterError.onError = (details) => findings.add(
            '$where: ${details.exceptionAsString().split('\n').first}'
            '${_culprit(details)}',
          );
          addTearDown(() => FlutterError.onError = report);
          for (final page in ComponentPage.values) {
            for (final ground in page.grounds) {
              where = '${page.name} on ${ground.name}';
              await pumpComponentPage(tester, page, ground, skin: skin);
              for (final word in brokenWords(tester)) {
                findings.add('$where: $word');
              }
              findings.addAll([
                for (final amber in amberProblemsOf(
                  onePlaque: page.playerScreen,
                ))
                  '$where: $amber',
                for (final card in offBoard(tester)) '$where: $card',
                for (final cut in truncatedText(tester)) '$where: $cut',
              ]);
            }
          }
          FlutterError.onError = report;
          expect(findings, isEmpty);
        });
      }
    }
  }
}
