// 04 and 08: Ready stays pressed down once the server has it (first-time play
// spec, rule 8). The same amber paper from the finger to after the answer,
// darker and down; the check comes with the answer, in one frame with 04's new
// title; the words never move.

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/paper_mark.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/skin/dress_style.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/painted_text.dart';
import '../../../helpers/said.dart';
import '../../../helpers/sent_screens.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';

final _readies = [
  for (final screen in sentScreens)
    if (screen.stays) screen,
];
final _card = sentScreens.first;
final _talk = sentScreens[2];

Finder _onButton(Finder what) =>
    find.descendant(of: sentButton.last, matching: what);

final _check = _onButton(find.byType(PaperMark));

PaperPiece _paper(WidgetTester tester) =>
    tester.widget(_onButton(find.byType(PaperPiece)));

Offset _middleOf(WidgetTester tester, String words) =>
    tester.getCenter(_onButton(find.text(words)));

/// How large the check is drawn, 1 its own size.
double _landed(WidgetTester tester) =>
    tester.getRect(_check).width / tester.getSize(_check).width;

/// The title's words as a player sees them.
Set<String> _titles(WidgetTester tester) => {
  for (final title in [CardCopy.headline, CardCopy.nightNext])
    if (find
        .descendant(of: find.byType(ClockBanner), matching: find.text(title))
        .evaluate()
        .isNotEmpty)
      title,
};

