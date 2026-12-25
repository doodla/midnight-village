import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_card.dart';
import 'package:midnight_village/design_system/board/board_ground.dart';
import 'package:midnight_village/design_system/board/board_light.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_pictures.dart';
import 'package:midnight_village/design_system/board/board_places.dart';
import 'package:midnight_village/design_system/board/board_sign.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/faces/reading_time.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/night/night_board.dart'
    show BoardKeep;
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/hanging_lantern.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/design_system/primitives/screen_lantern.dart';
import 'package:midnight_village/design_system/skin/card_back.dart';
import 'package:flutter/widgets.dart';

import '../../helpers/finger.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/sheet/sheet_data.dart';
import 'bold_harness.dart';

Map<String, dynamic> _seer() => tenLong(recordedMe('me_choose_prompt_seer'));

final _own = find.byKey(BoldNight.ownKey);
final _front = find.byType(CardFront);

FaceContent _face(Map<String, dynamic> me) =>
    NightReport.fromMe(me).you(ChoosePrompt.fromMe(me));

void main() {
  testWidgets('dusk, then night, then nothing runs', (tester) async {
    final board = BoldHarness(_seer());
    await board.pump(tester);
    await board.settle(tester);
    await board.unpack(tester);
    expect(board.stills, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets('reduced motion: the night comes in one step', (tester) async {
    final board = BoldHarness(_seer(), still: true);
    await board.pump(tester);
    await board.unpack(tester);
    expect(board.stills, 1);
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets('a hold opens the own card, and only while held', (tester) async {
    final board = BoldHarness(_seer(), hour: BoardHour.night);
    await board.pump(tester);
    expect(_front, findsNothing);
    final finger = await tester.startGesture(tester.getCenter(_own));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(seconds: 20));
    await tester.pump(const Duration(seconds: 20));
    expect(_front, findsOneWidget);
    await finger.up();
    await tester.pumpAndSettle();
    expect(_front, findsNothing);
    expect(board.sent, isEmpty);
  });

  testWidgets('a tap opens it for its reading time, then it goes by itself', (
    tester,
  ) async {
    final board = BoldHarness(_seer(), hour: BoardHour.night);
    await board.pump(tester);
    await pressLikeAFinger(tester, _own);
    await tester.pump();
    await tester.pump(HandCard.way);
    expect(_front, findsOneWidget);
    final reads = _face(board.me).readingTime(TextScaler.noScaling);
    await tester.pump(reads - const Duration(milliseconds: 50));
    expect(_front, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(_front, findsNothing);
  });

  testWidgets('a covered board says no role', (tester) async {
    final handle = tester.ensureSemantics();
    final board = BoldHarness(_seer(), hour: BoardHour.night);
    await board.pump(tester);
    for (final word in ['Seer', 'Werewolf', 'Villager']) {
      expect(find.bySemanticsLabel(RegExp(word)), findsNothing);
      expect(find.text(word), findsNothing);
    }
    expect(find.bySemanticsLabel(RegExp(NightCopy.you)), findsWidgets);
    handle.dispose();
  });

  testWidgets('the Drunk is shown the Drunk', (tester) async {
    final board = BoldHarness(
      recordedMe('me_choose_prompt_drunk'),
      hour: BoardHour.night,
    );
    await board.pump(tester);
    final finger = await tester.startGesture(tester.getCenter(_own));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(HandCard.way);
    expect(
      find.descendant(of: _front, matching: find.textContaining('Drunk\n')),
      findsOneWidget,
    );
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('the app put away takes the card with it', (tester) async {
    final board = BoldHarness(_seer(), hour: BoardHour.night);
    await board.pump(tester);
    await pressLikeAFinger(tester, _own);
    await tester.pump();
    await tester.pump(HandCard.way);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(_front, findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('no hour, prompt or tap keeps the board by itself', (
    tester,
  ) async {
    final board = BoldHarness(_seer(), hour: BoardHour.night);
    await board.pump(tester);
    await pressLikeAFinger(tester, _own);
    await tester.pumpAndSettle();
    expect(board.keeps.where((keep) => keep == BoardKeep.open), isEmpty);
  });

  testWidgets('the hour alone decides the picture, whatever the role', (
    tester,
  ) async {
    Future<(Uint8List, Set<String>)> drawn(
      String sample,
      BoardHour hour,
    ) async {
      final board = BoldHarness(tenLong(recordedMe(sample)), hour: hour);
      await board.pump(tester);
      await board.settle(tester);
      final places = tester
          .widget<BoardGround>(find.byType(BoardGround))
          .places;
      final image = await screenshot(tester);
      final bytes = (await tester.runAsync(image.toByteData))!;
      // The title says what the role is asked: its paper and shadow end here.
      final under = (places.titleFoot.ceil() + 10) * image.width * 4;
      image.dispose();
      await tester.pumpWidget(const SizedBox());
      await _away(tester);
      return (bytes.buffer.asUint8List(under), board.asked.board);
    }

    final (seer, asked) = await drawn('me_choose_prompt_seer', BoardHour.night);
    for (final role in ['robber', 'werewolf_lone', 'drunk']) {
      final (other, needs) = await drawn(
        'me_choose_prompt_$role',
        BoardHour.night,
      );
      expect(listEquals(other, seer), isTrue, reason: role);
      expect(needs, asked, reason: role);
    }
    final (dusk, _) = await drawn('me_choose_prompt_seer', BoardHour.dusk);
    expect(listEquals(dusk, seer), isFalse);
  });

  testWidgets('a hold lets a tap\'s reading go, and so does the end of the '
      'night', (tester) async {
    final board = BoldHarness(_seer(), hour: BoardHour.night);
    await board.pump(tester);
    await pressLikeAFinger(tester, _own);
    await tester.pump();
    await tester.pump(HandCard.way);
    final finger = await tester.startGesture(tester.getCenter(_own));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(HandCard.way);
    await finger.up();
    await tester.pumpAndSettle();
    expect(_front, findsNothing, reason: 'let go: put back, not left to read');

    await pressLikeAFinger(tester, _own);
    await tester.pump();
    await tester.pump(HandCard.way);
    expect(_front, findsOneWidget);
    // A reading that went on would be a timer left over, which the test's
    // own end reports.
    await tester.pumpWidget(const SizedBox());
    await _away(tester);
  });

  testWidgets('a result that came opens the card, and the next touch only '
      'puts it away', (tester) async {
    final board = BoldHarness(_seer(), hour: BoardHour.night, told: false);
    await board.pump(tester);
    board.told = true;
    await tester.pumpWidget(board.build());
    await tester.pumpAndSettle();
    expect(_front, findsOneWidget);
    expect(board.keeps.last, BoardKeep.open);
    await pressLikeAFinger(tester, _own);
    await tester.pumpAndSettle();
    expect(_front, findsNothing);
    expect(board.keeps.last, BoardKeep.nothing);
  });

  testWidgets('another card back is read, and the last one let go', (
    tester,
  ) async {
    final board = BoldHarness(
      _seer(),
      hour: BoardHour.night,
      back: CardBack.moon,
    );
    await board.pump(tester);
    ui.Image back() =>
        tester.widget<PieceImage>(find.byType(PieceImage).first).image!;
    final first = back();
    board.back = CardBack.window;
    await tester.pumpWidget(board.build());
    expect(back(), same(first), reason: 'the old one until the new is read');
    await board.unpack(tester);
    expect(back(), isNot(same(first)));
    await _away(tester);
    expect(first.debugDisposed, isTrue);
    expect(board.asked.board, contains('window_80x100.webp'));
  });

  testWidgets('every picture of the board is freed when the night is over, '
      'one still being read as well', (tester) async {
    final live = _livePictures();
    for (final steps in [0, 1, 2, 4, 40]) {
      final board = BoldHarness(_seer());
      tester.view.physicalSize = const Size(411, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(board.build());
      for (var i = 0; i < steps; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 90));
      }
      if (steps == 40) {
        expect(live.where((image) => image.width == 822), hasLength(4));
      }
      await tester.pumpWidget(const SizedBox());
      await board.landed(tester);
      await _away(tester);
      expect(live, isEmpty, reason: 'gone after $steps steps');
      board.container.dispose();
    }
  });

  for (final late in const [
    '/dusk_',
    '/moon.',
    '/lamp_dusk.',
    '/night_',
    '/front_',
    '/own_',
  ]) {
    testWidgets('$late lands when the board is gone and nothing asks for a '
        'frame: it is let go of at once', (tester) async {
      final live = _livePictures();
      PictureReader.underway.clear();
      final board = BoldHarness(_seer())..asked.late = late;
      tester.view.physicalSize = const Size(411, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(board.container.dispose);
      await tester.pumpWidget(board.build());
      for (var i = 0; board.asked.waiting == 0; i++) {
        if (i == 60) fail('$late was never asked for');
        await board.landed(tester);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await board.landed(tester);
      await tester.pumpWidget(const SizedBox());
      await _away(tester);

      var landed = 0;
      final heard = ui.Image.onCreate;
      ui.Image.onCreate = (image) {
        landed++;
        heard?.call(image);
      };
      final held = board.asked.waiting;
      board.asked.letCome();
      await board.landed(tester);
      expect(landed, greaterThanOrEqualTo(held));
      expect(live, isEmpty);
    });
  }

  testWidgets('the phone turned just as the hour changes: the new hour comes, '
      'in the new shape\'s pictures', (tester) async {
    const tall = Size(411, 915);
    const short = Size(360, 640);
    BoardPlaces at(Size size) => BoardPlaces(size: size, friends: 10);
    final stills = <BoardHour>[];
    Future<void> show(Size size, BoardHour hour) => pumpSkinned(
      tester,
      BoardGround(places: at(size), hour: hour, onStill: stills.add),
    );
    Future<void> read() async {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();
      }
    }

    await show(tall, BoardHour.dusk);
    await read();
    await _away(tester);
    expect(stills, [BoardHour.dusk]);
    // Turned, and the hour a frame later, before anything of it is read.
    await show(short, BoardHour.dusk);
    await show(short, BoardHour.night);
    await read();
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await read();
    expect(stills.last, BoardHour.night);
    final light = tester.widget<BoardLight>(find.byType(BoardLight));
    expect(light.now.plate!.width, BoardShape.short.size.width * 2);
    expect(light.coming!.plate!.width, BoardShape.short.size.width * 2);

    // And turned back in the middle of the change.
    await show(tall, BoardHour.dusk);
    await tester.pump(const Duration(milliseconds: 400));
    await show(short, BoardHour.dusk);
    await read();
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await read();
    final now = tester.widget<BoardLight>(find.byType(BoardLight)).now;
    expect(now.plate!.width, BoardShape.short.size.width * 2);
    await tester.pumpWidget(const SizedBox());
    await _away(tester);
  });

  testWidgets('it waits on the board itself, and the night lands there', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final board = BoldHarness(_seer(), waiting: true);
    await board.pump(tester);
    expect(find.text(CommonCopy.nightTitle), findsOneWidget);
    expect(find.byType(BoardSign), findsNothing);
    expect(_own, findsNothing);
    expect(find.bySemanticsLabel(SpokenCopy.working), findsOneWidget);
    expect(find.byType(PaperScrap), findsNothing);
    expect(tester.takeException(), isNull);
    BoardGround ground() => tester.widget(find.byType(BoardGround));
    final state = tester.state(find.byType(BoardGround));
    expect(ground().hour, BoardHour.dusk);

    board.failing = true;
    await tester.pumpWidget(board.build());
    expect(find.bySemanticsLabel(BannerCopy.offline), findsOneWidget);
    await pressLikeAFinger(tester, find.byType(PaperScrap));
    expect(board.retries, 1);

    board.waiting = false;
    await tester.pumpWidget(board.build());
    expect(
      find.byType(BoardGround),
      findsOneWidget,
      reason: 'the ground stays while the cards are read',
    );
    await board.unpack(tester);
    await board.settle(tester);
    expect(tester.state(find.byType(BoardGround)), same(state));
    expect(ground().hour, BoardHour.night);
    expect(find.byType(BoardSign), findsNWidgets(10));
    expect(_front, findsNothing, reason: 'what is told is not opened anew');

    await pressLikeAFinger(tester, _own);
    await tester.pump();
    await tester.pump(HandCard.way);
    expect(_front, findsOneWidget);
    board.waiting = true;
    await tester.pumpWidget(board.build());
    await tester.pump();
    expect(_front, findsNothing);
    expect(ground().hour, BoardHour.night, reason: 'no dusk after the night');
    handle.dispose();
  });

  for (final size in const [Size(320, 454), Size(360, 640), Size(411, 915)]) {
    for (final scale in const [1.0, 2.0]) {
      testWidgets('what the night needs did not come: "Try again" stands left '
          'of the lamp, on $size, text x$scale', (tester) async {
        final board = BoldHarness(
          _seer(),
          waiting: true,
          failing: true,
          textScale: scale,
        );
        await board.pump(tester, size: size);
        final ground = tester.widget<BoardGround>(find.byType(BoardGround));
        final scrap = tester.getRect(find.byType(PaperScrap));
        final lamp = BoardShape.lampOn(size);
        expect(scrap.overlaps(lamp), isFalse);
        expect(lamp.left - scrap.right, inInclusiveRange(0, 16));
        expect(scrap.top, lessThan(lamp.bottom));
        expect(scrap.top, greaterThanOrEqualTo(ground.places.titleFoot));
        expect(scrap.left, greaterThanOrEqualTo(8));
        expect(scrap.height, greaterThanOrEqualTo(48));
        expect(find.byType(HangingLantern), findsNothing, reason: 'one lamp');
        await tester.pumpWidget(const SizedBox());
        await _away(tester);
      });
    }
  }

  for (final size in const [
    Size(320, 454),
    Size(320, 568),
    Size(360, 640),
    Size(411, 915),
  ]) {
    for (final scale in const [1.0, 2.0]) {
      testWidgets('offline in a night of ten: "Try again" left of the lamp, '
          'on no card and no name, and nothing else changes, on $size, text '
          'x$scale', (tester) async {
        final handle = tester.ensureSemantics();
        final board = BoldHarness(
          tenLong(recordedMe('me_choose_prompt_seer')),
          hour: BoardHour.night,
          textScale: scale,
        );
        await board.pump(tester, size: size);
        BoardGround ground() => tester.widget(find.byType(BoardGround));
        final places = tester
            .widget<CenterSign>(find.byType(CenterSign))
            .places;
        expect(find.byType(PaperScrap), findsNothing);
        expect(find.bySemanticsLabel(BannerCopy.offline), findsNothing);

        board.offline = true;
        await tester.pumpWidget(board.build());
        await tester.pump();
        expect(
          tester.widget<CenterSign>(find.byType(CenterSign)).places,
          same(places),
        );
        expect(ground().hour, BoardHour.night);
        expect(find.bySemanticsLabel(BannerCopy.offline), findsOneWidget);
        final scrap = tester.getRect(find.byType(PaperScrap));
        final lamp = BoardShape.lampOn(size);
        expect(scrap.overlaps(lamp), isFalse);
        expect(lamp.left - scrap.right, inInclusiveRange(0, 16));
        expect(scrap.width, greaterThanOrEqualTo(48));
        expect(scrap.height, greaterThanOrEqualTo(48));
        final signs = find.byType(BoardSign);
        expect(signs, findsNWidgets(10));
        for (final at in [
          for (var i = 0; i < 10; i++) places.cardAt(i),
          for (var i = 0; i < 3; i++) places.centerAt(i),
          for (var i = 0; i < 10; i++) tester.getRect(signs.at(i)),
        ]) {
          expect(scrap.overlaps(at), isFalse, reason: '$scrap on $at');
        }
        await pressLikeAFinger(tester, find.byType(PaperScrap));
        expect(board.retries, 1);
        expect(ScreenLantern.owned.value, 1, reason: 'no other lantern');

        board.offline = false;
        await tester.pumpWidget(board.build());
        await tester.pump();
        expect(find.byType(PaperScrap), findsNothing);
        expect(ScreenLantern.owned.value, 0);
        handle.dispose();
      });
    }
  }

  testWidgets('while the pictures are on their way a lamp is drawn where the '
      'board hangs its own, after a moment', (tester) async {
    const size = Size(411, 915);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final board = BoldHarness(_seer());
    addTearDown(board.container.dispose);
    await tester.pumpWidget(board.build());
    await tester.pump();
    expect(find.byType(HangingLantern), findsNothing);
    await tester.pump(Motion.signAfter);
    final lamp = BoardShape.lampOn(size);
    final drawn = tester.getRect(find.byType(HangingLantern));
    expect(lamp.contains(drawn.topLeft), isTrue);
    expect(lamp.contains(drawn.bottomRight), isTrue);
    await board.unpack(tester);
    expect(find.byType(HangingLantern), findsNothing);
    expect(ScreenLantern.owned.value, 0);
  });

  testWidgets('a rebuild from above works nothing out again', (tester) async {
    final board = BoldHarness(_seer(), hour: BoardHour.night);
    await board.pump(tester);
    BoardTitle title() => tester.widget(find.byType(BoardTitle));
    final places = title().places;
    await tester.pumpWidget(board.build());
    expect(title().places, same(places));
  });

  testWidgets('one paper says Center, on the middle card', (tester) async {
    for (final size in const [Size(320, 454), Size(411, 915)]) {
      final board = BoldHarness(_seer(), hour: BoardHour.night);
      await board.pump(tester, size: size);
      final word = find.text(NightCopy.centerLabel);
      expect(word, findsOneWidget);
      expect(
        tester.getCenter(word).dx,
        closeTo(size.width / 2, 1),
        reason: '$size',
      );
      expect(tester.getSize(word).width, lessThan(68));
      await tester.pumpWidget(const SizedBox());
      await _away(tester);
    }
  });

  testWidgets('a larger text never makes a title smaller, and none is cut', (
    tester,
  ) async {
    for (final size in const [
      Size(320, 454),
      Size(360, 640),
      Size(390, 844),
      Size(411, 915),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final prompt in NightPrompt.values) {
        var last = 0.0;
        for (final text in [1.0, 1.1, 1.3, 1.6, 2.0]) {
          await pumpSkinned(
            tester,
            BoardTitle(
              places: BoardPlaces(size: size, friends: 10, textScale: text),
              title: prompt.title,
              countdown: Countdown.held(48),
            ),
          );
          final why = '${prompt.title} at $size, text x$text';
          final words = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.text(prompt.title),
              matching: find.byType(RichText),
            ),
          );
          final now = (words.text as TextSpan).style!.fontSize!;
          expect(now, greaterThanOrEqualTo(last - 0.01), reason: why);
          expect(words.didExceedMaxLines, isFalse, reason: why);
          expect(
            tester.getSize(find.byType(BoardTitle)).width,
            lessThanOrEqualTo(size.width),
            reason: why,
          );
          last = now;
        }
      }
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('at the plain text size a long title takes two lines where that '
      'is larger', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final title = NightPrompt.values
        .map((prompt) => prompt.title)
        .reduce((a, b) => a.length >= b.length ? a : b);
    final places = BoardPlaces(
      size: const Size(390, 844),
      friends: 10,
      inset: 47,
    );
    await pumpSkinned(
      tester,
      BoardTitle(places: places, title: title, countdown: Countdown.held(48)),
    );
    final words = tester.widget<Text>(find.text(title));
    expect(words.maxLines, 2);
    expect(words.style!.fontSize, greaterThan(19.5));
    expect(
      tester.getSize(find.text(title)).height,
      lessThan(places.titleHeight),
    );
    await tester.pumpWidget(const SizedBox());
  });
}

/// The pictures in memory from here on.
Set<ui.Image> _livePictures() {
  final live = <ui.Image>{};
  final (created, gone) = (ui.Image.onCreate, ui.Image.onDispose);
  ui.Image.onCreate = live.add;
  ui.Image.onDispose = live.remove;
  addTearDown(() {
    ui.Image.onCreate = created;
    ui.Image.onDispose = gone;
  });
  return live;
}

/// Frames enough for pictures that have left to be let go of.
Future<void> _away(WidgetTester tester) async {
  for (var i = 0; i < 60; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}
