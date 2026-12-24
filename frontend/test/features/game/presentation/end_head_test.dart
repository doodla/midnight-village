import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/card_chain.dart';
import 'package:midnight_village/design_system/primitives/swap_slip.dart';
import 'package:midnight_village/features/game/domain/end_reveal.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_window.dart';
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
  bool reduceMotion = false,
  ScrollController? controller,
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
    reduceMotion: reduceMotion,
    controller: controller,
  );
}

double _opening(WidgetTester tester) => tester
    .widget<EndBoardWindow>(find.byType(EndBoardWindow))
    .plan
    .initialScroll;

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

/// Plays the reveal out, to the first frames of the glide up to the head.
Future<void> _untilGliding(WidgetTester tester, ScrollController scroll) async {
  final opening = _opening(tester);
  for (var i = 0; i < 200 && scroll.offset == opening; i++) {
    await tester.pump(Motion.press);
  }
  expect(scroll.offset, inExclusiveRange(0, opening));
}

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
    _night(tester).close();
    await tester.pumpAndSettle();
    expect(said(line), findsOneWidget);
    semantics.dispose();
  });

  group('a board that opens down it', () {
    const short = Size(360, 640);
    late ScrollController scroll;
    setUp(() => scroll = ScrollController());
    tearDown(() => scroll.dispose());

    testWidgets('stands on the hanged through the reveal, then glides up to '
        'the moves of your card', (tester) async {
      await _pump(
        tester,
        'results_ten_moved',
        'Rosalind Fairweather',
        reveal: true,
        controller: scroll,
        screen: short,
      );
      final opening = _opening(tester);
      expect(opening, greaterThan(0));
      EndRevealDriver? driver() =>
          tester.widget<EndRevealScope>(find.byType(EndRevealScope)).driver;
      var played = 0;
      while (driver() != null) {
        expect(scroll.offset, opening);
        played++;
        await tester.pump(Motion.quick);
      }
      expect(played, greaterThan(3));
      await tester.pumpAndSettle();
      expect(scroll.offset, 0);
      final window = tester.getRect(find.byType(EndBoardWindow));
      expect(
        tester.getTopLeft(find.byType(CardChain)).dy,
        greaterThan(window.top),
      );
      expect(
        tester.getBottomLeft(find.byType(SwapSlip).last).dy,
        lessThan(window.bottom),
      );
    });

    testWidgets('opened late, or with reduced motion, it stands there from the '
        'first frame', (tester) async {
      for (final still in [false, true]) {
        await tester.pumpWidget(const SizedBox());
        await _pump(
          tester,
          'results_ten_moved',
          'Rosalind Fairweather',
          reveal: still,
          reduceMotion: still,
          controller: scroll,
          screen: short,
        );
        expect(scroll.offset, 0, reason: 'still: $still');
        expect(tester.hasRunningAnimations, still);
        await tester.pumpAndSettle();
        expect(scroll.offset, 0, reason: 'still: $still');
      }
    });

    testWidgets('stays on the hanged for a card that never moved', (
      tester,
    ) async {
      await _pump(
        tester,
        'results_ten_moved',
        'Jo',
        controller: scroll,
        screen: short,
      );
      expect(_opening(tester), greaterThan(0));
      await tester.pumpAndSettle();
      expect(scroll.offset, _opening(tester));
    });

    testWidgets('a finger on the board stops the glide', (tester) async {
      await _pump(
        tester,
        'results_ten_moved',
        'Rosalind Fairweather',
        reveal: true,
        controller: scroll,
        screen: short,
      );
      await _untilGliding(tester, scroll);
      await tester.drag(find.byType(EndBoardWindow), const Offset(0, -80));
      final held = scroll.offset;
      expect(held, greaterThan(0));
      await tester.pumpAndSettle();
      expect(scroll.offset, closeTo(held, 1));
    });

    testWidgets('What happened opened during the glide comes back to the moves '
        'of your card', (tester) async {
      await _pump(
        tester,
        'results_ten_moved',
        'Rosalind Fairweather',
        reveal: true,
        controller: scroll,
        screen: short,
      );
      await _untilGliding(tester, scroll);
      _night(tester).open();
      await tester.pumpAndSettle();
      _night(tester).close();
      await tester.pumpAndSettle();
      expect(scroll.offset, 0);
    });
  });
}
