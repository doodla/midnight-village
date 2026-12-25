import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/night_frame.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/fresh_screen.dart';
import '../../../helpers/shell_setup.dart';

/// A tap on the night board builds the cards it changes and the button; the
/// board, its rows and the frame stay. After each, the board is what
/// it would be with nothing kept.
void main() {
  late ShellSetup setup;
  final built = <Widget>[];

  Future<void> open(WidgetTester tester, String sample) async {
    tester.view.physicalSize = const Size(411, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    setup = await ShellSetup.pump(
      tester,
      recordedMe(sample),
      learned: Cue.values.toSet(),
      before: (setup) =>
          setup.answerPost('/action/', 'game/choose_submitted_villager'),
    );
    setup.socket(connected: true);
    for (var i = 0; i < 4; i++) {
      await setup.settle(tester);
    }
    debugOnRebuildDirtyWidget = (element, _) => built.add(element.widget);
    addTearDown(() => debugOnRebuildDirtyWidget = null);
  }

  Finder card(String name) => find.byWidgetPredicate(
    (w) => w is FaceDownCard && w.semanticLabel == name,
  );

  Map<String?, (bool, bool)> cards(WidgetTester tester) => {
    for (final card in tester.widgetList<FaceDownCard>(
      find.byType(FaceDownCard),
    ))
      card.semanticLabel: (card.selected, card.dimmed),
  };

  /// [told]: the tap itself may have told "You" something, so it is built, once.
  Future<void> tap(
    WidgetTester tester,
    Finder on,
    String what, {
    bool told = false,
  }) async {
    final semantics = tester.ensureSemantics();
    final before = screenDrawn(tester);
    final was = cards(tester);
    built.clear();
    await pressLikeAFinger(tester, on);
    await setup.settle(tester);
    await setup.settle(tester);
    final now = cards(tester);
    expect(
      [for (final w in built.whereType<FaceDownCard>()) w.semanticLabel],
      unorderedEquals({
        if (told) 'You',
        for (final MapEntry(:key, :value) in now.entries)
          if (was[key] != value) key,
      }),
      reason: '$what: the cards built are the cards that changed',
    );
    expect(built.whereType<NightFrame>(), isEmpty, reason: what);
    expect(apart(before, screenDrawn(tester)), isNotEmpty, reason: what);
    await expectFresh(tester, what, () => setup.settle(tester));
    semantics.dispose();
  }

  testWidgets('each pick, and Choose', (tester) async {
    await open(tester, 'me_choose_prompt_seer');
    await tap(tester, card('Ben'), 'a friend picked');
    expect(cards(tester)['Ben']!.$1, isTrue);
    await tap(tester, card('Cleo'), 'another instead');
    expect(cards(tester)['Ben']!.$1, isFalse);
    await tap(tester, card('Left'), "a card of the table's instead");
    await tap(tester, card('Right'), 'and a second');
    expect(find.text('Choose 1 more'), findsNothing);
    await tap(tester, card('You'), '"You" instead');
    await tap(tester, card('Dev'), 'a friend again');
    await tap(tester, find.byType(PrimaryButton), 'Choose', told: true);
    expect(find.text('Chosen'), findsOneWidget);
    await setup.close(tester);
  });

  testWidgets('Choose on its way holds the picks', (tester) async {
    await open(tester, 'me_choose_prompt_seer');
    setup.tapsStayOnTheirWay(tester);
    await tap(tester, card('Ben'), 'a friend picked');
    await tap(
      tester,
      find.byType(PrimaryButton),
      'Choose, on its way',
      told: true,
    );
    expect(find.byType(NightBoard), findsOneWidget);
    expect(cards(tester)['Ben']!.$1, isTrue);
    await setup.close(tester);
  });

  testWidgets('the result a Choose brings is on "You"', (tester) async {
    await open(tester, 'me_choose_prompt_seer');
    setup.answerPost('/action/', 'game/choose_submitted_seer');
    await tap(tester, card('Cleo'), 'a friend picked');
    await pressLikeAFinger(tester, find.byType(PrimaryButton));
    for (var i = 0; i < 4; i++) {
      await setup.settle(tester);
    }
    expect(find.textContaining('Cleo\'s card was: Werewolf.'), findsWidgets);
    await expectFresh(tester, 'the look', () => setup.settle(tester));
    await setup.close(tester);
  });

  testWidgets("a sleeper's tap bobs that card and builds no other", (
    tester,
  ) async {
    await open(tester, 'me_choose_prompt_window1_sleeper');
    final names = cards(tester).keys.toList();
    for (final name in [names.first, names.last, names.first]) {
      built.clear();
      await pressLikeAFinger(tester, card(name!));
      await setup.settle(tester);
      expect(
        {for (final w in built.whereType<FaceDownCard>()) w.semanticLabel},
        {name},
      );
      await expectFresh(tester, name, () => setup.settle(tester));
    }
    await setup.close(tester);
  });
}
