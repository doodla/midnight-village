import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/press.dart';
import 'package:midnight_village/design_system/primitives/paper_mark.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';
import 'package:midnight_village/features/settings/presentation/settings_sheet.dart';

import '../../helpers/finger.dart';
import '../../helpers/fit_checks.dart';
import '../../helpers/sent_screens.dart';
import '../../helpers/sheet/sheet_data.dart' as sheet;
import '../../helpers/shell_setup.dart';

// Ready stays pressed in, and on 08 a tap takes it back (first-time play spec,
// rule 8). This phone's settings open beside it and "Close" lies right over
// it: nothing done to them is a tap on Ready.

final _cog = find.byType(SettingsOpener);
final _sheet = find.byType(SettingsSheet);
final _close = find.widgetWithText(PrimaryButton, RoleSheetCopy.close);

/// 04, 08 and 09: the screens whose button the server's answer changes for
/// good.
final _kept = [
  for (final screen in sentScreens)
    if (screen.after != null) screen,
];
final _talk = _kept.singleWhere((screen) => screen.name == '08');

/// The screen's own button, not "Close".
final _own = find.byWidgetPredicate(
  (w) => w is PrimaryButton && w.label != RoleSheetCopy.close,
);

Finder _on(Finder what) => find.descendant(of: _own, matching: what);

