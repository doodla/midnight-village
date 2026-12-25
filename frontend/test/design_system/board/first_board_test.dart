import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/board/first_places.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/features/lobby/presentation/notes_line.dart';

import '../../helpers/finger.dart';
import 'first_harness.dart';

const _sizes = [Size(411, 915), Size(360, 640), Size(360, 560)];

Finder get _name => find.byType(TextField).first;
Finder get _code => find.byType(TextField).last;

/// The foot also holds the button's words once more, unseen, for its height.
Finder get _start => find.text(JoinCopy.startTable).hitTestable();
Finder get _join =>
    find.widgetWithText(PrimaryButton, JoinCopy.join).hitTestable();

void main() {
  test('every paper has its place on every phone, over the foot, apart', () {
    for (final size in _sizes) {
      for (final text in [1.0, 2.0]) {
        for (final notice in [false, true]) {
          final places = FirstPlaces(
            size: size,
            foot: 72,
            textScale: text,
            told: true,
            notice: notice,
          );
          final why = '$size, text $text, notice $notice';
          expect(places.scan.height, greaterThan(110), reason: why);
          expect(places.type.width, greaterThan(48), reason: why);
          expect(
            places.scan.bottom,
            lessThanOrEqualTo(places.bottom),
            reason: why,
          );
          expect(places.scan.top, greaterThan(places.name.bottom), reason: why);
          expect(places.type.left, greaterThan(places.scan.right), reason: why);
          expect(
            places.title(0).bottom,
            lessThan(places.name.top),
            reason: why,
          );
        }
      }
    }
  });

  testWidgets('every step says that notes are kept, whole, over the foot', (
    tester,
  ) async {
    for (final size in _sizes) {
      for (final text in [1.0, 2.0]) {
        for (final page in [
          FirstHarness(textScale: text),
          FirstHarness(name: 'Maya', openCode: true, textScale: text),
          FirstHarness(name: 'Maya', code: 'W3XF7K', textScale: text),
        ]) {
          final why = '$size, text $text';
          await page.pump(tester, size: size);
          final line = tester.getRect(find.byType(NotesLine));
          expect(line.height, greaterThanOrEqualTo(48), reason: why);
          final words = tester.getRect(find.text(NotesCopy.line));
          expect(line.expandToInclude(words), line, reason: why);
          for (final paper in [ScanCopy.scan, JoinCopy.startTable]) {
            for (final other in find.text(paper).hitTestable().evaluate()) {
              final at = tester.getRect(find.byWidget(other.widget));
              expect(at.overlaps(line), isFalse, reason: '$why, $paper');
            }
          }
          await tester.pumpWidget(const SizedBox.shrink());
        }
      }
    }
  });

  testWidgets('without a name the ways ask for it, and nothing is sent', (
    tester,
  ) async {
    final page = FirstHarness();
    await page.pump(tester);
    await pressLikeAFinger(tester, find.text(ScanCopy.scan));
    await pressLikeAFinger(tester, _start);
    await tester.pump(const Duration(seconds: 1));
    expect(page.asked, isEmpty);
    expect(tester.widget<TextField>(_name).focusNode!.hasFocus, isTrue);
  });

  testWidgets('with a name: scan opens the camera, start makes a table', (
    tester,
  ) async {
    final page = FirstHarness(name: 'Maya');
    await page.pump(tester);
    await pressLikeAFinger(tester, find.text(ScanCopy.scan));
    await pressLikeAFinger(tester, _start);
    expect(page.asked, ['scan', 'start Maya']);
  });

  testWidgets('the sixth letter joins, once', (tester) async {
    final page = FirstHarness(name: 'Maya');
    await page.pump(tester);
    await pressLikeAFinger(tester, find.text(ScanCopy.typeCode));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(_code, 'w3xf7');
    await tester.pump();
    expect(page.asked, isEmpty);
    await tester.enterText(_code, 'w3xf7k');
    await tester.pump();
    expect(page.asked, ['join Maya W3XF7K']);
  });

  testWidgets('a whole code without a name asks for the name and stays; Join '
      'then sends both', (tester) async {
    final page = FirstHarness(openCode: true);
    await page.pump(tester);
    await tester.enterText(_code, 'W3XF7K');
    await tester.pump();
    expect(page.asked, isEmpty);
    expect(tester.widget<TextField>(_name).focusNode!.hasFocus, isTrue);
    await tester.enterText(_name, 'Maya');
    await tester.pump(const Duration(milliseconds: 400));
    await pressLikeAFinger(tester, _join);
    expect(page.asked, ['join Maya W3XF7K']);
  });

  testWidgets('a refused code is said under it, over the keyboard, with no '
      'button to ask again as it stands', (tester) async {
    for (final size in _sizes) {
      final page = FirstHarness(
        name: 'Maya',
        openCode: true,
        draftCode: 'W3XF7K',
        keyboard: 300,
        banner: BannerCopy.lobbyNotFound,
      );
      await page.pump(tester, size: size);
      expect(_join, findsNothing);
      final said = tester.getRect(find.text(BannerCopy.lobbyNotFound));
      expect(said.bottom, lessThan(size.height - 300), reason: '$size');
      expect(tester.getRect(_name).top, greaterThanOrEqualTo(0));
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets("a table's link needs a name and Join, over the keyboard", (
    tester,
  ) async {
    for (final size in _sizes) {
      final page = FirstHarness(code: 'W3XF7K', keyboard: 300);
      await page.pump(tester, size: size);
      expect(find.text(ScanCopy.scan), findsNothing);
      expect(_start, findsNothing);
      expect(tester.getRect(_join).bottom, lessThan(size.height - 300));
      await tester.enterText(_name, 'Maya');
      await tester.pump();
      await pressLikeAFinger(tester, _join);
      expect(page.asked, ['join Maya W3XF7K'], reason: '$size');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('a lost tap is a paper by the lamp that tries again', (
    tester,
  ) async {
    final page = FirstHarness(
      name: 'Maya',
      banner: BannerCopy.offline,
      retry: true,
    );
    await page.pump(tester);
    expect(find.text(BannerCopy.offline), findsNothing);
    expect(find.bySemanticsLabel(BannerCopy.offline), findsOneWidget);
    await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
    expect(page.asked, ['retry']);
  });
}
