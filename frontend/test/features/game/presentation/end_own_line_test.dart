import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/features/game/domain/end_board_marks.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/domain/night_timeline.dart';
import 'package:midnight_village/features/game/domain/own_line.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_foot.dart';
import 'package:midnight_village/features/game/presentation/end/end_night.dart';
import 'package:midnight_village/features/game/presentation/end/end_own_line.dart';
import 'package:midnight_village/features/game/presentation/end/end_words.dart';

import '../../../helpers/end_board_plans.dart';
import '../../../helpers/end_board_pump.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/own_line_drawn.dart';
import '../../../helpers/said.dart';
import '../../../helpers/test_fonts.dart';
import '../../../helpers/truncated_text.dart';

// The one line over the foot about this phone's own card, drawn
// (`EndOwnLine`; docs/specs/frontend/end-board.md, section 3a). On every
// recorded game, for every seat: end_own_line_sweep_test.dart.

void main() {
  setUpAll(loadAppFonts);
  final told = toldResults();

  // Ana, whom Dev swapped with Ben; 20 letters is the longest name there is.
  testWidgets('the longest names are drawn whole at 360 and text 1.6: the '
      'faces, then "swapped" give way', (tester) async {
    for (final size in [endShort, endPhone]) {
      onPhone(tester, size);
      for (final (doer, other, swapped) in [
        ('Dev', 'Esmeralda', true),
        ('Dev', 'Rosalind Fairweather', true),
        ('Christopher', 'Rosalind Fairweather', true),
        ('Maximilian Alexander', 'Ben', true),
        ('Maximilian Alexander', 'Rosalind Fairweather', false),
        ('Rosalind Fairweather', 'Christopher', false),
        ('Bartholomewsonington', 'Ben', true),
        ('Dev', 'Bartholomewsonington', false),
      ]) {
        final why = '$size, $doer, $other';
        await tester.pumpWidget(const SizedBox());
        await pumpEndBoardOn(
          tester,
          widened(
            recordedResults('results'),
            rename: {'Dev': doer, 'Ben': other},
          ),
          scale: 1.6,
        );
        final line = drawnLine(tester);
        expect(line.kind, OwnLineKind.swap, reason: why);
        Finder inLine(String text) => find.descendant(
          of: find.byType(EndOwnLine),
          matching: find.text(text),
        );
        expect(line.doer!.lines.join(' '), doer, reason: why);
        expect(line.other!.lines.join(' '), other, reason: why);
        for (final part in [...line.doer!.lines, ...line.other!.lines]) {
          expect(inLine(part), findsOneWidget, reason: why);
        }
        expect(
          inLine(EndCopy.swapped),
          swapped ? findsOneWidget : findsNothing,
          reason: why,
        );
        expect((line.doerFaced, line.faced), (false, false), reason: why);
        expectNowIsYours(tester, why);
        expect(truncatedText(tester), isEmpty, reason: why);
        expect(tester.takeException(), isNull, reason: why);
        expect(
          tester.getRect(ownLineBox.first).right,
          lessThanOrEqualTo(size.width - Space.sm + 0.01),
          reason: why,
        );
      }
    }
  });

  testWidgets('"swapped" is as large as the name over it, in the names\' own '
      'face where the line leaves the room', (tester) async {
    for (final (doer, size, small) in [
      ('Dev', const Size(412, 915), false),
      ('Christopher', endPhone, true),
    ]) {
      onPhone(tester, size);
      await tester.pumpWidget(const SizedBox());
      await pumpEndBoardOn(
        tester,
        widened(recordedResults('results'), rename: {'Dev': doer}),
      );
      TextStyle style(String text) => tester
          .widget<Text>(
            find.descendant(
              of: find.byType(EndOwnLine),
              matching: find.text(text),
            ),
          )
          .style!;
      final type = EndWords.of(tester.element(find.byType(EndOwnLine))).type;
      expect(style(EndCopy.swapped), style(doer), reason: doer);
      expect(
        style(doer).fontSize,
        (small ? type.tag : type.name).fontSize,
        reason: doer,
      );
    }
  });

  testWidgets('its room is there from the first frame, and it comes in as the '
      'reveal ends without moving anything', (tester) async {
    onPhone(tester, endPhone);
    await pumpEndBoardOn(tester, recordedResults('results_five'), reveal: true);
    final window = tester.getRect(find.byType(EndBoardWindow));
    final paper = tester.getRect(ownLineBox.first);
    final foot = tester.getRect(find.text(EndCopy.whatHappened));
    expect(ownLineSeen(tester), 0);
    await tester.pumpAndSettle();
    expect(ownLineSeen(tester), 1);
    expect(tester.getRect(find.byType(EndBoardWindow)), window);
    expect(tester.getRect(ownLineBox.first), paper);
    expect(tester.getRect(find.text(EndCopy.whatHappened)), foot);
  });

  testWidgets('a tap on the folded line plays What happened; the line is put '
      'away, and comes back with the result', (tester) async {
    for (final (size, scrolls, taught) in [
      (const Size(412, 915), false, false),
      (const Size(412, 915), false, true),
      (endPhone, true, true),
      // Until a story's end was reached its room is kept, for "Go on".
      (endPhone, true, false),
    ]) {
      final why = '$size, taught $taught';
      onPhone(tester, size);
      await tester.pumpWidget(const SizedBox());
      await pumpEndBoardOn(
        tester,
        recordedResults('results_five'),
        storyTaught: taught,
      );
      final night = tester
          .widget<EndNightScope>(find.byType(EndNightScope))
          .notifier!;
      expect(drawnPlan(tester).scrolls, scrolls, reason: why);
      Rect window() => tester.getRect(find.byType(EndBoardWindow));
      Rect leave() => tester.getRect(find.text(EndCopy.leave));
      final (day, foot) = (window(), leave());
      expect(drawnLine(tester).kind, OwnLineKind.folded);
      final cost = EndFootBand.lineCost(drawnLine(tester), size.height);
      expect(cost, greaterThan(0), reason: why);
      final at = tester.getCenter(ownLineBox.first);
      await pressAtLikeAFinger(tester, at);
      await tester.pumpAndSettle();
      expect(night.on, isTrue, reason: why);
      expect(leave(), foot, reason: why);
      if (scrolls && taught) {
        // The board shows down into its room.
        expect(find.byType(EndOwnLine), findsNothing);
        expect(window().topLeft, day.topLeft);
        expect(window().height, closeTo(day.height + cost, 0.01));
      } else {
        expect(ownLineSeen(tester), 0);
        expect(window(), day);
        // Its empty place is no way back.
        await pressAtLikeAFinger(tester, at);
        await tester.pumpAndSettle();
        expect(night.on, isTrue);
      }
      night.close();
      await tester.pumpAndSettle();
      expect(ownLineSeen(tester), 1, reason: why);
      expect((window(), leave()), (day, foot), reason: why);
    }
  });

  testWidgets('a board scrolled to its end by day stands there again after '
      'What happened', (tester) async {
    for (final sample in ['results_five', 'results_ten_moved']) {
      onPhone(tester, endPhone);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(const SizedBox());
      await pumpEndBoardOn(
        tester,
        recordedResults(sample),
        controller: controller,
      );
      final night = tester
          .widget<EndNightScope>(find.byType(EndNightScope))
          .notifier!;
      final end = controller.position.maxScrollExtent;
      expect(end, greaterThan(0), reason: sample);
      controller.jumpTo(end);
      await tester.pump();
      night.open();
      await tester.pump();
      expect(controller.offset, closeTo(end, 1), reason: sample);
      await tester.pumpAndSettle();
      night.close();
      await tester.pumpAndSettle();
      expect(controller.offset, end, reason: sample);
      expect(controller.position.maxScrollExtent, end, reason: sample);
    }
  });

  testWidgets('a line that says it all takes no tap, nor does one not yet '
      'there', (tester) async {
    onPhone(tester, endPhone);
    Future<EndNight> tap(String sample, int seat, {bool reveal = false}) async {
      await tester.pumpWidget(const SizedBox());
      await pumpEndBoardOn(
        tester,
        recordedResults(sample),
        viewer: seat,
        reveal: reveal,
      );
      final night = tester
          .widget<EndNightScope>(find.byType(EndNightScope))
          .notifier!;
      await pressAtLikeAFinger(tester, tester.getCenter(ownLineBox.first));
      await tester.pumpAndSettle();
      return night;
    }

    expect((await tap('results_five', 3)).on, isFalse);
    expect(drawnLine(tester).kind, OwnLineKind.stayed);
    expect((await tap('results_practice', 0)).on, isFalse);
    expect(drawnLine(tester).kind, OwnLineKind.swap);
    // The touch settles the reveal, and nothing else.
    expect((await tap('results_five', 0, reveal: true)).on, isFalse);
    expect(drawnLine(tester).kind, OwnLineKind.folded);
    expect(ownLineSeen(tester), 1);
  });

  testWidgets('a screen reader hears the banner, then the line, then the '
      'board, then the foot; the line is no button', (tester) async {
    final semantics = tester.ensureSemantics();
    onPhone(tester, endPhone);
    for (final (sample, seat, words) in [
      ('results_five', 3, 'Your card stayed: you are still the Troublemaker.'),
      ('results_five', 0, 'You were Seer, now Seer: 2 swaps.'),
      ('results_practice', 0, null),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await pumpEndBoardOn(tester, recordedResults(sample), viewer: seat);
      final heard = [
        for (final n in tester.semantics.simulatedAccessibilityTraversal())
          n.label,
      ];
      final line = drawnLine(tester).spoken;
      if (words != null) expect(line, words);
      expect(heard[1], line);
      expect(heard.first, contains('hanged'));
      expect(heard[2], endsWith('Won.'));
      expect(
        heard.indexOf(EndCopy.whatHappened),
        greaterThan(heard.lastIndexWhere((l) => l.contains('Votes'))),
      );
      expect(
        tester.getSemantics(said(line)),
        isNot(isSemantics(isButton: true)),
      );
      expect(
        tester.getSemantics(said(line)),
        isSemantics(hasTapAction: drawnLine(tester).kind == OwnLineKind.folded),
        reason: 'only the folded line is pressed, as a finger presses it',
      );
    }
    semantics.dispose();
  });

  testWidgets('a role asleep in the middle: its card comes up out of the row, '
      'and goes down again', (tester) async {
    onPhone(tester, endPhone);
    await pumpEndBoardOn(tester, recordedResults('results_three_players'));
    final night = tester
        .widget<EndNightScope>(find.byType(EndNightScope))
        .notifier!;
    double lift(int i) => tester
        .widget<AnimatedSlide>(
          find.descendant(
            of: find.byKey(night.placeKey(CenterPlace(i))),
            matching: find.byType(AnimatedSlide),
          ),
        )
        .offset
        .dy;
    night.open();
    await tester.pumpAndSettle();
    while (night.current?.asleep.isEmpty ?? true) {
      night.next();
      await tester.pumpAndSettle();
    }
    expect(night.current!.asleep, [0, 1]);
    expect([lift(0), lift(1)], everyElement(lessThan(-0.3)));
    expect(lift(2), 0);
    night.back();
    await tester.pumpAndSettle();
    expect([for (var i = 0; i < 3; i++) lift(i)], everyElement(0));
  });

  testWidgets('Play again during the reveal: a guest\'s own marked card ends '
      'whole in view', (tester) async {
    for (final size in endScreens) {
      onPhone(tester, size);
      for (final MapEntry(key: name, value: results) in told.entries) {
        for (final (i, seat) in outcomeOf(results).seats.indexed) {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          var marked = false;
          Future<void> pump() => pumpEndBoardOn(
            tester,
            results,
            viewer: i,
            host: false,
            controller: controller,
            reveal: true,
            marks: marked ? EndMarks(again: {seat.id}) : EndMarks.none,
            onMark: () => marked = true,
          );
          await tester.pumpWidget(const SizedBox());
          await pump();
          if (!drawnPlan(tester).scrolls) continue;
          await tester.pump(const Duration(milliseconds: 1500));
          await pressLikeAFinger(tester, find.text(EndCopy.playAgain));
          expect(marked, isTrue);
          await pump();
          await tester.pumpAndSettle();
          expect(
            controller.offset,
            closeTo(youInView(drawnPlan(tester), controller.offset), 0.5),
            reason: '$size $name ${seat.name}',
          );
        }
      }
    }
  });
}
