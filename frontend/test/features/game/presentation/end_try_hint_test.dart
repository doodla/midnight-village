import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/presentation/end/end_try_hint.dart';

import '../../../helpers/end_board_pump.dart';
import '../../../helpers/outcome_samples.dart';

Finder get _cards => find.byKey(TryHint.cardKey);

Future<void> _show(
  WidgetTester tester,
  String sample, {
  bool reveal = false,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await pumpEndBoardOn(tester, recordedResults(sample), reveal: reveal);
}

/// Half a second of stillness, then into the motion.
Future<void> _wait(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 520));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUp(() {
    TryHint.on = true;
    TryHint.spent = false;
  });
  tearDown(() => TryHint.on = false);

  testWidgets('shows once after a swap, and not a second time', (tester) async {
    await _show(tester, 'results');
    expect(_cards, findsNothing);
    await _wait(tester);
    expect(_cards, findsNWidgets(2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(_cards, findsNothing);

    await _show(tester, 'results');
    await _wait(tester);
    expect(_cards, findsNothing);
  });

  testWidgets('does not show when no card moved', (tester) async {
    await _show(tester, 'results_ten_none_moved');
    await _wait(tester);
    expect(_cards, findsNothing);
  });

  testWidgets('a touch ends it', (tester) async {
    await _show(tester, 'results');
    await _wait(tester);
    await tester.tapAt(const Offset(195, 200));
    await tester.pump();
    expect(_cards, findsNothing);
  });

  testWidgets('comes after a reveal skipped by a touch', (tester) async {
    await _show(tester, 'results', reveal: true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(_cards, findsNothing);
    await tester.tapAt(const Offset(195, 200));
    await tester.pump();
    await _wait(tester);
    expect(_cards, findsNWidgets(2));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('is off without the switch', (tester) async {
    TryHint.on = false;
    await _show(tester, 'results');
    await _wait(tester);
    expect(_cards, findsNothing);
  });
}
