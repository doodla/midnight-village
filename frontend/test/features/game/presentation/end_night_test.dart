import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/design_system/primitives/death_mark.dart';
import 'package:midnight_village/design_system/primitives/layered_art.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sliced_art.dart';
import 'package:midnight_village/design_system/primitives/vote_tag.dart';
import 'package:midnight_village/features/game/domain/end_story.dart';
import 'package:midnight_village/features/game/domain/night_timeline.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_night.dart';
import 'package:midnight_village/features/game/presentation/end/end_own_line.dart';
import 'package:midnight_village/features/game/presentation/end/end_reveal.dart';

import '../../../../test_screens/end_board_pages.dart' show endTen;
import '../../../helpers/end_board_pump.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/finger.dart';

// What happened, on the board (docs/specs/frontend/end-board.md, section 8):
// the scrap starts the night and becomes the way back; every card turns to
// the deal where it lies; a tap plays the next step (or finishes the one
// playing), a swipe left too and a swipe right goes back; the line of each
// step is in the banner and read out; the settled board comes back pixel for
// pixel; nothing vibrates; the paper that holds still is not painted again;
// the same results fetched again change nothing; the foot's controls work
// at night; the first time, a cue that the board goes on. Every card of
// every step in view: end_night_sweep_test.dart.

late List<String> _buzzes;

