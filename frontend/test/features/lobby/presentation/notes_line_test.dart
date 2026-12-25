import 'dart:io';
import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/text_action.dart';
import 'package:midnight_village/features/lobby/presentation/notes_line.dart';

import '../../../../test_screens/table_fixtures.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/lib_scan.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/table_setup.dart';

// Players are told that notes are kept before their first game: every phone
// passes 01, a guest from a table's link too; and a tap says what is in them.
void main() {
  for (final (how, open) in [
    ('on a new phone', pumpJoinFresh),
    ('from a table\'s link', pumpJoinLink),
  ]) {
    testWidgets('01 $how says that notes are kept; a tap opens what is in '
        'them, and it closes', (tester) async {
      await open(tester);
      final line = find.byType(NotesLine);
      expect(
        find.descendant(of: line, matching: find.text(NotesCopy.line)),
        findsOneWidget,
      );
      expect(
        tester.getSize(line).height,
        greaterThanOrEqualTo(TextAction.minTap),
      );

      await pressLikeAFinger(tester, line);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      for (final words in [
        NotesCopy.kept,
        NotesCopy.neverKept,
        NotesCopy.why,
      ]) {
        expect(find.text(words), findsOneWidget);
      }
      final name = tester.widget<EditableText>(find.byType(EditableText).first);
      expect(name.focusNode.hasFocus, isFalse, reason: 'no keyboard over it');

      await pressLikeAFinger(tester, find.text(RoleSheetCopy.close));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(NotesCopy.kept), findsNothing);
    });
  }

  test('every first page that asks for a name is one checked for the line', () {
    // 01 (home and a table's link): above. A scanned link's page, before the
    // app: launcher_resources_test.dart. A new one says it too: check it there.
    final asks = [
      for (final file in libFiles())
        if (!file.path.contains('/copy/') &&
            file.text.contains('JoinCopy.nameHint'))
          file.path,
      for (final file in Directory('web').listSync())
        if (file is File &&
            file.path.endsWith('.html') &&
            file.readAsStringSync().contains(JoinCopy.nameHint))
          file.path,
    ];
    expect(asks, [
      'lib/features/lobby/presentation/name_field.dart',
      'web/index.html',
    ]);
  });

  void phone(WidgetTester tester, Size size) {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
  }

  double top(WidgetTester tester, String words) =>
      tester.getTopLeft(find.text(words)).dy;

  /// Where the rows of [words] are drawn: their box may be taller.
  Rect rows(WidgetTester tester, String words) {
    final text = tester.renderObject<RenderParagraph>(find.text(words));
    return text
        .getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: words.length),
          boxHeightStyle: BoxHeightStyle.max,
        )
        .map((row) => row.toRect().shift(text.localToGlobal(Offset.zero)))
        .reduce((a, b) => a.expandToInclude(b));
  }

  testWidgets('Back closes the slip and stays on 01', (tester) async {
    await pumpJoinFresh(tester);
    await pressLikeAFinger(tester, find.byType(NotesLine));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(NotesCopy.kept), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(NotesCopy.kept), findsNothing);
    expect(find.byType(NotesLine), findsOneWidget);
  });

  for (final (size, scale, start) in [
    (const Size(360, 640), 1.0, 498.5),
    (const Size(360, 640), 1.6, null),
    (const Size(393, 852), 1.5, null),
  ]) {
    testWidgets('at ${size.width.round()} wide, text $scale, nothing on 01 '
        'moves when the numbers land', (tester) async {
      phone(tester, size);
      late HeldReplies online, last;
      final setup = await TableSetup.pump(
        tester,
        signedInAs: 'Ben',
        lastWon: true,
        online: 23,
        textScale: scale,
        timesOut: false,
        before: (s) {
          online = s.http.hold(method: 'GET', path: '/stats/online/');
          last = s.http.hold(method: 'GET', path: '/onuw/me/recent-games/');
        },
      );
      final before = top(tester, JoinCopy.startTable);
      // Where it stood before 01 had the line: its reach costs no height.
      if (start != null) expect(before, start);
      online.releaseAll();
      await setup.settle(tester);
      expect(top(tester, JoinCopy.startTable), before);
      last.releaseAll();
      await setup.settle(tester);
      expect(find.text(JoinCopy.lastWon), findsOneWidget);
      expect(top(tester, JoinCopy.startTable), before);
    });
  }

  // Beside "Get the app" the numbers' column is so narrow that larger text
  // breaks their words into rows.
  for (final (width, scale) in [
    (320.0, 2.0),
    (360.0, 1.6),
    (360.0, 1.85),
    (375.0, 1.0),
    (375.0, 1.5),
    (375.0, 1.775),
    (375.0, 1.9),
    (375.0, 1.95),
    (384.0, 1.55),
    (384.0, 2.0),
    (393.0, 1.75),
  ]) {
    testWidgets('beside "Get the app" at ${width.round()} wide, text $scale, '
        'nothing on 01 moves when either number lands, and there is no gap '
        'between the two', (tester) async {
      phone(tester, Size(width, 812));
      for (final (won, count) in [(true, 400), (false, 23), (true, 7)]) {
        for (final onlineFirst in [true, false]) {
          late HeldReplies online, last;
          await tester.pumpWidget(const SizedBox());
          final setup = await TableSetup.pump(
            tester,
            signedInAs: 'Ben',
            lastWon: won,
            online: count,
            textScale: scale,
            androidWeb: true,
            timesOut: false,
            before: (s) {
              online = s.http.hold(method: 'GET', path: '/stats/online/');
              last = s.http.hold(method: 'GET', path: '/onuw/me/recent-games/');
            },
          );
          final reason = '$count at tables, won $won, count first $onlineFirst';
          final countLine = JoinCopy.online.fill({'n': count});
          final lastLine = won ? JoinCopy.lastWon : JoinCopy.lastLost;
          List<double> places(String landed) => [
            for (final words in [
              JoinCopy.startTable,
              JoinCopy.getApp,
              NotesCopy.line,
              landed,
            ])
              top(tester, words),
          ];
          final before = places(NotesCopy.line).take(3);
          final (first, second) = onlineFirst ? (online, last) : (last, online);
          first.releaseAll();
          await setup.settle(tester);
          final one = places(onlineFirst ? countLine : lastLine);
          expect(one.take(3), before, reason: reason);
          second.releaseAll();
          await setup.settle(tester);
          expect(
            places(onlineFirst ? countLine : lastLine),
            one,
            reason: reason,
          );
          expect(
            rows(tester, lastLine).top,
            closeTo(rows(tester, countLine).bottom, 0.5),
            reason: reason,
          );
        }
      }
    });
  }

  testWidgets('a link opened while seated elsewhere fits the phone, so the '
      'line is not in the fade', (tester) async {
    phone(tester, const Size(360, 640));
    await pumpJoinLinkElsewhere(tester);
    final page = Scrollable.of(tester.element(find.byType(NotesLine)));
    expect(page.position.maxScrollExtent, 0);
  });

  testWidgets('a link\'s keyboard comes up over the line: the form moves only '
      'when it is reached, and stands on the margin over it', (tester) async {
    Future<double> join(double keyboard) async {
      await tester.pumpWidget(const SizedBox());
      phone(tester, const Size(360, 560));
      await TableSetup.pump(tester, route: '/join/V9YC2J', keyboard: keyboard);
      expect(find.byType(NotesLine), findsOneWidget);
      return tester.getTopLeft(find.byType(PrimaryButton)).dy;
    }

    final rest = await join(0);
    expect(await join(1), rest);
    // Where it stood before 01 had the line.
    expect(await join(300), 182);
  });
}
