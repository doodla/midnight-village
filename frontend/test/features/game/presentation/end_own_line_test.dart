import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/design_system/primitives/swap_arrows.dart';
import 'package:midnight_village/features/game/domain/end_board.dart';
import 'package:midnight_village/features/game/domain/end_board_marks.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/domain/night_timeline.dart';
import 'package:midnight_village/features/game/domain/own_line.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_foot.dart';
import 'package:midnight_village/features/game/presentation/end/end_night.dart';
import 'package:midnight_village/features/game/presentation/end/end_own_line.dart';
import 'package:midnight_village/features/game/presentation/end/end_reveal.dart';
import 'package:midnight_village/features/game/presentation/end/end_words.dart';

import '../../../helpers/end_board_plans.dart';
import '../../../helpers/end_board_pump.dart';
import '../../../helpers/end_board_rules.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/said.dart';
import '../../../helpers/test_fonts.dart';
import '../../../helpers/truncated_text.dart';

// The one line over the foot about this phone's own card, drawn
// (`EndOwnLine`; docs/specs/frontend/end-board.md, section 3a), on every
// recorded game, for every seat.

EndBoardPlan _plan(WidgetTester tester) =>
    tester.widget<EndBoardWindow>(find.byType(EndBoardWindow)).plan;

Finder get _box => find.descendant(
  of: find.byType(EndOwnLine),
  matching: find.byWidgetPredicate(
    (w) =>
        w is SizedBox &&
        w.height ==
            find
                .byType(EndOwnLine)
                .evaluate()
                .map((e) => (e.widget as EndOwnLine).line.height)
                .first,
  ),
);

OwnLine _line(WidgetTester tester) =>
    tester.widget<EndOwnLine>(find.byType(EndOwnLine)).line;

/// How much of the line is seen now.
double _seen(WidgetTester tester) => tester
    .renderObjectList<RenderRevealPaint>(
      find.descendant(
        of: find.byType(EndOwnLine),
        matching: find.byType(RevealPaint),
      ),
    )
    .fold(1, (seen, r) => seen * r.seen);

Finder _inLine(Finder what) =>
    find.descendant(of: find.byType(EndOwnLine), matching: what);

/// "now" is said of you, never of another player: after one swap it stands in
/// one phrase with "You", every name before the arrows and your card alone
/// after it; after more, it is at least twice as far from the card before it
/// as from the one after.
void _nowIsYours(WidgetTester tester, String why) {
  final line = _line(tester);
  final cards = _inLine(find.byType(BoardCard));
  final held = tester.getRect(cards.last);
  if (line.kind == OwnLineKind.folded) {
    final now = tester.getRect(_inLine(find.text(EndCopy.now)));
    final after = held.left - now.right;
    expect(after, greaterThan(0), reason: why);
    expect(
      now.left - tester.getRect(cards.first).right,
      greaterThanOrEqualTo(2 * after),
      reason: why,
    );
    return;
  }
  const said = EndCopy.youNow;
  final you = tester.getRect(_inLine(find.text(said)));
  final arrows = tester.getRect(
    _inLine(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is SwapArrows,
      ),
    ).first,
  );
  final onCard = find.descendant(of: cards, matching: find.byType(Text));
  final others = _inLine(find.byType(Text)).evaluate().toSet()
    ..removeAll(onCard.evaluate())
    ..removeAll(_inLine(find.text(said)).evaluate());
  expect(others, isNotEmpty, reason: why);
  for (final other in others) {
    final box = other.renderObject! as RenderBox;
    expect(
      box.localToGlobal(box.size.topRight(Offset.zero)).dx,
      lessThan(arrows.left),
      reason: '$why: $other',
    );
  }
  expect(arrows.right, lessThan(you.left), reason: why);
  expect(held.left, greaterThan(you.right), reason: why);
  expect(held.left - you.right, lessThan(6), reason: why);
}

void _phone(WidgetTester tester, Size size) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
}

/// [plan] as it would be with no line in the foot, all its room the board's.
EndBoardPlan _withoutLine(
  WidgetTester tester,
  Map<String, dynamic> results, {
  required int viewer,
  required Size screen,
}) {
  final context = tester.element(find.byType(EndBoardWindow));
  final words = EndWords.of(context);
  final outcome = outcomeOf(results);
  final window = tester.getRect(find.byType(EndBoardWindow));
  final tall = EndMetrics.tallness(screen.height);
  final line =
      Space.xxs +
      _line(tester).height +
      Space.xs -
      (Space.sm + (Space.lgPlus - Space.sm) * tall);
  final type = words.type;
  return planEndBoard(
    outcome: outcome,
    viewerId: outcome.seats[viewer].id,
    isHost: true,
    hostName: null,
    screen: screen,
    boardTop: window.top + EndMetrics.roof,
    viewHeight: _plan(tester).viewHeight + line,
    nameLine: words.line(type.name),
    roleLine: words.line(type.tag),
    wordLine: words.line(type.tag),
    wordLeast: words.least(type.tag),
    measure: words.measure,
  );
}