Future<EndNight> _open(
  WidgetTester tester,
  Map<String, dynamic> results, {
  Size screen = const Size(390, 844),
  double scale = 1,
  bool reduceMotion = false,
}) async {
  _buzzes = [];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        _buzzes.add(call.arguments as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  tester.view.physicalSize = screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await pumpEndBoardOn(
    tester,
    results,
    scale: scale,
    reduceMotion: reduceMotion,
  );
  return _night(tester);
}

EndNight _night(WidgetTester tester) =>
    tester.widget<EndNightScope>(find.byType(EndNightScope)).notifier!;

Future<void> _tapScrap(WidgetTester tester, String label) async {
  // On one line, or on two where one leaves the middle cards no room.
  await pressLikeAFinger(
    tester,
    find
        .byWidgetPredicate(
          (w) => w is PaperScrap && w.label.replaceAll('\n', ' ') == label,
        )
        .first,
  );
  await tester.pump();
}

/// The step's motion played out, and the sky's.
Future<void> _done(WidgetTester tester) async {
  await tester.pump(Motion.scene + Motion.settle);
  await tester.pump(Motion.scene);
}

/// The banner's words, as one line.
String _banner(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(
        of: find.byType(BannerSlice),
        matching: find.byType(Text),
      ),
    )
    .map((t) => t.data)
    .join(' ');

/// A tap on the board, clear of the foot.
Future<void> _tapBoard(WidgetTester tester) async {
  await pressAtLikeAFinger(tester, const Offset(180, 300));
  await tester.pump();
}

/// The night's cards (the settled ones are hidden under them).
Finder get _nightCards => find.descendant(
  of: find.byType(NightBoard),
  matching: find.byType(BoardCard),
);

/// The night's card of [name] (turning, its two faces).
Finder _nightCard(String? name) => find.descendant(
  of: find.byType(NightBoard),
  matching: find.byWidgetPredicate((w) => w is BoardCard && w.name == name),
);

Future<List<int>> _picture(WidgetTester tester) async {
  final bytes = await tester.runAsync(() async {
    final image = await captureImage(tester.binding.rootElement!);
    final data = await image.toByteData();
    image.dispose();
    return data!.buffer.asUint8List().toList();
  });
  return bytes!;
}

/// The pixels (x, y on a phone 390 wide) where [a] and [b] differ.
List<(int, int)> _off(List<int> a, List<int> b) => {
  for (var i = 0; i < a.length; i++)
    if (a[i] != b[i]) (i ~/ 4 % 390, i ~/ 4 ~/ 390),
}.toList();

Future<void> _loadPictures(WidgetTester tester) async {
  final images = [
    for (final e in find.byType(Image).evaluate())
      ((e.widget as Image).image, e),
  ];
  await tester.runAsync(
    () => Future.wait([for (final (p, e) in images) precacheImage(p, e)]),
  );
  await tester.pump();
}

void main() {
  testWidgets('the scrap starts the night: the cards turn to the deal where '
      'they lie, the banner says so, the scrap leads back', (tester) async {
    final night = await _open(tester, recordedResults('results'));
    final story = night.story!;
    // Where each card lies on the board (the board may scroll).
    Offset board() => tester.getTopLeft(find.byType(BoardFrame));
    final settled = {
      for (final e in find.byType(BoardCard).evaluate())
        ?(e.widget as BoardCard).name: tester
            .getRect(find.byWidget(e.widget))
            .shift(-board()),
    };
    final day = _banner(tester);
    await _tapScrap(tester, EndCopy.whatHappened);
    await _done(tester);
    expect(night.step, 0);
    expect(_banner(tester), StoryCopy.dealt);
    expect(find.text(EndCopy.backToResult), findsOneWidget);
    expect(find.text(EndCopy.whatHappened), findsNothing);
    // Every card where it lay, showing the card dealt to that player.
    final outcome = outcomeOf(recordedResults('results'));
    for (final s in outcome.seats) {
      final card = _nightCard(s.name);
      final shown = tester
          .widgetList<BoardCard>(card)
          .where((c) => c.role == story.dealt.players[s.id]!.face);
      expect(shown, isNotEmpty, reason: s.name);
      final at = tester.getRect(card.first).shift(-board());
      final was = settled[s.name]!;
      expect((at.topLeft - was.topLeft).distance, lessThan(0.01));
      expect((at.size - was.size as Offset).distance, lessThan(0.01));
    }
    // The marks of the result are hidden: ribbons, tags.
    expect(find.byType(DeathRibbon).hitTestable(), findsNothing);
    expect(find.byType(VoteTag).hitTestable(), findsNothing);
    // Each step's line in its turn, then the result's again.
    for (final step in story.steps) {
      await _tapBoard(tester);
      await _done(tester);
      expect(_banner(tester), step.line);
    }
    await _tapBoard(tester);
    await _done(tester);
    expect(_banner(tester), day);
  });

  testWidgets('a tap plays the next step; a tap while one plays finishes it; '
      'a swipe left is the next and right the one before', (tester) async {
    final night = await _open(tester, recordedResults('results'));
    await _tapScrap(tester, EndCopy.whatHappened);
    await _done(tester);
    await _tapBoard(tester);
    expect(night.step, 1);
    expect(night.clock.isAnimating, isTrue);
    await tester.pump(const Duration(milliseconds: 50));
    await _tapBoard(tester);
    expect(night.step, 1, reason: 'the tap finished the step, no more');
    expect(night.clock.value, 1);
    await tester.fling(find.byType(EndBoardWindow), const Offset(-200, 0), 800);
    await _done(tester);
    expect(night.step, 2);
    await tester.fling(find.byType(EndBoardWindow), const Offset(200, 0), 800);
    await tester.pump();
    expect(night.step, 1);
    expect(night.clock.value, 1, reason: 'the step before, shown done');
    // Nothing advances by itself.
    await tester.pump(const Duration(seconds: 30));
    expect(night.step, 1);
  });

  testWidgets('after the last step a tap is back at the result, pixel for '
      'pixel; the scrap too; nothing vibrated', (tester) async {
    final night = await _open(tester, recordedResults('results'));
    await _loadPictures(tester);
    await _done(tester);
    final before = await _picture(tester);
    await _tapScrap(tester, EndCopy.whatHappened);
    await _loadPictures(tester);
    for (var i = 0; i < night.story!.steps.length; i++) {
      await _done(tester);
      await _tapBoard(tester);
    }
    await _done(tester);
    expect(night.step, night.story!.steps.length);
    await _tapBoard(tester);
    expect(night.on, isFalse);
    await _done(tester);
    expect(_off(before, await _picture(tester)), isEmpty);
    // Left mid-step by the scrap.
    await _tapScrap(tester, EndCopy.whatHappened);
    await _done(tester);
    await _tapBoard(tester);
    await tester.pump(const Duration(milliseconds: 60));
    await _tapScrap(tester, EndCopy.backToResult);
    expect(night.on, isFalse);
    await _done(tester);
    expect(_off(before, await _picture(tester)), isEmpty);
    expect(_buzzes, isEmpty);
  });

  testWidgets('each step\'s line is read out as it comes, and is a screen '
      'reader\'s way on', (tester) async {
    final handle = tester.ensureSemantics();
    final night = await _open(tester, recordedResults('results_doppelganger'));
    await _tapScrap(tester, EndCopy.whatHappened);
    await _done(tester);
    final lines = [StoryCopy.dealt, ...night.story!.steps.map((s) => s.line)];
    for (final line in lines) {
      final node = tester.getSemantics(find.bySemanticsLabel(line).last);
      expect(node.flagsCollection.isLiveRegion, isTrue, reason: line);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      if (line != lines.last) {
        tester.semantics.tap(find.semantics.byLabel(line).first);
        await _done(tester);
      }
    }
    expect(find.bySemanticsLabel(EndCopy.backToResult), findsOneWidget);
    handle.dispose();
  });

  testWidgets('play again mid-story: the banner says a new game has started '
      'in at most two lines at 24, the longest name whole, until the next '
      'step; the foot no longer says who starts it; the board and Play '
      'again do not move', (tester) async {
    const host = 'Maximiliana Rosewood';
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final results = recordedResults('results');
    await pumpEndBoardOn(tester, results, host: false, hostName: host);
    final night = _night(tester);
    await _tapScrap(tester, EndCopy.whatHappened);
    await _done(tester);
    final board = tester.getTopLeft(find.byType(EndBoardWindow));
    final deals = find.text(EndCopy.hostDealsNext.fill({'host': host}));
    final again = find.text(EndCopy.playAgain);
    expect(deals.hitTestable(), findsOneWidget);
    final button = tester.getTopLeft(again);
    await pumpEndBoardOn(
      tester,
      results,
      host: false,
      hostName: host,
      newGame: true,
    );
    expect(deals.hitTestable(), findsNothing);
    expect(tester.getTopLeft(again), button);
    final line = StoryCopy.newGame.fillIn([host]);
    expect(_banner(tester), line);
    final lines = find.descendant(
      of: find.byType(BannerSlice),
      matching: find.byType(Text),
    );
    expect(lines.evaluate().length, lessThanOrEqualTo(2));
    expect(tester.getTopLeft(find.byType(EndBoardWindow)), board);
    night.next();
    await _done(tester);
    expect(_banner(tester), night.current!.line);
  });

  testWidgets('reduce motion: every change is a cut, a step a tap', (
    tester,
  ) async {
    final night = await _open(
      tester,
      recordedResults('results'),
      reduceMotion: true,
    );
    await _tapScrap(tester, EndCopy.whatHappened);
    expect(night.clock.value, 1);
    await _tapBoard(tester);
    expect(night.step, 1);
    expect(night.clock.value, 1);
  });

  testWidgets('during a step the paper that holds still is not painted '
      'again: the sky, the roof, the frame and the foot\'s plaque', (
    tester,
  ) async {
    final painted = <RenderObject, int>{};
    final night = await _open(tester, recordedResults('results'));
    await _tapScrap(tester, EndCopy.whatHappened);
    await _done(tester);
    debugOnProfilePaint = (o) =>
        painted.update(o, (n) => n + 1, ifAbsent: () => 1);
    List<RenderObject> under(Type type) => [
      for (final e in find.byType(type).evaluate())
        for (final d
            in find
                .descendant(
                  of: find.byWidget(e.widget),
                  matching: find.byWidgetPredicate((_) => true),
                )
                .evaluate())
          if (d.renderObject != null) d.renderObject!,
    ];
    final still = {
      for (final type in [LayeredArt, BoardRoof, BoardFrame, PrimaryButton])
        type: under(type),
    };
    for (final MapEntry(key: type, value: objects) in still.entries) {
      expect(objects, isNotEmpty, reason: '$type is on the board');
    }
    await _tapBoard(tester);
    await tester.pump(const Duration(milliseconds: 17));
    final before = {
      for (final o in still.values.expand((x) => x)) o: painted[o] ?? 0,
    };
    var frames = 0;
    while (night.clock.isAnimating) {
      await tester.pump(const Duration(milliseconds: 17));
      frames++;
    }
    final again = [
      for (final MapEntry(key: type, value: objects) in still.entries)
        for (final o in objects)
          if ((painted[o] ?? 0) != before[o]) '$type: $o',
    ];
    debugOnProfilePaint = null;
    expect(frames, greaterThan(10));
    expect(again, isEmpty, reason: 'repainted during a step');
  });

  testWidgets('the Doppelganger\'s card shows the deal, then the role it '
      'copied, saying Doppelganger', (tester) async {
    final night = await _open(tester, recordedResults('results_doppelganger'));
    await _tapScrap(tester, EndCopy.whatHappened);
    BoardCard ana() => tester
        .widgetList<BoardCard>(_nightCards)
        .lastWhere((c) => c.name == 'Ana');
    await _done(tester);
    expect(ana().role, RoleId.doppelganger);
    await _tapBoard(tester);
    await _done(tester);
    expect(night.current!.kind, StoryKind.copy);
    expect(ana().role, RoleId.seer);
    expect(ana().strip, RoleId.doppelganger.displayName);
  });

  testWidgets('the same results fetched again change nothing: the night '
      'stays at its step', (tester) async {
    final night = await _open(tester, recordedResults('results'));
    await _tapScrap(tester, EndCopy.whatHappened);
    await _done(tester);
    await _tapBoard(tester);
    await _done(tester);
    await _tapBoard(tester);
    await _done(tester);
    expect(night.step, 2);
    // A new object from the same body, as a refetch brings.
    await pumpEndBoardOn(tester, recordedResults('results'));
    await _done(tester);
    expect(night.on, isTrue);
    expect(night.step, 2);
  });

  testWidgets('at night "Play again" and "Leave" take a real touch', (
    tester,
  ) async {
    var played = 0, left = 0;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpEndBoardOn(
      tester,
      recordedResults('results'),
      onPlayAgain: () => played++,
      onLeave: () => left++,
    );
    await _tapScrap(tester, EndCopy.whatHappened);
    await _done(tester);
    await _tapBoard(tester);
    for (final label in [EndCopy.playAgain, EndCopy.leave]) {
      final at = tester.getCenter(find.text(label).first);
      final finger = await tester.startGesture(at);
      await tester.pump(const Duration(milliseconds: 80));
      await finger.up();
      await tester.pump();
    }
    expect(played, 1);
    expect(left, 1);
  });

  testWidgets('a phone turned at night stands the board where the step has '
      'it at the new size, never where the board opens by day', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<(double day, double night)> fourSteps(Size opened) async {
      tester.view.physicalSize = opened;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await pumpEndBoardOn(
        tester,
        recordedResults('results'),
        controller: controller,
      );
      await tester.pump();
      final day = controller.offset;
      await _tapScrap(tester, EndCopy.whatHappened);
      await _done(tester);
      for (var i = 0; i < 4; i++) {
        await _tapBoard(tester);
        await _done(tester);
      }
      tester.view.physicalSize = const Size(360, 640);
      await tester.pump();
      await tester.pump();
      final night = controller.offset;
      await tester.pumpWidget(const SizedBox());
      return (day, night);
    }

    final (day, there) = await fourSteps(const Size(360, 640));
    expect(day, isNot(closeTo(there, 1)), reason: 'the step is not the day');
    final (_, turned) = await fourSteps(const Size(390, 844));
    expect(turned, closeTo(there, 0.5));
  });

  testWidgets('rows that make room for a lifted card slide there and back; '
      'reduced motion sets them there at once', (tester) async {
    var slid = 0;
    for (final (name, results) in [
      ('ten', endTen()),
      for (final name in ['results', 'results_doppelganger', 'results_tanner'])
        (name, recordedResults(name)),
    ]) {
      for (final still in [false, true]) {
        await tester.pumpWidget(const SizedBox());
        final night = await _open(
          tester,
          results,
          screen: const Size(360, 640),
          reduceMotion: still,
        );
        await _tapScrap(tester, EndCopy.whatHappened);
        await _done(tester);
        final plan = night.laidOut.value!;
        // Against the board, which may scroll as they slide.
        Map<int, double> stand() {
          final board = tester.getTopLeft(find.byType(BoardFrame)).dy;
          return {
            for (final c in plan.cards)
              c.id:
                  tester
                      .getTopLeft(find.byKey(night.placeKey(PlayerPlace(c.id))))
                      .dy -
                  board,
          };
        }

        for (final step in night.story!.steps) {
          final from = stand();
          night.next();
          await tester.pump();
          await tester.pump(Motion.settle ~/ 3);
          final half = stand();
          await _done(tester);
          await tester.pump(Motion.settle);
          final to = stand();
          for (final id in from.keys) {
            if ((to[id]! - from[id]!).abs() < 2) continue;
            slid++;
            final why = '$name, ${step.line}, card $id';
            if (still) {
              expect(half[id], closeTo(to[id]!, 0.5), reason: why);
            } else {
              final (low, high) = from[id]! < to[id]!
                  ? (from[id]!, to[id]!)
                  : (to[id]!, from[id]!);
              expect(half[id], inExclusiveRange(low, high), reason: why);
            }
          }
        }
      }
    }
    expect(slid, greaterThan(0));
  });

  testWidgets('a touch on the page where no button lies plays a step as one '
      'on the board does, and by day nothing; a busy button keeps its touch', (
    tester,
  ) async {
    final night = await _open(tester, recordedResults('results'));
    await _done(tester);
    final leave = tester.getRect(find.text(EndCopy.leave));
    final again = tester.getRect(find.byType(PrimaryButton));
    final page = tester.getRect(find.byType(EndBoardOverFoot));
    final free = [
      page.bottomLeft + const Offset(3, -3),
      page.bottomRight + const Offset(-3, -3),
      Offset(page.center.dx, (again.bottom + page.bottom) / 2),
      tester.getCenter(find.text('Insomniac').last),
    ];
    for (final at in free) {
      await pressAtLikeAFinger(tester, at);
      expect(night.on, isFalse, reason: 'by day at $at');
    }
    await _tapScrap(tester, EndCopy.whatHappened);
    await _done(tester);
    final last = night.story!.steps.length;
    for (var step = 1; step <= last; step++) {
      await pressAtLikeAFinger(tester, free[step % free.length]);
      await _done(tester);
      expect(night.step, step);
    }
    for (final act in EndAct.values) {
      await pumpEndBoardOn(tester, recordedResults('results'), busy: act);
      for (final at in [leave.center, again.center]) {
        await pressAtLikeAFinger(tester, at);
        expect(night.on && night.step == last, isTrue, reason: '$act at $at');
      }
    }
    await pumpEndBoardOn(tester, recordedResults('results'));
    await pressAtLikeAFinger(tester, free.first);
    expect(night.on, isFalse);
  });

  testWidgets('"Go on" is a button in every story until its last step: by '
      'finger, by keyboard and by a screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpEndBoardOn(tester, recordedResults('results'));
    final words = find.text(StoryCopy.goOn);
    final button = find.bySemanticsLabel(StoryCopy.goOn);
    expect(words, findsNothing, reason: 'not by day');
    final presses = <Future<void> Function()>[
      () => pressAtLikeAFinger(tester, tester.getCenter(words)),
      () async => tester.semantics.tap(find.semantics.byLabel(StoryCopy.goOn)),
      () async {
        bool focused() => tester
            .widget<PaperPiece>(
              find.ancestor(of: words, matching: find.byType(PaperPiece)),
            )
            .lifted;
        for (var i = 0; i < 20 && !focused(); i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
        }
        expect(focused(), isTrue, reason: 'the keyboard reaches it');
        // A key held down is one press.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      },
    ];
    for (final press in presses) {
      await _tapScrap(tester, EndCopy.whatHappened);
      await _done(tester);
      final night = tester
          .widget<EndNightScope>(find.byType(EndNightScope))
          .notifier!;
      final last = night.story!.steps.length;
      expect(last, greaterThan(1), reason: 'a story of several steps');
      var place = Rect.zero;
      for (var step = 0; step < last; step++) {
        expect(night.step, step);
        expect(words, findsOneWidget, reason: 'step $step of $last');
        expect(
          tester.getSemantics(button),
          matchesSemantics(
            label: StoryCopy.goOn,
            isButton: true,
            hasTapAction: true,
          ),
        );
        place = tester.getRect(button);
        expect(place.height, greaterThanOrEqualTo(48));
        await press();
        await _done(tester);
      }
      expect(night.step, last);
      expect(words, findsNothing, reason: 'nothing is left to go on to');
      expect(button, findsNothing);
      // Its place answers still, all of it, as the board does: back to the
      // result; while the last step plays, a press only finishes that.
      final corners = place.deflate(2);
      for (final at in [
        corners.topLeft,
        corners.bottomRight,
        corners.bottomLeft,
      ]) {
        night.back();
        await _done(tester);
        night.next();
        await tester.pump();
        await pressAtLikeAFinger(tester, at);
        expect(night.step, last, reason: 'the last step is seen first');
        await _done(tester);
        await pressAtLikeAFinger(tester, at);
        await _done(tester);
        expect(night.on, isFalse, reason: 'dead at $at of $place');
        night.open();
        while (night.step != last) {
          night.next();
        }
        await _done(tester);
      }
      await _tapBoard(tester);
      await _done(tester);
      expect(night.on, isFalse);
    }
    semantics.dispose();
  });

  for (final reduceMotion in const [false, true]) {
    testWidgets('a second quick press on the last "Go on" stays on the last '
        'step, reduce motion $reduceMotion', (tester) async {
      final night = await _open(
        tester,
        recordedResults('results'),
        reduceMotion: reduceMotion,
      );
      final last = night.story!.steps.length;
      await _tapScrap(tester, EndCopy.whatHappened);
      await _done(tester);
      for (final apart in const [50, 100, 300]) {
        while (night.step != last - 1) {
          night.step! < last ? night.next() : night.back();
        }
        await _done(tester);
        final at = tester.getCenter(find.text(StoryCopy.goOn));
        await pressAtLikeAFinger(tester, at);
        expect(night.step, last);
        await tester.pump(Duration(milliseconds: apart));
        await pressAtLikeAFinger(tester, at);
        expect(night.step, last, reason: '$apart ms apart');
        await _done(tester);
      }
      await _tapBoard(tester);
      expect(night.on, isFalse, reason: 'a later press leads back');
    });
  }

  testWidgets('the player\'s own swaps in the foot, hidden at night, take no '
      'touch from the page', (tester) async {
    final night = await _open(
      tester,
      recordedResults('results_five'),
      reduceMotion: true,
    );
    final line = tester.getRect(find.byType(EndOwnLine));
    await _tapScrap(tester, EndCopy.whatHappened);
    for (final (i, at) in [
      line.centerLeft + const Offset(4, 0),
      line.center,
      line.centerRight - const Offset(4, 0),
    ].indexed) {
      await pressAtLikeAFinger(tester, at);
      expect(night.step, i + 1, reason: 'at $at of $line');
    }
  });

  testWidgets('a card that slides to make room is moved, not painted again', (
    tester,
  ) async {
    final night = await _open(tester, endTen(), screen: const Size(411, 915));
    await _tapScrap(tester, EndCopy.whatHappened);
    await _done(tester);
    // Every card not turning to another face.
    List<Element> resting() => [
      for (final e in _nightCards.evaluate())
        if (e.findAncestorWidgetOfExactType<RevealTurn>() == null) e,
    ];
    double top(Element e) =>
        (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dy -
        tester.getRect(find.byType(NightBoard)).top;
    // A middle card under the players' as they slide off it.
    int orderOf(Finder card) =>
        tester.allWidgets.toList().indexOf(tester.widget(card));
    final painted = <RenderObject>{};
    var slid = 0;
    while (night.goesOn) {
      night.next();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      final cards = resting();
      final from = cards.map(top).toList();
      debugOnProfilePaint = painted.add;
      await tester.pump(const Duration(milliseconds: 32));
      debugOnProfilePaint = null;
      for (final place in night.current!.places.whereType<CenterPlace>()) {
        final middle = find.byKey(night.placeKey(place));
        if (middle.evaluate().isEmpty) continue;
        final first = night.placed.whereType<PlayerPlace>().first;
        expect(
          orderOf(middle),
          lessThan(orderOf(find.byKey(night.placeKey(first)))),
        );
      }
      for (final (i, card) in cards.indexed) {
        if (top(card) == from[i]) continue;
        slid++;
        expect(painted, isNot(contains(card.renderObject)));
      }
      painted.clear();
      await _done(tester);
    }
    expect(slid, greaterThan(0), reason: 'a night whose rows slide');
  });

  testWidgets('the moon rises between the sky plate and the roofs', (
    tester,
  ) async {
    await _open(tester, recordedResults('results'));
    await _tapScrap(tester, EndCopy.whatHappened);
    await _done(tester);
    expect(
      find.descendant(
        of: find.byType(LayeredArt),
        matching: find.byType(NightMoon),
      ),
      findsOneWidget,
    );
  });
}
