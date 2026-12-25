import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/end_pieces.dart'
    show Check;
import 'package:midnight_village/design_system/feel/press.dart';
import 'package:midnight_village/design_system/primitives/pending.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/presentation/end/bold_end_banner.dart';
import 'package:midnight_village/features/game/presentation/end/bold_end_cards.dart';
import 'package:midnight_village/features/game/presentation/end/bold_end_foot.dart';
import 'package:midnight_village/features/game/presentation/end/bold_end_names.dart';
import 'package:midnight_village/features/game/presentation/end/bold_end_rope.dart';
import 'package:midnight_village/features/game/presentation/end/end_foot.dart'
    show EndAct;

import '../../../helpers/finger.dart';
import '../domain/end_bold_cases.dart';
import 'bold_end_harness.dart';

// The end at rest on the painted board: whatever the phone, the reader's text
// size and the table, every name is whole and no words are too small.

Finder _all(Type type) => find.byType(type, skipOffstage: false);

/// Every text on the page with its size and the box it is drawn in.
List<({String text, double size, Rect at})> _texts(WidgetTester tester) => [
  for (final element in find.byType(RichText, skipOffstage: false).evaluate())
    () {
      final drawn = element.renderObject! as RenderParagraph;
      return (
        text: drawn.text.toPlainText(),
        size: drawn.textScaler.scale(drawn.text.style!.fontSize!),
        at: MatrixUtils.transformRect(
          drawn.getTransformTo(null),
          Offset.zero & drawn.size,
        ),
      );
    }(),
];

EndCase _case(String number) =>
    endCases.firstWhere((c) => c.name.startsWith('$number '));

