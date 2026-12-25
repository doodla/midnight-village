import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';

import '../../test_screens/dawn_fixtures.dart';

// The night's card over the talk may lie there for minutes (the Insomniac's
// waits for a touch): the talk's title and clock over it, and "Ready to vote"
// under it, stay whole.
void main() {
  const cards = {
    'the Robber\'s, carried over': pumpTalkCardCarried,
    'the Robber\'s, still to come': pumpTalkCardRobber,
    'the Drunk\'s': pumpTalkCardDrunk,
    'the Insomniac\'s': pumpTalkCardInsomniac,
    'the Minion\'s, tapped open': pumpTalkCardMinion,
    'a Doppelganger\'s with two center cards': pumpTalkCardDoppelgangerSeer,
  };
  for (final MapEntry(key: who, value: pump) in cards.entries) {
    for (final size in const [
      Size(360, 640),
      Size(320, 568),
      Size(390, 664),
      Size(411, 844),
      Size(1180, 820),
    ]) {
      for (final text in const [1.0, 1.3, 2.0]) {
        testWidgets('$who lies clear of the clock and Ready at '
            '${size.width.round()}x${size.height.round()}, text $text', (
          tester,
        ) async {
          _phone(tester, size, text);
          await pump(tester);
          final card = tester.getRect(find.byType(HeldFace));
          final clock = tester.getRect(find.byType(ClockBanner));
          final ready = tester.getRect(find.byType(PrimaryButton).last);
          expect(card.top, greaterThanOrEqualTo(clock.bottom));
          expect(card.bottom, lessThanOrEqualTo(ready.top));
          expect(card.center.dx, size.width / 2);
        });
      }
    }
  }

  // Whoever sees the phone from the side cannot tell a Werewolf by the size or
  // the place of the card.
  for (final size in const [Size(320, 568), Size(360, 640), Size(411, 844)]) {
    testWidgets('it is as large, and lies as high, for a Werewolf as for a '
        'Mason and a Minion at ${size.width.round()}x${size.height.round()}', (
      tester,
    ) async {
      _phone(tester, size, 1);
      final cards = <String, Rect>{};
      for (final role in ['werewolf_pack', 'mason', 'minion']) {
        await tester.pumpWidget(const SizedBox());
        await pumpTalkCardLooked(tester, role);
        cards[role] = tester.getRect(find.byType(HeldFace));
      }
      expect(cards.values.toSet(), hasLength(1), reason: '$cards');
    });
  }
}

void _phone(WidgetTester tester, Size size, double text) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
}
