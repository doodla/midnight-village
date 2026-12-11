import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/player_seal.dart';

import '../../../../test_screens/shell_fixtures.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';
import '../../../helpers/truncated_text.dart';

Finder _seal(String name) =>
    find.byWidgetPredicate((w) => w is PlayerSeal && w.name == name);

/// What the name tag that popped up says, all its words.
String _said(WidgetTester tester) => [
  for (final text in tester.widgetList<RichText>(
    find.descendant(of: find.byType(NameTag), matching: find.byType(RichText)),
  ))
    text.text.toPlainText(),
].join(' ');

void main() {
  // A tap on a seal shows that player's name above it, whole, for a glance
  // or until the next tap, one at a time; it sends nothing.
  for (final (screen, sample) in [
    ('04', 'me_look_ready'),
    ('08', 'me_talk_ready'),
    ('09', 'me_voting_unpicked'),
  ]) {
    testWidgets('$screen at ten at 360x640 and text x1.6: a tap on a seal '
        'shows the whole name above it, sends nothing, and goes', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const longest = 'Rosalind Fairweather';
      final shell = await ShellSetup.pump(
        tester,
        sheet.pendingOnly(sheet.tenLong(sheet.recordedMe(sample)), {longest}),
        textScale: 1.6,
      );
      await shell.settle(tester);
      expect(find.byType(NameTag), findsNothing);
      final sent = shell.http.requests.length;

      await pressLikeAFinger(tester, _seal(longest));
      expect(find.byType(NameTag), findsOneWidget);
      expect(_said(tester), longest);
      expect(truncatedText(tester), isEmpty);
      final tag = tester.getRect(find.byType(NameTag));
      final seal = tester.getRect(_seal(longest));
      final disc = Rect.fromCenter(
        center: seal.center,
        width: PlayerSeal.size,
        height: PlayerSeal.size,
      );
      expect(tag.bottom, lessThanOrEqualTo(disc.top));
      expect((Offset.zero & const Size(360, 640)).intersect(tag), tag);
      expect(shell.http.requests.length, sent, reason: 'a tap sends nothing');

      final other = sheet.tenNames[3].$1;
      await pressLikeAFinger(tester, _seal(other));
      expect(find.byType(NameTag), findsOneWidget, reason: 'one at a time');
      expect(_said(tester), other);

      await tester.pump(Motion.glance);
      expect(find.byType(NameTag), findsNothing, reason: 'gone at a glance');

      await pressLikeAFinger(tester, _seal(longest));
      expect(find.byType(NameTag), findsOneWidget);
      await pressAtLikeAFinger(tester, const Offset(2, 2));
      expect(find.byType(NameTag), findsNothing, reason: 'a tap elsewhere');
      expect(shell.http.requests.length, sent, reason: 'a tap sends nothing');
      await shell.close(tester);
    });
  }

  testWidgets('09 at ten: a tap on the seal of a player who left shows '
      '"<name> left"', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpVoteTenOneGone(tester);
    final left = sheet.tenNames[7].$1;
    await pressLikeAFinger(tester, _seal(left));
    expect(_said(tester), '$left ${CommonCopy.left}');
    expect(truncatedText(tester), isEmpty);
    expect(tester.widget<NameTag>(find.byType(NameTag)).gone, isTrue);
  });
}
