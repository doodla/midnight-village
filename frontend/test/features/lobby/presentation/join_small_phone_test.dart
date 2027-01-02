import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';

import '../../../../test_screens/table_fixtures.dart';
import '../../../helpers/table_setup.dart';

// 01 on a small phone (360 x 640): the picture is decoration and gives way
// first, so the way in is on the first screen, whatever the line above the
// buttons says; at large text and with the keyboard up the page scrolls to the
// rest, the field being typed in staying above the keyboard.

const _phone = Size(360, 640);
const _keyboard = 336.0;

void _phoneOf(WidgetTester tester, {double text = 1, Size size = _phone}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Rect _of(WidgetTester tester, String label) =>
    tester.getRect(find.text(label).first);

/// Nothing scrolled: what is on screen is the page as it opens.
double _scrolled(WidgetTester tester) => tester
    .state<ScrollableState>(find.byType(Scrollable).first)
    .position
    .pixels;

void main() {
  const screen = Rect.fromLTWH(0, 0, 360, 640);

  for (final (name, pump) in [
    ('a table closed (a refusal line)', pumpJoinClosed),
    ('a table not sent (the line and its Try again)', pumpStartNotSent),
    ('a fresh phone', pumpJoinFresh),
  ]) {
    testWidgets('$name: Join a table and Start a table are on the first '
        'screen at 360 x 640, text x1', (tester) async {
      _phoneOf(tester);
      await pump(tester);
      expect(_scrolled(tester), 0);
      for (final label in [JoinCopy.joinTable, JoinCopy.startTable]) {
        expect(
          screen.contains(_of(tester, label).topLeft) &&
              screen.contains(_of(tester, label).bottomRight),
          isTrue,
          reason: '"$label" at ${_of(tester, label)}',
        );
      }
    });
  }

  testWidgets('at text x1.6 the way in still fits the first screen at '
      '360 x 640, the numbers under it', (tester) async {
    _phoneOf(tester, text: 1.6);
    await pumpJoinClosed(tester);
    expect(_of(tester, JoinCopy.startTable).bottom, lessThan(640));
    expect(
      _of(tester, JoinCopy.startTable).bottom,
      lessThan(_of(tester, JoinCopy.online.fill({'n': 23})).top),
    );
  });

  for (final text in [1.0, 2.0]) {
    testWidgets('the numbers and the notes line stand clear of the cog in the '
        'corner, and no word of theirs is alone on a line (text x$text)', (
      tester,
    ) async {
      _phoneOf(tester, text: text);
      await pumpJoinClosed(tester);
      final cog = tester.getRect(find.byType(SettingsOpener));
      for (final words in [
        JoinCopy.online.fill({'n': 23}),
        NotesCopy.line,
      ]) {
        final line = find.text(words);
        expect(tester.getRect(line).left, greaterThan(cog.right));
        final drawn = tester.renderObject<RenderParagraph>(
          find.descendant(of: line, matching: find.byType(RichText)),
        );
        final last = drawn.getPositionForOffset(
          Offset(0, drawn.size.height - 1),
        );
        expect(words.substring(last.offset).trim(), contains(' '));
      }
    });
  }

  for (final phone in const [Size(320, 568), Size(360, 560), _phone]) {
    for (final text in [1.0, 2.0]) {
      testWidgets('seated at another table, the notice stands clear of the '
          'cog however far the page is scrolled (${phone.width} x '
          '${phone.height}, text x$text)', (tester) async {
        _phoneOf(tester, text: text, size: phone);
        await pumpJoinLinkElsewhere(tester);
        expect(tester.takeException(), isNull);
        final cog = tester.getRect(find.byType(SettingsOpener));
        final words = _of(tester, BannerCopy.alreadyInLobby);
        expect(words.left, greaterThanOrEqualTo(cog.right));
        final go = _of(tester, BannerCopy.goThere);
        expect(go.left, greaterThan(words.right));
        expect(go.right, lessThanOrEqualTo(phone.width - Space.gutter));
      });
    }
  }

  for (final text in [1.0, 1.6]) {
    testWidgets('with the keyboard up (text x$text) the name field and '
        '"Join a table" stay above it, the numbers a scroll away', (
      tester,
    ) async {
      _phoneOf(tester, text: text);
      await TableSetup.pump(tester, androidWeb: true, keyboard: _keyboard);
      final above = _phone.height - _keyboard;
      expect(
        tester.getRect(find.byType(TextField).first).bottom,
        lessThan(above),
      );
      expect(_of(tester, JoinCopy.joinTable).bottom, lessThan(above));
      // The numbers are in the page, below the form, not pinned over it.
      final online = _of(tester, JoinCopy.online.fill({'n': 23}));
      expect(online.top, greaterThan(_of(tester, JoinCopy.startTable).bottom));
    });
  }
}
