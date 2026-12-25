import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/player_row.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sheet_scaffold.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';
import 'package:midnight_village/features/settings/presentation/settings_sheet.dart';

import '../../helpers/finger.dart';
import '../../helpers/screen_sweep.dart';
import '../../helpers/table_setup.dart';

// 02 has two sheets a player opens themselves: their name's, and the
// settings'. One is up at a time, whatever the fingers do.

final _cog = find.byType(SettingsOpener);
final _settings = find.byType(SettingsSheet);
final _name = find.byType(SheetScaffold);
final _own = find.byWidgetPredicate((w) => w is PlayerRow && w.own);

Future<TableSetup> _at02(WidgetTester tester, {String viewer = 'Ana'}) async {
  tester.view.devicePixelRatio = 1;
  sweepPhone(tester, sweepSizes.first);
  addTearDown(tester.view.reset);
  return TableSetup.pump(
    tester,
    lobby: v2Lobby('detail_auto_deck_5'),
    viewer: viewer,
    realAuth: true,
  );
}

Future<void> _frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    tester.binding.scheduleFrame();
    await tester.pump(fingerFrame);
  }
}

void main() {
  for (final viewer in ['Ana', 'Ben']) {
    for (final keyboard in [0.0, 336.0]) {
      testWidgets("$viewer's name sheet, keyboard $keyboard: the cog is under "
          'it and takes no press', (tester) async {
        final s = await _at02(tester, viewer: viewer);
        final cog = tester.getCenter(_cog);
        await pressLikeAFinger(tester, _own);
        s.keyboard.value = keyboard;
        await s.settle(tester);
        expect(_name, findsOneWidget);
        expect(_cog.hitTestable(), findsNothing);
        await pressAtLikeAFinger(tester, cog);
        await s.settle(tester);
        expect(_settings, findsNothing);
      });
    }

    testWidgets("$viewer's settings open: a double tap on their own name "
        'closes them and opens nothing', (tester) async {
      final s = await _at02(tester, viewer: viewer);
      final own = tester.getCenter(_own);
      await pressLikeAFinger(tester, _cog);
      await s.settle(tester);
      expect(_settings, findsOneWidget);
      await pressAtLikeAFinger(tester, own);
      await _frames(tester, 5);
      await pressAtLikeAFinger(tester, own);
      await s.settle(tester);
      expect(_settings, findsNothing);
      expect(_name, findsNothing);
    });
  }

  for (final cogFirst in [true, false]) {
    for (final apart in [0, 1, 4]) {
      testWidgets('a finger on each, the ${cogFirst ? 'cog' : 'name'} let go '
          'first, $apart frames apart: one sheet', (tester) async {
        final s = await _at02(tester);
        final cog = await tester.startGesture(
          tester.getCenter(_cog),
          pointer: 7,
        );
        final own = await tester.startGesture(
          tester.getCenter(_own),
          pointer: 8,
        );
        await _frames(tester, fingerFrames);
        final (first, second) = cogFirst ? (cog, own) : (own, cog);
        await first.up();
        await _frames(tester, apart);
        await second.up();
        await s.settle(tester);
        expect(_settings.evaluate().length + _name.evaluate().length, 1);
      });
    }
  }

  testWidgets('a screen reader opens the settings as soon as the name sheet '
      'is gone, a finger a moment after', (tester) async {
    final semantics = tester.ensureSemantics();
    final s = await _at02(tester);
    final cog = tester.getCenter(_cog);
    Future<void> closeName() async {
      await pressLikeAFinger(tester, _own);
      await s.settle(tester);
      await pressLikeAFinger(
        tester,
        find.descendant(of: _name, matching: find.byType(PrimaryButton)),
      );
    }

    await closeName();
    await _frames(tester, 15);
    expect(_name, findsNothing);
    tester.semantics.tap(find.semantics.byLabel(SettingsCopy.spoken).first);
    await s.settle(tester);
    expect(_settings, findsOneWidget);
    await pressAtLikeAFinger(tester, cog);
    await s.settle(tester);
    expect(_settings, findsNothing);

    await closeName();
    await _frames(tester, 25);
    await pressAtLikeAFinger(tester, cog);
    await s.settle(tester);
    expect(_settings, findsOneWidget);
    semantics.dispose();
  });

  for (final wait in [2, 5, 8, 12]) {
    testWidgets('the name sheet closed over the cog, tapped again $wait frames '
        'later: no settings', (tester) async {
      final s = await _at02(tester);
      final cog = tester.getRect(_cog);
      await pressLikeAFinger(tester, _own);
      await s.settle(tester);
      final done = tester.getRect(
        find.descendant(of: _name, matching: find.byType(PrimaryButton)),
      );
      final both = done.intersect(cog);
      expect(both.width > 0 && both.height > 0, isTrue, reason: '$done $cog');
      await pressAtLikeAFinger(tester, both.center);
      await _frames(tester, wait);
      await pressAtLikeAFinger(tester, both.center);
      await s.settle(tester);
      expect(_name, findsNothing);
      expect(_settings, findsNothing);
    });
  }
}