Future<void> _pass(WidgetTester tester, [int milliseconds = 600]) async {
  for (var i = 0; i < milliseconds; i += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _press(WidgetTester tester, Finder what) async {
  await pressLikeAFinger(tester, what);
  await _pass(tester);
}

void _phone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<ShellSetup> _at(
  WidgetTester tester,
  Map<String, dynamic> me, {
  double textScale = 1,
}) async {
  final s = await ShellSetup.pump(
    tester,
    me,
    learned: Cue.values.toSet(),
    textScale: textScale,
    appRoutes: true,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  return s;
}

int _sent(ShellSetup s) =>
    s.http.requests.where((r) => r.method != 'GET').length;

/// All a player sees of the button: where it is, how far down, what it says.
List<Object?> _look(WidgetTester tester) => [
  tester.widget<PrimaryButton>(_own).phase,
  tester.getRect(_own),
  tester.widget<PressLayer>(_on(find.byType(PressLayer))).press.value,
  _on(find.byType(PaperMark)).evaluate().length,
  for (final words in tester.widgetList<Text>(_on(find.byType(Text))))
    words.data,
];

Future<void> _back(WidgetTester tester) =>
    tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.navigation.name,
      SystemChannels.navigation.codec.encodeMethodCall(
        const MethodCall('popRoute'),
      ),
      (_) {},
    );

final _ways = <String, Future<void> Function(WidgetTester)>{
  'Close': (tester) => pressLikeAFinger(tester, _close),
  'a double tap on Close': (tester) async {
    final at = tester.getCenter(_close);
    await pressAtLikeAFinger(tester, at);
    await tester.pump(fingerFrame * 3);
    await pressAtLikeAFinger(tester, at);
  },
  'the cog': (tester) => pressLikeAFinger(tester, _cog),
  'a double tap on the cog': (tester) async {
    await pressLikeAFinger(tester, _cog);
    await tester.pump(fingerFrame * 3);
    await pressLikeAFinger(tester, _cog);
  },
  'a touch over the sheet': (tester) => pressAtLikeAFinger(
    tester,
    tester.getRect(_sheet).topCenter - const Offset(0, 40),
  ),
  'a touch beside Close': (tester) => pressAtLikeAFinger(
    tester,
    tester.getRect(_close).centerRight + const Offset(12, 0),
  ),
  'Back': _back,
};

void main() {
  for (final screen in _kept) {
    group('$screen, pressed', () {
      for (final MapEntry(key: way, value: close) in _ways.entries) {
        testWidgets('the cog opens the settings and $way closes them: the '
            'button is as it was, and nothing is sent', (tester) async {
          _phone(tester, const Size(360, 640));
          final s = await _at(tester, recordedMe(screen.after!));
          final before = _look(tester);
          expect(before.first, isIn([ButtonPhase.on, ButtonPhase.done]));
          final sent = _sent(s);

          await _press(tester, _cog);
          expect(_sheet, findsOneWidget);
          expect(_own.hitTestable(), findsNothing);
          expect(_look(tester), before);

          await close(tester);
          await _pass(tester);
          expect(_sheet, findsNothing);
          expect(_own.hitTestable(), findsOneWidget);
          expect(_look(tester), before);
          expect(_sent(s), sent);
          await s.close(tester);
        });
      }

      testWidgets('the settings opened while it is on its way: the answer '
          'finds it, and Close leaves it done', (tester) async {
        _phone(tester, const Size(360, 640));
        final s = await openSent(tester, screen);
        final answers = holdAnswers(s, screen);
        s.answerPost(screen.path, screen.answer);
        await pressLikeAFinger(tester, sentButton.last);
        await _press(tester, _cog);
        expect(_sheet, findsOneWidget);
        final sent = _sent(s);
        s.answerMe(recordedMe(screen.after!));
        answers.releaseAll();
        await _pass(tester);
        await _press(tester, _close);
        expect(_sheet, findsNothing);
        expectDone(tester);
        expect(_sent(s), sent);
        await s.close(tester);
      });

      for (final textScale in [1.0, 1.3, 2.0]) {
        for (final phone in const [Size(360, 560), Size(360, 780)]) {
          testWidgets('at text x$textScale on $phone its words are whole and '
              'on its paper, clear of the cog, and it is as large as before', (
            tester,
          ) async {
            _phone(tester, phone);
            final boxes = <Size>{};
            for (final sample in [screen.me, screen.after!]) {
              for (final ten in [false, true]) {
                final s = await _at(
                  tester,
                  ten
                      ? sheet.tenLong(sheet.recordedMe(sample))
                      : recordedMe(sample),
                  textScale: textScale,
                );
                if (sample == screen.me) await screen.reach(tester);
                await _pass(tester);
                final when = '$sample, ${ten ? 'ten' : 'five'}';
                final box = tester.getRect(_own);
                if (!ten && screen.stays) boxes.add(box.size);
                // Ready's paper sinks; what 09 says once voted has none.
                final sinks = [
                  for (final paper in tester.widgetList<PaperPiece>(
                    _on(find.byType(PaperPiece)),
                  ))
                    paper.sink ?? 0,
                ];
                if (screen.stays) expect(sinks, hasLength(1), reason: when);
                final sunk = box.shift(Offset(0, sinks.firstOrNull ?? 0));
                expect(
                  sunk.expandToInclude(box).overlaps(tester.getRect(_cog)),
                  isFalse,
                  reason: when,
                );
                final words = _on(find.byType(RichText)).evaluate();
                expect(words, isNotEmpty, reason: when);
                for (final word in words) {
                  final drawn = word.renderObject! as RenderParagraph;
                  final said = '$when: ${drawn.text.toPlainText()}';
                  expect(drawn.didExceedMaxLines, isFalse, reason: said);
                  final at = drawn.localToGlobal(Offset.zero) & drawn.size;
                  expect(box.expandToInclude(at), box, reason: said);
                }
                expect(brokenWords(tester), isEmpty, reason: when);
                expect(tester.takeException(), isNull, reason: when);
                await s.close(tester);
              }
            }
            if (screen.stays) expect(boxes, hasLength(1));
          });
        }
      }
    });
  }

  testWidgets('08: after the settings a tap on Ready itself still takes it '
      'back', (tester) async {
    _phone(tester, const Size(360, 640));
    final s = await _at(tester, recordedMe(_talk.after!));
    await _press(tester, _cog);
    await _press(tester, _close);
    s.answerPost(_talk.path, 'game/ready_talk_off');
    await _press(tester, _own);
    expect(s.posts(_talk.path), 1);
    expect((s.lastBody(_talk.path) as Map)['ready'], isFalse);
    await s.close(tester);
  });

  testWidgets('08, by keyboard: Ready has the focus, and under the open '
      'settings no key takes it back', (tester) async {
    _phone(tester, const Size(360, 640));
    final s = await _at(tester, recordedMe(_talk.after!));
    bool focused() =>
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<PrimaryButton>()
            ?.label ==
        TalkCopy.readyToVote;
    for (var i = 0; i < 20 && !focused(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(focused(), isTrue);
    await _press(tester, _cog);
    expect(focused(), isFalse);
    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      await tester.sendKeyEvent(key);
      await _pass(tester);
    }
    expect(_sent(s), 0);
    expect(tester.widget<PrimaryButton>(_own).phase, ButtonPhase.on);
    await s.close(tester);
  });
}