Future<ShellSetup> _reload(
  WidgetTester tester,
  Map<String, dynamic> me, {
  double textScale = 1,
}) async {
  final s = await ShellSetup.pump(
    tester,
    me,
    learned: Cue.values.toSet(),
    textScale: textScale,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  return s;
}

/// Pressed and the server's answer in: the first frame drawn with it.
Future<ShellSetup> _answered(
  WidgetTester tester,
  SentScreen screen, {
  bool still = false,
}) async {
  final s = await openSent(tester, screen, still: still);
  final answers = holdAnswers(s, screen);
  s.answerPost(screen.path, screen.answer);
  await pressLikeAFinger(tester, sentButton.last);
  await tester.pump(Motion.press * 2);
  answers.releaseAll();
  await tester.pump(fingerFrame);
  await tester.pump();
  expectDone(tester);
  return s;
}

void _phone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  for (final screen in _readies) {
    group('$screen, Ready', () {
      testWidgets('is one amber paper, down and darker in every frame from the '
          'lift to long after the answer, its words where they were', (
        tester,
      ) async {
        final s = await openSent(tester, screen);
        final up = _middleOf(tester, screen.words);
        final paper = _paper(tester);
        final answers = holdAnswers(s, screen);
        s.answerPost(screen.path, screen.answer);
        await pressLikeAFinger(tester, sentButton.last);
        await tester.pump(Motion.press);
        final down = _middleOf(tester, screen.words);
        expect(down.dx, up.dx);
        expect(down.dy, greaterThan(up.dy));
        final sending = _paper(tester);
        expect(sending.part, paper.part);
        expect(sending.dark, isNotNull);

        Future<void> frames(int count) async {
          for (var i = 0; i < count; i++) {
            expect(downOf(tester), 1, reason: 'frame $i');
            expect(_middleOf(tester, screen.words), down, reason: 'frame $i');
            final now = _paper(tester);
            expect((now.part, now.id), (paper.part, paper.id));
            expect(now.dark!.fill, sending.dark!.fill, reason: 'as dark');
            await tester.pump(fingerFrame);
          }
        }

        await frames(20);
        expect(_check, findsNothing);
        answers.releaseAll();
        await frames(60);
        expect(_check, findsOneWidget);
        await s.close(tester);
      });

      testWidgets('the check hangs left of the words in their own ink, whole '
          'at the answer, and grows to its size within ${Motion.quick}', (
        tester,
      ) async {
        final s = await _answered(tester, screen);
        expect(_landed(tester), closeTo(0.8, 0.01));
        var last = 0.0;
        for (var i = 0; i < 20; i++) {
          final now = _landed(tester);
          expect(now, greaterThanOrEqualTo(last - 0.06));
          last = now;
          await tester.pump(fingerFrame);
        }
        expect(_landed(tester), closeTo(1, 0.001));
        final words = _onButton(find.text(screen.words));
        expect(
          tester.getRect(_check).right,
          lessThan(tester.getRect(words).left),
        );
        expect(
          tester.widget<PaperMark>(_check).color,
          tester.widget<Text>(words).style!.color,
        );
        await s.close(tester);
      });

      testWidgets('a reload shows the same at once: down, the check at its '
          'size, nothing growing or fading', (tester) async {
        final pressed = await _answered(tester, screen);
        await tester.pump(Motion.quick * 2);
        final box = tester.getRect(sentButton.last);
        final words = _middleOf(tester, screen.words);
        final check = tester.getRect(_check);
        final titles = _titles(tester);
        await pressed.close(tester);

        final s = await ShellSetup.pump(
          tester,
          recordedMe(screen.after!),
          learned: Cue.values.toSet(),
          before: (s) => s.answerNightResultsSeen(),
        );
        for (var i = 0; i < 30 && sentButton.evaluate().isEmpty; i++) {
          await tester.pump(fingerFrame);
        }
        for (var i = 0; i < 30; i++) {
          expect(downOf(tester), 1, reason: 'frame $i');
          expect(_landed(tester), closeTo(1, 0.001), reason: 'frame $i');
          expect(_titles(tester), titles, reason: 'frame $i');
          await tester.pump(fingerFrame);
        }
        await s.settle(tester);
        expect(tester.getRect(sentButton.last), box);
        expect(_middleOf(tester, screen.words), words);
        expect(tester.getRect(_check), check);
        await s.close(tester);
      });

      testWidgets('reduced motion: down, the check and the title each in one '
          'frame', (tester) async {
        final s = await _answered(tester, screen, still: true);
        expect(downOf(tester), 1);
        expect(_landed(tester), closeTo(1, 0.001));
        if (screen == _card) expect(_titles(tester), {CardCopy.nightNext});
        await s.close(tester);
      });

      testWidgets('lost, it comes up over ${Motion.quick} with no check in any '
          'frame', (tester) async {
        final s = await openSent(tester, screen);
        final answers = holdAnswers(s, screen);
        s.failPost(screen.path);
        await pressLikeAFinger(tester, sentButton.last);
        await tester.pump(Motion.press * 2);
        answers.releaseAll();
        stopHolding(s, screen);
        final seen = <double>[];
        for (var i = 0; i < 40; i++) {
          await tester.pump(fingerFrame);
          expect(_check, findsNothing);
          seen.add(downOf(tester));
        }
        expect(seen.where((down) => down > 0.05 && down < 0.95), isNotEmpty);
        expect(seen.last, closeTo(0, 0.001));
        await s.close(tester);
      });

      testWidgets('its words, its check and its count read at 7:1 on the paper '
          'as drawn, up and down, at 100% and 200% text', (tester) async {
        _phone(tester, const Size(360, 780));
        for (final textScale in [1.0, 2.0]) {
          for (final sample in [screen.me, screen.after!]) {
            final s = await _reload(
              tester,
              recordedMe(sample),
              textScale: textScale,
            );
            if (sample == screen.me) await screen.reach(tester);
            final spoken = {
              screen.words,
              tester.widget<PrimaryButton>(sentButton.last).detail!,
            };
            final read = [
              for (final text in await readPaintedText(tester))
                if (spoken.contains(text.text)) text,
            ];
            expect(read.map((r) => r.text).toSet(), spoken);
            for (final text in read) {
              expect(
                text.ratio,
                greaterThanOrEqualTo(readingContrast),
                reason: '$sample x$textScale: $text',
              );
            }
            await s.close(tester);
          }
        }
      });

      for (final textScale in [1.0, 1.6, 2.0]) {
        testWidgets('ten friends on 360x560 at text x$textScale: down, its '
            'paper stays in its own place and touches no name', (tester) async {
          _phone(tester, const Size(360, 560));
          final s = await _reload(
            tester,
            sheet.doneOnly(sheet.tenLong(sheet.recordedMe(screen.after!)), {
              for (final (name, _) in sheet.tenNames.take(2)) name,
            }),
            textScale: textScale,
          );
          final box = tester.getRect(sentButton.last);
          // The paper is drawn sunk by its own edge, and its rough is under 3.
          final drawn = box
              .shift(Offset(0, _paper(tester).sink!))
              .expandToInclude(box)
              .inflate(3);
          final tags = find.byType(NameTag).evaluate();
          expect(tags, isNotEmpty);
          for (final tag in tags) {
            final name = tag.widget as NameTag;
            expect(
              tester.getRect(find.byWidget(name)).overlaps(drawn),
              isFalse,
              reason: name.name,
            );
          }
          for (final part in [
            _check,
            _onButton(find.text(screen.words)),
            _onButton(find.text('2 of 10 ready')),
          ]) {
            expect(box.expandToInclude(tester.getRect(part)), box);
          }
          expect(
            tester
                .getRect(_check)
                .overlaps(
                  tester.getRect(_onButton(find.text('2 of 10 ready'))),
                ),
            isFalse,
          );
          expect(tester.takeException(), isNull);
          await s.close(tester);
        });
      }
    });
  }

  group('04, the title', () {
    testWidgets('does nothing on the press; with the answer it starts in one '
        'frame with the check, on the same paper, and is changed within '
        '${Motion.quick}', (tester) async {
      final s = await openSent(tester, _card);
      final banner = tester.getRect(find.byType(ClockBanner));
      final answers = holdAnswers(s, _card);
      s.answerPost(_card.path, _card.answer);
      await pressLikeAFinger(tester, sentButton.last);
      for (var i = 0; i < 30; i++) {
        expect(_titles(tester), {CardCopy.headline});
        expect(_check, findsNothing);
        await tester.pump(fingerFrame);
      }
      final left = tester.getTopLeft(find.text(CardCopy.headline));
      answers.releaseAll();
      var frames = 0;
      while (_check.evaluate().isEmpty) {
        expect(_titles(tester), {CardCopy.headline});
        await tester.pump(fingerFrame);
        expect(++frames, lessThan(10));
      }
      expect(
        _titles(tester),
        contains(CardCopy.nightNext),
        reason: 'the frame of the check',
      );
      expect(tester.getTopLeft(find.text(CardCopy.nightNext)), left);
      await tester.pump(Motion.quick);
      await tester.pump(fingerFrame);
      expect(_titles(tester), {CardCopy.nightNext});
      expect(tester.getRect(find.byType(ClockBanner)), banner);
      await s.close(tester);
    });

    testWidgets('lost, it never changed', (tester) async {
      final s = await openSent(tester, _card);
      s.failPost(_card.path);
      await pressLikeAFinger(tester, sentButton.last);
      for (var i = 0; i < 60; i++) {
        await tester.pump(fingerFrame);
        expect(_titles(tester), {CardCopy.headline}, reason: 'frame $i');
      }
      expectLost(tester, _card);
      await s.close(tester);
    });

    testWidgets('everybody ready before it is done: the night starts at once '
        'and takes it along', (tester) async {
      final s = await _answered(tester, _card);
      await tester.pump(fingerFrame * 2);
      expect(_titles(tester), hasLength(2), reason: 'half way');
      s.answerMe(recordedMe(_card.next));
      s.ws.addServerEvent(ContractSamples.map('ws/game/${_card.event}'));
      await s.settle(tester);
      expect(s.screenOn(tester), _card.nextScreen);
      await tester.pump(const Duration(seconds: 2));
      expect(_titles(tester), isEmpty);
      expect(tester.takeException(), isNull);
      await s.close(tester);
    });

    testWidgets('stands in the same place with either words, at every phone '
        'and text size', (tester) async {
      for (final size in const [Size(360, 560), Size(412, 915)]) {
        for (final textScale in [1.0, 1.6, 2.0]) {
          _phone(tester, size);
          final places = <Rect>{};
          for (final sample in [_card.me, _card.after!]) {
            final s = await _reload(
              tester,
              recordedMe(sample),
              textScale: textScale,
            );
            places.add(tester.getRect(find.byType(ClockBanner)));
            await s.close(tester);
          }
          expect(places, hasLength(1), reason: '$size x$textScale');
        }
      }
    });
  });

  group('a screen reader', () {
    /// The nodes that speak by themselves when they change.
    List<String> live(WidgetTester tester) {
      final found = <String>[];
      bool visit(SemanticsNode node) {
        if (node.getSemanticsData().flagsCollection.isLiveRegion) {
          found.add(node.label);
        }
        node.visitChildren(visit);
        return true;
      }

      visit(
        tester
            .binding
            .renderViews
            .first
            .owner!
            .semanticsOwner!
            .rootSemanticsNode!,
      );
      return found;
    }

    testWidgets('04: is told once that it is done, by the title, and finds '
        'the button pressed with the count', (tester) async {
      final s = await openSent(tester, _card);
      expect(live(tester), isNot(contains(CardCopy.nightNext)));
      final answers = holdAnswers(s, _card);
      s.answerPost(_card.path, _card.answer);
      await pressLikeAFinger(tester, sentButton.last);
      answers.releaseAll();
      await tester.pump(fingerFrame);
      await tester.pump();
      expect(live(tester).where((l) => l == CardCopy.nightNext), hasLength(1));
      expect(live(tester).where((l) => l.contains('ready')), isEmpty);
      expect(live(tester), isNot(contains(CardCopy.headline)));
      final button = tester.getSemantics(sentButton.last);
      expect(button.label, CardCopy.ready);
      expect(button.value, 'Pressed, 1 of 5 ready');
      expect(button.hint, isEmpty, reason: 'no taking back on 04');
      expect(said('1 of 5 ready'), findsNothing, reason: 'not beside it too');
      await s.close(tester);
    });

    testWidgets('08: hears that Ready is pressed and that a tap takes it back, '
        'and its tap does', (tester) async {
      final s = await _reload(tester, recordedMe(_talk.after!));
      final button = tester.getSemantics(sentButton.last);
      expect(button.label, TalkCopy.readyToVote);
      expect(button.value, 'Pressed, 1 of 5 ready');
      expect(button.hint, TalkCopy.takeBack);
      s.answerPost(_talk.path, 'game/ready_talk_off');
      tester.semantics.tap(find.semantics.byLabel(TalkCopy.readyToVote));
      await s.settle(tester);
      expect((s.lastBody(_talk.path) as Map)['ready'], isFalse);
      final up = tester.getSemantics(sentButton.last);
      expect(up.value, isNot(contains(SpokenCopy.isPressed)));
      expect(up.hint, isEmpty);
      await s.close(tester);
    });
  });

  group('08, a finger on Ready while it is down', () {
    testWidgets('is one shade deeper in its first frame and back when it '
        'slides off, with nothing sent', (tester) async {
      final s = await _reload(tester, recordedMe(_talk.after!));
      final rest = _paper(tester).dark!.fill;
      final words = _middleOf(tester, _talk.words);
      final finger = await tester.startGesture(
        tester.getCenter(sentButton.last),
      );
      await tester.pump();
      expect(luminance(_paper(tester).dark!.fill), lessThan(luminance(rest)));
      expect(_paper(tester).duration, Duration.zero);
      expect(_middleOf(tester, _talk.words), words, reason: 'no deeper');
      await finger.moveBy(const Offset(0, -200));
      await tester.pump();
      expect(_paper(tester).dark!.fill, rest);
      await finger.up();
      await s.settle(tester);
      expect(s.posts(_talk.path), 0);
      expect(downOf(tester), 1);
      await s.close(tester);
    });

    testWidgets('taken back, it comes up over ${Motion.quick}, the check gone '
        'in the first frame', (tester) async {
      final s = await _reload(tester, recordedMe(_talk.after!));
      final answers = holdAnswers(s, _talk);
      s.answerPost(_talk.path, 'game/ready_talk_off');
      await pressLikeAFinger(tester, sentButton.last);
      await tester.pump(fingerFrame * 6);
      expect(_check, findsOneWidget, reason: 'the server still has it ready');
      answers.releaseAll();
      final seen = <double>[];
      for (var i = 0; i < 40; i++) {
        await tester.pump(fingerFrame);
        if (plaqueOf(tester).phase == ButtonPhase.on) continue;
        expect(_check, findsNothing, reason: 'frame $i');
        seen.add(downOf(tester));
      }
      expect(seen.where((down) => down > 0.05 && down < 0.95), isNotEmpty);
      expect(seen.last, closeTo(0, 0.001));
      await s.close(tester);
    });
  });

  group('08, by keyboard', () {
    bool focused() =>
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<PrimaryButton>() !=
        null;

    Future<void> tabToReady(WidgetTester tester) async {
      for (var i = 0; i < 20 && !focused(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(focused(), isTrue);
      await tester.pump(Motion.quick);
    }

    /// The commonest colour painted behind the button's words.
    Future<Color> behind(WidgetTester tester, String words) async => [
      for (final text in await readPaintedText(tester))
        if (text.text == words) text,
    ].single.background;

    testWidgets('the focus stays on Ready from the key to long after the '
        'answer, and the same key takes it back', (tester) async {
      final s = await openSent(tester, _talk);
      await tabToReady(tester);
      final answers = holdAnswers(s, _talk);
      s.answerPost(_talk.path, _talk.answer);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(Motion.quick);
      Future<void> frames(String when) async {
        for (var i = 0; i < 20; i++) {
          await tester.pump(fingerFrame);
          expect(focused(), isTrue, reason: '$when, frame $i');
          expect(downOf(tester), 1, reason: '$when, frame $i');
        }
      }

      await frames('on its way');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(s.posts(_talk.path), 1, reason: 'on its way it takes no other');
      answers.releaseAll();
      stopHolding(s, _talk);
      await frames('answered');
      expectDone(tester);

      s.answerPost(_talk.path, 'game/ready_talk_off');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await s.settle(tester);
      expect(s.posts(_talk.path), 2);
      expect((s.lastBody(_talk.path) as Map)['ready'], isFalse);
      expect(focused(), isTrue);
      await s.close(tester);
    });

    for (final key in [
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.numpadEnter,
      LogicalKeyboardKey.space,
    ]) {
      testWidgets('${key.debugName} held down is one tap, however long; let go '
          'and pressed again it takes Ready back', (tester) async {
        final s = await openSent(tester, _talk);
        await tabToReady(tester);
        s.answerPost(_talk.path, _talk.answer);
        await tester.sendKeyDownEvent(key);
        await s.settle(tester);
        expect(s.posts(_talk.path), 1);
        for (var i = 0; i < 5; i++) {
          await tester.sendKeyRepeatEvent(key);
          await s.settle(tester);
        }
        expect(s.posts(_talk.path), 1);
        expectDone(tester);
        await tester.sendKeyUpEvent(key);
        await s.settle(tester);
        expect(s.posts(_talk.path), 1);

        s.answerPost(_talk.path, 'game/ready_talk_off');
        await tester.sendKeyEvent(key);
        await s.settle(tester);
        expect(s.posts(_talk.path), 2);
        await s.close(tester);
      });
    }

    testWidgets('the focus is seen on the pressed Ready, which stays down: its '
        'paper is lit, its box and words where they were, its words at 7:1; '
        'gone with the focus', (tester) async {
      _phone(tester, const Size(360, 780));
      final s = await _reload(tester, recordedMe(_talk.after!));
      final rest = await behind(tester, _talk.words);
      final box = tester.getRect(sentButton.last);
      final words = _middleOf(tester, _talk.words);
      await tabToReady(tester);
      final lit = await behind(tester, _talk.words);
      expect(contrast(lit, rest), greaterThan(1.3));
      final up = PaperPiece.fillOf(
        tester.element(_onButton(find.byType(PaperPiece))),
        PaperPart.primary,
      );
      expect(contrast(lit, up), greaterThan(1.1), reason: 'not the one up');
      expect(downOf(tester), 1);
      expect(_check, findsOneWidget);
      expect(tester.getRect(sentButton.last), box);
      expect(_middleOf(tester, _talk.words), words);
      for (final text in await readPaintedText(tester)) {
        if (text.text != _talk.words && text.text != '1 of 5 ready') continue;
        expect(text.ratio, greaterThanOrEqualTo(readingContrast));
      }
      FocusManager.instance.primaryFocus!.unfocus();
      for (var i = 0; i < 20; i++) {
        await tester.pump(fingerFrame);
      }
      expect(await behind(tester, _talk.words), rest);
      await s.close(tester);
    });
  });

  testWidgets('down, it costs no more layers to draw than up', (tester) async {
    int layers() {
      var count = 0;
      void walk(Layer layer) {
        count++;
        if (layer is ContainerLayer) {
          for (var at = layer.firstChild; at != null; at = at.nextSibling) {
            walk(at);
          }
        }
      }

      walk(tester.binding.renderViews.first.debugLayer!);
      return count;
    }

    for (final screen in _readies) {
      final s = await openSent(tester, screen);
      await tester.pump(const Duration(seconds: 1));
      final up = layers();
      s.answerPost(screen.path, screen.answer);
      await pressLikeAFinger(tester, sentButton.last);
      await s.settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(layers(), lessThanOrEqualTo(up), reason: '$screen');
      await s.close(tester);
    }
  });
}