/// What of the hanged [plan] shows as it first rests: each one's card, and
/// each vote on it, whole.
Set<String> _hangedSeen(EndBoardPlan plan) {
  final top = plan.scrolls ? plan.initialScroll : 0.0;
  final foot = top + plan.viewHeight - (plan.scrolls ? EndMetrics.lip : 0);
  bool whole(Rect r) => r.top >= top - 0.5 && r.bottom <= foot + 0.5;
  return {
    for (final c in plan.cards)
      if (c.hanged) ...{
        if (whole(c.rect)) c.name,
        for (final t in c.tags)
          if (whole(t.rect)) 'the votes on ${c.name}',
      },
  };
}

void main() {
  setUpAll(loadAppFonts);
  final told = toldResults();

  for (final scale in [1.0, 1.3, 1.6]) {
    for (final size in endScreens) {
      testWidgets('$size at text $scale: the line is whole and in view on '
          'every recorded game, and hides nothing of the hanged; votes that do '
          'not fit are cut by the foot, never out of sight', (tester) async {
        _phone(tester, size);
        final lost = <String>{}, outOfSight = <String>{};
        for (final MapEntry(key: name, value: results) in told.entries) {
          for (final (i, seat) in outcomeOf(results).seats.indexed) {
            final why = '$name, ${seat.name}';
            await tester.pumpWidget(const SizedBox());
            await pumpEndBoardOn(tester, results, viewer: i, scale: scale);
            expect(tester.takeException(), isNull, reason: why);
            final paper = tester.getRect(_box.first);
            final window = tester.getRect(find.byType(EndBoardWindow));
            expect(_seen(tester), 1, reason: why);
            expect(paper.top, greaterThanOrEqualTo(window.bottom), reason: why);
            expect(paper.left, greaterThanOrEqualTo(Space.sm), reason: why);
            expect(
              paper.right,
              lessThanOrEqualTo(size.width - Space.sm + 0.01),
              reason: why,
            );
            if (_line(tester).kind != OwnLineKind.stayed) {
              _nowIsYours(tester, why);
            }
            expect(_inLine(find.byType(PaperPiece)), findsNothing);
            final gone = _hangedSeen(
              _withoutLine(tester, results, viewer: i, screen: size),
            ).difference(_hangedSeen(_plan(tester)));
            lost.addAll(gone.map((what) => '$name: $what'));
            outOfSight.addAll(
              votesOutOfSight(_plan(tester)).map((what) => '$name: $what'),
            );
          }
        }
        expect(outOfSight, isEmpty);
        expect(lost, _lost[(size, scale)] ?? isEmpty);
      });
    }
  }

  // Ana, whom Dev swapped with Ben; 20 letters is the longest name there is.
  testWidgets('the longest names are drawn whole at 360 and text 1.6: the '
      'faces, then "swapped" give way', (tester) async {
    for (final size in [endShort, endPhone]) {
      _phone(tester, size);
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
        final line = _line(tester);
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
        _nowIsYours(tester, why);
        expect(truncatedText(tester), isEmpty, reason: why);
        expect(tester.takeException(), isNull, reason: why);
        expect(
          tester.getRect(_box.first).right,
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
      _phone(tester, size);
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
    _phone(tester, endPhone);
    await pumpEndBoardOn(tester, recordedResults('results_five'), reveal: true);
    final window = tester.getRect(find.byType(EndBoardWindow));
    final paper = tester.getRect(_box.first);
    final foot = tester.getRect(find.text(EndCopy.whatHappened));
    expect(_seen(tester), 0);
    await tester.pumpAndSettle();
    expect(_seen(tester), 1);
    expect(tester.getRect(find.byType(EndBoardWindow)), window);
    expect(tester.getRect(_box.first), paper);
    expect(tester.getRect(find.text(EndCopy.whatHappened)), foot);
  });

  testWidgets('a tap on the folded line plays What happened; the line is put '
      'away, and comes back with the result', (tester) async {
    for (final (size, scrolls) in [
      (const Size(412, 915), false),
      (endPhone, true),
    ]) {
      final why = '$size';
      _phone(tester, size);
      await tester.pumpWidget(const SizedBox());
      await pumpEndBoardOn(tester, recordedResults('results_five'));
      final night = tester
          .widget<EndNightScope>(find.byType(EndNightScope))
          .notifier!;
      expect(_plan(tester).scrolls, scrolls, reason: why);
      Rect window() => tester.getRect(find.byType(EndBoardWindow));
      Rect leave() => tester.getRect(find.text(EndCopy.leave));
      final (day, foot) = (window(), leave());
      expect(_line(tester).kind, OwnLineKind.folded);
      final cost = EndFootBand.lineCost(_line(tester), size.height);
      expect(cost, greaterThan(0), reason: why);
      final at = tester.getCenter(_box.first);
      await pressAtLikeAFinger(tester, at);
      await tester.pumpAndSettle();
      expect(night.on, isTrue, reason: why);
      expect(leave(), foot, reason: why);
      if (scrolls) {
        // The board shows down into its room.
        expect(find.byType(EndOwnLine), findsNothing);
        expect(window().topLeft, day.topLeft);
        expect(window().height, closeTo(day.height + cost, 0.01));
      } else {
        expect(_seen(tester), 0);
        expect(window(), day);
        // Its empty place is no way back.
        await pressAtLikeAFinger(tester, at);
        await tester.pumpAndSettle();
        expect(night.on, isTrue);
      }
      night.close();
      await tester.pumpAndSettle();
      expect(_seen(tester), 1, reason: why);
      expect((window(), leave()), (day, foot), reason: why);
    }
  });

  testWidgets('a board scrolled to its end by day stands there again after '
      'What happened', (tester) async {
    for (final sample in ['results_five', 'results_ten_moved']) {
      _phone(tester, endPhone);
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
    _phone(tester, endPhone);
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
      await pressAtLikeAFinger(tester, tester.getCenter(_box.first));
      await tester.pumpAndSettle();
      return night;
    }

    expect((await tap('results_five', 3)).on, isFalse);
    expect(_line(tester).kind, OwnLineKind.stayed);
    expect((await tap('results_practice', 0)).on, isFalse);
    expect(_line(tester).kind, OwnLineKind.swap);
    // The touch settles the reveal, and nothing else.
    expect((await tap('results_five', 0, reveal: true)).on, isFalse);
    expect(_line(tester).kind, OwnLineKind.folded);
    expect(_seen(tester), 1);
  });

  testWidgets('a screen reader hears the banner, then the line, then the '
      'board, then the foot; the line is no button', (tester) async {
    final semantics = tester.ensureSemantics();
    _phone(tester, endPhone);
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
      final line = _line(tester).spoken;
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
        isNot(isSemantics(hasTapAction: true)),
      );
    }
    semantics.dispose();
  });

  testWidgets('a role asleep in the middle: its card comes up out of the row, '
      'and goes down again', (tester) async {
    _phone(tester, endPhone);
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
      _phone(tester, size);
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
          if (!_plan(tester).scrolls) continue;
          await tester.pump(const Duration(milliseconds: 1500));
          await pressLikeAFinger(tester, find.text(EndCopy.playAgain));
          expect(marked, isTrue);
          await pump();
          await tester.pumpAndSettle();
          expect(
            controller.offset,
            closeTo(youInView(_plan(tester), controller.offset), 0.5),
            reason: '$size $name ${seat.name}',
          );
        }
      }
    }
  });
}

