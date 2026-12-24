import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/card_chain.dart';
import 'package:midnight_village/design_system/primitives/swap_slip.dart';
import 'package:midnight_village/features/game/domain/end_reveal.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/presentation/end/end_head.dart';
import 'package:midnight_village/features/game/presentation/end/end_night.dart';
import 'package:midnight_village/features/game/presentation/end/end_reveal.dart';

import '../../../helpers/end_board_pump.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/said.dart';

// The head of the settled board on screen (docs/specs/frontend/end-board.md,
// section 3a): what it draws and says, after the banner; that the reveal
// never draws it before the cards have turned; that the night puts it away.

Future<void> _pump(
  WidgetTester tester,
  String sample,
  String name, {
  bool reveal = false,
  Size screen = const Size(390, 844),
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = screen;
  addTearDown(tester.view.reset);
  final results = recordedResults(sample);
  await pumpEndBoardOn(
    tester,
    results,
    viewer: GameOutcome.fromJson(
      results,
    ).seats.indexWhere((s) => s.name == name),
    reveal: reveal,
  );
}

EndNight _night(WidgetTester tester) =>
    tester.widget<EndNightScope>(find.byType(EndNightScope)).notifier!;

/// How strongly the pieces of the head are drawn now.
List<double> _drawn(WidgetTester tester) => [
  for (final w in tester.widgetList<RevealPaint>(
    find.descendant(
      of: find.byType(EndHeadView),
      matching: find.byType(RevealPaint),
    ),
  ))
    w.opacity!(),
];

/// Every line a screen reader meets, in its order.
List<String> _heard(WidgetTester tester) => [
  for (final node in tester.semantics.simulatedAccessibilityTraversal())
    node.label,
];

void main() {
  testWidgets('a card that went and came back: the cards held, a slip for each '
      'move', (tester) async {
    await _pump(tester, 'results_five', 'Ana');
    expect(find.byType(CardChain), findsOneWidget);
    expect(find.byType(SwapSlip), findsNWidgets(2));
    expect(find.text(EndCopy.cardStayed), findsNothing);
  });

  testWidgets('a card that never moved: the one quiet slip, for the player who '
      'swapped two others too', (tester) async {
    for (final name in ['Dev', 'Esme']) {
      await _pump(tester, 'results_five', name);
      expect(find.byType(CardChain), findsNothing, reason: name);
      expect(find.byType(SwapSlip), findsOneWidget, reason: name);
      expect(find.text(EndCopy.cardStayed), findsOneWidget, reason: name);
    }
  });

  testWidgets('each slip is one plain sentence, read after the banner and '
      'before the cards', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, 'results_five', 'Ana');
    const robbed = "Robber Ben takes Ana's card: you are now the Robber.";
    const swapped = 'Troublemaker Dev swaps Ana and Ben: you are now the Seer.';
    final heard = _heard(tester);
    expect(heard, containsAllInOrder([robbed, swapped]));
    final banner = heard.indexWhere((l) => l.contains('Cleo hanged'));
    expect(banner, greaterThanOrEqualTo(0));
    expect(heard.indexOf(robbed), greaterThan(banner));
    expect(
      heard.indexOf(swapped),
      lessThan(heard.indexWhere((l) => l.startsWith('Ana, you'))),
    );
    semantics.dispose();
  });

  testWidgets('the quiet slip is read out as its words', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, 'results_five', 'Esme');
    expect(said(EndCopy.cardStayed), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the reveal: not drawn until every card has turned, then whole', (
    tester,
  ) async {
    for (final name in ['Ana', 'Esme']) {
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, 'results_five', name, reveal: true);
      final driver = tester
          .widget<EndRevealScope>(find.byType(EndRevealScope))
          .driver!;
      expect(_drawn(tester), isNotEmpty);
      var hidden = 0;
      while (driver.at(RevealBeat.grow) <= 0) {
        expect(_drawn(tester), everyElement(0.0), reason: '${driver.now}');
        hidden++;
        await tester.pump(Motion.quick);
      }
      expect(hidden, greaterThan(3), reason: name);
      await tester.pumpAndSettle();
      expect(_drawn(tester), everyElement(1.0), reason: name);
      expect(find.byType(SwapSlip), findsWidgets, reason: name);
    }
  });

  testWidgets('What happened puts the head away; the way back brings it', (
    tester,
  ) async {
    await _pump(tester, 'results_five', 'Ana');
    final semantics = tester.ensureSemantics();
    const line = "Robber Ben takes Ana's card: you are now the Robber.";
    expect(said(line), findsOneWidget);
    _night(tester).open();
    await tester.pumpAndSettle();
    expect(said(line), findsNothing);
    expect(find.byType(SwapSlip).hitTestable(), findsNothing);
    _night(tester).close();
    await tester.pumpAndSettle();
    expect(said(line), findsOneWidget);
    semantics.dispose();
  });
}