void main() {
  for (final size in const [Size(320, 568), Size(360, 640), Size(411, 915)]) {
    for (final scale in const [1.0, 1.3, 1.6]) {
      final phone = '${size.width.round()}x${size.height.round()} at $scale';
      testWidgets('$phone: names whole, words large enough, nothing past the '
          'screen', (tester) async {
        for (var count = 3; count <= 10; count++) {
          for (final names in const [boldNames, longBoldNames]) {
            for (final host in [true, false]) {
              final end = BoldEndHarness(
                boldTableOf(count, names: names),
                host: host,
                hostName: host ? null : names.first,
                textScale: scale,
                marks: EndMarks(again: {1, if (!host) count}, left: const {2}),
              );
              await end.pump(tester, size: size);
              final why = '$count friends, ${names.first}, host $host';
              expect(tester.takeException(), isNull, reason: why);

              final papers = tester.widgetList<BoldEndName>(_all(BoldEndName));
              expect(papers, hasLength(count), reason: why);
              for (final (i, paper) in papers.indexed) {
                final name = i == count - 1 ? 'You' : names[i];
                expect(
                  paper.place.lines.join().replaceAll(' ', ''),
                  name.replaceAll(' ', ''),
                  reason: why,
                );
                expect(paper.place.textSize, greaterThanOrEqualTo(14));
              }
              final foot = tester.widget<BoldEndFoot>(_all(BoldEndFoot)).plan;
              expect(
                foot.starts.size,
                lessThan(foot.againText.size),
                reason: why,
              );
              final page = (Offset.zero & size).inflate(0.5);
              for (final text in _texts(tester)) {
                final what = '"${text.text}" $why ${text.at}';
                expect(text.size, greaterThanOrEqualTo(12), reason: what);
                expect(page.contains(text.at.topLeft), isTrue, reason: what);
                expect(
                  page.contains(text.at.bottomRight),
                  isTrue,
                  reason: what,
                );
              }
              final banner = tester.widget<BoldEndBanner>(_all(BoldEndBanner));
              final words = tester.getSize(
                find.descendant(
                  of: _all(BoldEndBanner),
                  matching: _all(RichText),
                  skipOffstage: false,
                ),
              );
              expect(
                words.width,
                lessThanOrEqualTo(banner.plan.words.width + 0.5),
                reason: why,
              );
              expect(
                words.height,
                lessThanOrEqualTo(banner.plan.words.height + 0.5),
                reason: why,
              );
              final cards = tester
                  .widgetList<BoldEndCard>(_all(BoldEndCard))
                  .map((card) => card.card)
                  .toList();
              for (final ring in tester.widgetList<BoldEndRing>(
                _all(BoldEndRing),
              )) {
                for (final card in cards.take(3)) {
                  final under = card.word.deflate(1).overlaps(ring.rope.ring);
                  expect(under, isFalse, reason: '${card.role} $why');
                }
              }
              for (final sprig in _all(BoldEndSprig).evaluate()) {
                final box = tester.getRect(
                  find.byWidget(sprig.widget, skipOffstage: false),
                );
                for (final card in cards.skip(3)) {
                  if (!card.box.overlaps(box)) continue;
                  final on = card.word.deflate(1).overlaps(box);
                  expect(on, isFalse, reason: '${card.role} $why');
                }
              }
              for (final element in _all(Pressable).evaluate()) {
                final box = element.size!;
                expect(box.width, greaterThanOrEqualTo(44), reason: why);
                expect(box.height, greaterThanOrEqualTo(44), reason: why);
              }
            }
          }
        }
      });
    }
  }

  testWidgets('the rope, the hole and the sprig are on the cards the rules '
      'say', (tester) async {
    for (final game in endCases) {
      final end = BoldEndHarness(game);
      await end.pump(tester, size: const Size(360, 640));
      expect(
        _all(BoldEndRing).evaluate(),
        hasLength(game.hanged.length),
        reason: game.name,
      );
      expect(
        _all(BoldEndStrip).evaluate(),
        hasLength(game.hanged.length),
        reason: game.name,
      );
      expect(
        tester
            .widgetList<BoldEndCard>(_all(BoldEndCard))
            .where((card) => card.hole != null),
        hasLength(game.shot.length),
        reason: game.name,
      );
      expect(
        _all(BoldEndSprig).evaluate(),
        hasLength(game.winners.length),
        reason: game.name,
      );
    }
  });

  testWidgets('who won keeps to one line of the banner', (tester) async {
    for (final size in const [Size(360, 640), Size(411, 915)]) {
      for (final game in endCases) {
        final end = BoldEndHarness(game);
        await end.pump(tester, size: size);
        final banner = tester.widget<BoldEndBanner>(_all(BoldEndBanner));
        final said = banner.plan.text.lines.last;
        expect(said, matches(RegExp(r'^[A-Z]')), reason: '${game.name}: $said');
      }
    }
  });

  testWidgets('the foot does what it says, for the host and for a guest', (
    tester,
  ) async {
    const phone = Size(360, 640);
    final host = BoldEndHarness(_case('16c'));
    await host.pump(tester, size: phone, pictures: true);
    expect(find.text('You start'), findsOneWidget);
    await pressLikeAFinger(tester, find.text('Leave'));
    await pressLikeAFinger(tester, find.text('What\nhappened'));
    await pressLikeAFinger(tester, find.text('Play again'));
    expect(host.taps, ['leave', 'story true', 'play again']);

    final guest = BoldEndHarness(_case('16c'), host: false, hostName: 'Ann');
    await guest.pump(tester, size: phone, pictures: true);
    expect(find.text('Ann starts'), findsOneWidget);
    await pressLikeAFinger(tester, find.text('Play again'));
    expect(guest.taps, ['mark']);
    guest
      ..marks = const EndMarks(again: {5})
      ..newGame = true;
    await tester.pumpWidget(guest.build());
    expect(find.byType(Check), findsOneWidget);
    expect(find.text('Go again'), findsOneWidget);
    await pressLikeAFinger(tester, find.text('Play again'));
    expect(guest.taps, ['mark', 'mark']);
  });

  testWidgets('a request on its way takes no second tap, and a lost one is '
      'said', (tester) async {
    final end = BoldEndHarness(_case('16c'), busy: EndAct.leave);
    await end.pump(tester, size: const Size(360, 640), pictures: true);
    await pressLikeAFinger(tester, find.text('Leave'));
    expect(end.taps, isEmpty);
    end
      ..busy = null
      ..failure = RequestFailure.notSent;
    await tester.pumpWidget(end.build());
    await tester.pump(const Duration(seconds: 1));
    await pressLikeAFinger(
      tester,
      find.bySemanticsLabel(RegExp('Try again')).first,
    );
    expect(end.taps, ['try again']);
  });

  testWidgets('the cog is there where there are settings', (tester) async {
    final end = BoldEndHarness(_case('16c'), settings: true);
    await end.pump(tester, size: const Size(360, 640), pictures: true);
    await pressLikeAFinger(tester, find.bySemanticsLabel('Settings'));
    expect(end.taps, ['settings']);
  });

  testWidgets('a screen reader hears the banner, then everyone in seat order, '
      'then the center cards', (tester) async {
    final heard = tester.ensureSemantics();
    final end = BoldEndHarness(_case('12'));
    await end.pump(tester, size: const Size(411, 915), pictures: true);
    final said = [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        if (node.label.isNotEmpty) node.label,
    ];
    int at(Pattern words) => said.indexWhere((s) => s.contains(words));
    expect(said.first, startsWith('Ann and Ben were hanged. Ann shot Cat.'));
    final order = [
      at('Ann. Hunter. Hanged.'),
      at('Ben. Villager. Hanged.'),
      at("Cat, Ann's pick."),
      at('Dan. Werewolf. Won.'),
      at('Eve, you. Seer.'),
      at('Center cards: Werewolf, Drunk, Villager.'),
    ];
    expect(order, everyElement(greaterThan(0)), reason: '$said');
    expect(order, orderedEquals([...order]..sort()), reason: '$said');
    expect(said, contains('Leave'));
    heard.dispose();
  });
}