/// What the line does hide of the hanged as the board first rests, phone by
/// phone: the votes of these games only just fitted under their card without
/// it. The foot cuts the first of them, and a scroll shows the rest; the
/// hanged card itself is never hidden.
final _lost = <(Size, double), Set<String>>{
  (const Size(360, 640), 1): {'results_ten_moved: the votes on Jo'},
  (const Size(360, 640), 1.3): {
    'results: the votes on Fin',
    'results_doppelganger_drunk: the votes on Cleo',
    'results_doppelganger_insomniac: the votes on Cleo',
    'results_doppelganger_robber: the votes on Ana',
    'results_hunter_chain: the votes on Fin',
    'results_left: the votes on Fin',
    'results_marked: the votes on Fin',
    'results_practice: the votes on Scarecrow',
    'results_tanner: the votes on Dev',
    'results_tie: the votes on Dev',
  },
  (const Size(360, 640), 1.6): {
    'results_doppelganger: the votes on Cleo',
    'results_five: the votes on Cleo',
    'results_no_one_ties: the votes on Dev',
    'results_practice: the votes on Scarecrow',
    'results_three_players: the votes on Ana',
  },
  (const Size(360, 780), 1.6): {
    'results: the votes on Fin',
    'results_hunter_chain: the votes on Fin',
    'results_left: the votes on Fin',
    'results_marked: the votes on Fin',
    'results_tanner: the votes on Dev',
    'results_tanner_alone: the votes on Dev',
  },
  (const Size(390, 844), 1.6): {
    'results_hunter_chain: the votes on Fin',
    'results_ten_moved: the votes on Jo',
  },
};
