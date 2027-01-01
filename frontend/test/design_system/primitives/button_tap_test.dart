import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/press.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';

import '../../helpers/finger.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/truncated_text.dart';

void main() {
  final button = find.byType(PrimaryButton);
  var pressed = 0;
  setUp(() => pressed = 0);

  Future<void> show(
    WidgetTester tester,
    PrimaryButton button, {
    double textScale = 1,
    double width = 296,
  }) => pumpSkinned(
    tester,
    MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Center(
        child: SizedBox(width: width, child: button),
      ),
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

  testWidgets(
    'a slow answer keeps its name, announces progress once and clears immediately',
    (tester) async {
      final reader = tester.ensureSemantics();
      PrimaryButton at(ButtonTap tap) => PrimaryButton(
        label: VoteCopy.voteFor.fill({'name': 'Cleo'}),
        detail: '2 of 5 voted',
        roomForDetail: true,
        againNames: true,
        tap: tap,
        onPressed: () => pressed++,
      );
      for (final state in [ButtonTap.sending, ButtonTap.sendingAgain]) {
        await show(tester, at(state));
        await tester.pump(const Duration(milliseconds: 900));
        expect(find.text(BannerCopy.confirming), findsNothing);
        await show(tester, at(state));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text(BannerCopy.confirming), findsOneWidget);
        expect(find.text('Vote for Cleo'), findsOneWidget);
        final node = tester.getSemantics(button);
        expect(node.label, 'Vote for Cleo');
        expect(node.value, BannerCopy.confirming);
        expect(node.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
        await pressLikeAFinger(tester, button);
        expect(pressed, 0);
        await show(tester, at(ButtonTap.rest));
        expect(find.text(BannerCopy.confirming), findsNothing);
        expect(find.text('2 of 5 voted'), findsOneWidget);
      }
      await show(tester, at(ButtonTap.sending));
      await tester.pump(const Duration(milliseconds: 250));
      await show(tester, at(ButtonTap.rest));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text(BannerCopy.confirming), findsNothing);
      reader.dispose();
    },
  );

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

  for (final (where, room) in [('06', false), ('09', true)]) {
    testWidgets('$where, lost: "Try again" over what it sends, the whole name '
        'at its full size, in the box it had, at every text size', (
      tester,
    ) async {
      for (final words in [
        VoteCopy.voteFor.fill({'name': 'Cleo'}),
        VoteCopy.voteFor.fill({'name': VoteCopy.noOneInLine}),
        VoteCopy.changeTo.fill({'name': 'Rosalind Fairweather'}),
        // The longest a name can be, and in one word.
        VoteCopy.changeTo.fill({'name': 'Maximilianalexandros'}),
        NightCopy.see.fill({
          'cards': '${NightCopy.middle}, ${NightCopy.right}',
        }),
      ]) {
        for (final scale in [1.0, 1.3, 1.6, 2.0]) {
          final why = '$words, x$scale';
          PrimaryButton at(ButtonTap tap) => PrimaryButton(
            label: words,
            tap: tap,
            detail: room ? VoteCopy.progress.fill({'d': '3', 'n': '5'}) : null,
            roomForDetail: room,
            roomForMark: room,
            againNames: true,
            onPressed: () {},
          );
          await show(tester, textScale: scale, at(ButtonTap.rest));
          final box = tester.getRect(button);
          for (final tap in ButtonTap.values) {
            await show(tester, textScale: scale, at(tap));
            expect(tester.getSize(button), box.size, reason: '$tap, $why');
            if (tap.held) {
              await tester.pump(const Duration(seconds: 1));
              expect(find.text(BannerCopy.confirming), findsOneWidget);
              expect(find.text(words), findsOneWidget);
              expect(
                tester.getSize(button),
                box.size,
                reason: 'slow $tap, $why',
              );
            }
          }
          await show(tester, textScale: scale, at(ButtonTap.lost));
          await tester.pump(Motion.settle);
          expect(find.text('3 of 5 voted'), findsNothing);
          final again = tester.getRect(find.text(BannerCopy.tryAgain));
          final name = tester.getRect(find.text(words));
          expect(name.top, greaterThanOrEqualTo(again.bottom), reason: why);
          expect(box.contains(name.bottomRight), isTrue, reason: why);
          expect(
            tester.widget<Text>(find.text(words)).style!.fontSize,
            ReadingFloor.caption,
            reason: 'not set smaller: $why',
          );
          expect(tester.takeException(), isNull, reason: why);
        }
      }
    });
  }

  testWidgets('one that is on, lost: still down with its check, what a tap '
      'asks for under "Try again" and no count; a screen reader hears it '
      'pressed', (tester) async {
    PrimaryButton on(ButtonTap tap) => PrimaryButton.on(
      label: TalkCopy.readyToVote,
      detail: CommonCopy.progress.fill({'d': '1', 'n': '5'}),
      roomForDetail: true,
      roomForMark: true,
      tap: tap,
      tries: TalkCopy.takeBack,
      onPressed: () => pressed++,
    );
    await show(tester, on(ButtonTap.rest));
    final box = tester.getSize(button);
    final mark = find.descendant(of: button, matching: find.byType(Icon));
    expect(mark, findsOneWidget);
    for (final tap in [ButtonTap.lost, ButtonTap.sendingAgain]) {
      await show(tester, on(tap));
      expect(find.text(BannerCopy.tryAgain), findsOneWidget);
      expect(find.text('Take it back'), findsOneWidget);
      expect(find.text('1 of 5 ready'), findsNothing);
      expect(mark, findsOneWidget);
      expect(down(tester), 1);
      expect(tester.getSize(button), box);
      final node = tester.getSemantics(button);
      expect(node.label, 'Try again, take it back');
      expect(node.value, tap.held ? SpokenCopy.working : SpokenCopy.isPressed);
    }
    await show(tester, on(ButtonTap.lost));
    await pressLikeAFinger(tester, button);
    expect(pressed, 1);
  });

  testWidgets('a finger that came down while the tap was on its way sends '
      'nothing when it lifts on "Try again", up or down', (tester) async {
    for (final on in [false, true]) {
      for (final tap in [ButtonTap.sending, ButtonTap.sendingAgain]) {
        PrimaryButton ready(ButtonTap tap) => on
            ? PrimaryButton.on(
                label: TalkCopy.readyToVote,
                tap: tap,
                tries: TalkCopy.takeBack,
                onPressed: () => pressed++,
              )
            : PrimaryButton(
                label: TalkCopy.readyToVote,
                stays: true,
                tap: tap,
                onPressed: () => pressed++,
              );
        await show(tester, ready(tap));
        final finger = await tester.startGesture(tester.getCenter(button));
        await tester.pump(Motion.press);
        await show(tester, ready(ButtonTap.lost));
        await finger.up();
        await tester.pump(Motion.press * 2);
        expect(pressed, 0, reason: 'on: $on, $tap');
        expect(down(tester), closeTo(on ? 1 : 0, 0.001));
        await tester.pumpWidget(const SizedBox());
      }
    }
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

  testWidgets('a Ready that stays down reads whole in three fifths of a small '
      'phone at 200% text, its box the same at every step', (tester) async {
    for (final (words, size) in [
      (CardCopy.ready, ButtonSize.large),
      (TalkCopy.readyToVote, ButtonSize.regular),
    ]) {
      final count = CommonCopy.progress.fill({'d': '10', 'n': '10'});
      PrimaryButton up(ButtonTap tap) => PrimaryButton(
        label: words,
        size: size,
        detail: count,
        roomForDetail: true,
        roomForMark: true,
        stays: true,
        tap: tap,
        onPressed: () {},
      );
      PrimaryButton on(ButtonTap tap) => PrimaryButton.on(
        label: words,
        size: size,
        detail: count,
        roomForDetail: true,
        roomForMark: true,
        tap: tap,
        tries: TalkCopy.takeBack,
        onPressed: () {},
      );
      final steps = {
        'up': up(ButtonTap.rest),
        'on its way': up(ButtonTap.sending),
        'done': PrimaryButton.done(
          label: words,
          size: size,
          detail: count,
          roomForDetail: true,
          roomForMark: true,
          stays: true,
        ),
        'on': on(ButtonTap.rest),
        'on, on its way': on(ButtonTap.sending),
        'on, lost': on(ButtonTap.lost),
      };
      final boxes = <Size>{};
      for (final MapEntry(key: step, value: ready) in steps.entries) {
        await show(tester, ready, textScale: 2, width: 216);
        await tester.pumpAndSettle();
        boxes.add(tester.getSize(button));
        expect(truncatedText(tester), isEmpty, reason: '$words $step');
        expect(tester.takeException(), isNull);
        final box = tester.getRect(button);
        for (final text in find.byType(RichText).evaluate()) {
          final at = tester.getRect(find.byWidget(text.widget));
          expect(box.expandToInclude(at), box, reason: '$words $step');
        }
      }
      expect(boxes, hasLength(1), reason: words);
    }
  });
}
