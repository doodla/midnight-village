import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/press.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';

import '../../helpers/finger.dart';
import '../../helpers/pump_skinned.dart';

void main() {
  final button = find.byType(PrimaryButton);
  var pressed = 0;
  setUp(() => pressed = 0);

  Future<void> show(
    WidgetTester tester,
    PrimaryButton button, {
    double textScale = 1,
  }) => pumpSkinned(
    tester,
    MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Center(child: SizedBox(width: 296, child: button)),
    ),
  );

  PrimaryButton vote(ButtonTap tap) => PrimaryButton(
    label: VoteCopy.voteFor.fill({'name': 'Cleo'}),
    tap: tap,
    onPressed: () => pressed++,
  );

  double down(WidgetTester tester) => tester
      .widget<PressLayer>(
        find.descendant(of: button, matching: find.byType(PressLayer)),
      )
      .press
      .value;

  testWidgets('sending: down, its own words, no tap taken; a screen reader '
      'hears it work and gets no button to press', (tester) async {
    final reader = tester.ensureSemantics();
    await show(tester, vote(ButtonTap.sending));
    expect(down(tester), 1);
    expect(find.text('Vote for Cleo'), findsOneWidget);
    await pressLikeAFinger(tester, button);
    expect(pressed, 0);
    final node = tester.getSemantics(button);
    expect(node.label, 'Vote for Cleo');
    expect(node.value, SpokenCopy.working);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    reader.dispose();
  });

  testWidgets('lost: up, "Try again", said with what it does; a tap acts', (
    tester,
  ) async {
    final reader = tester.ensureSemantics();
    await show(tester, vote(ButtonTap.lost));
    expect(down(tester), 0);
    expect(find.text(BannerCopy.tryAgain), findsOneWidget);
    expect(find.text('Vote for Cleo'), findsNothing);
    final node = tester.getSemantics(button);
    expect(node.label, 'Try again, vote for Cleo');
    expect(node.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
    await pressLikeAFinger(tester, button);
    expect(pressed, 1);

    await show(tester, vote(ButtonTap.sendingAgain));
    await tester.pump(Motion.settle);
    expect(down(tester), 1);
    expect(find.text(BannerCopy.tryAgain), findsOneWidget);
    await pressLikeAFinger(tester, button);
    expect(pressed, 1);
    reader.dispose();
  });

  testWidgets('its box is the same at every step, at every text size, where '
      'the words after it are told', (tester) async {
    final words = VoteCopy.voteFor.fill({
      'name': 'Rosalind Fairweather-Okonkwo',
    });
    for (final scale in [1.0, 1.6, 2.0]) {
      Size? first;
      for (final tap in ButtonTap.values) {
        await show(
          tester,
          textScale: scale,
          PrimaryButton(label: words, tap: tap, onPressed: () {}),
        );
        first ??= tester.getSize(button);
        expect(tester.getSize(button), first, reason: '$tap, x$scale');
      }
      await show(
        tester,
        textScale: scale,
        PrimaryButton.done(
          label: VoteCopy.progress.fill({'d': '1', 'n': '5'}),
          roomFor: words,
        ),
      );
      expect(tester.getSize(button), first, reason: 'done, x$scale');
    }
  });
}
