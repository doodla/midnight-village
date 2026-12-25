import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/death_mark.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sliced_art.dart';
import 'package:midnight_village/design_system/primitives/vote_tag.dart';
import 'package:midnight_village/design_system/primitives/you_seal.dart';
import 'package:midnight_village/design_system/skin/end_art.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/features/game/domain/end_banner.dart';
import 'package:midnight_village/features/game/domain/end_board_marks.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_cards.dart';
import 'package:midnight_village/features/game/presentation/end/end_foot.dart';
import 'package:midnight_village/features/game/presentation/end/end_own_line.dart';

import '../../../helpers/end_board_plans.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/truncated_text.dart';
import '../../../helpers/end_board_pump.dart';
import '../../../helpers/finger.dart';

// The static end board on the real fonts (the sweep of every sample, phone and
// text size is the screen sweep (`end_board_pages.dart`)): the banner in at most three
// lines, even for three long names hanged and the Werewolves winning; the two feet; the one seal; the red banner only when the
// Werewolf team or the Tanner wins; the numbers that are also a part's own.

Future<void> _pump(
  WidgetTester tester,
  Map<String, dynamic> results, {
  Size size = const Size(360, 780),
  double scale = 1,
  int viewer = 0,
  bool host = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await pumpEndBoardOn(
    tester,
    results,
    viewer: viewer,
    host: host,
    scale: scale,
  );
}

/// Three players hanged with long names and the Werewolves win: the longest
/// banner there is (a recording's players renamed and killed by the vote: no
/// game ends so, and the test says so).
Map<String, dynamic> _threeLongNamesHanged() => offContractResults(
  'results_werewolves_win',
  offContract: true,
  edit: (results) {
    final players = (results['players'] as List).cast<Map<String, dynamic>>();
    const names = ['Bartholomew', 'Maximiliano', 'Wolfgangamadeus'];
    for (var i = 0; i < 3; i++) {
      players[i]['display_name'] = names[i];
      players[i]['is_eliminated'] = true;
      players[i]['elimination_reason'] = 'vote';
    }
  },
);

void main() {
  group('the banner takes any sentence', () {
    for (final width in [360.0, 390.0]) {
      for (final scale in [1.0, 1.3, 1.6]) {
        testWidgets('three long names hanged, the Werewolves win, at '
            '${width.toInt()} wide, text x$scale', (tester) async {
          final results = _threeLongNamesHanged();
          await _pump(
            tester,
            results,
            size: Size(width, 780),
            scale: scale,
            viewer: 3,
          );
          expect(tester.takeException(), isNull);
          final outcome = GameOutcome.fromJson(results);
          final banner = endBannerOf(outcome, outcome.seats[3].id);
          expect(banner.red, isTrue);
          final words = find.descendant(
            of: find.byType(BannerSlice),
            matching: find.byType(Text),
          );
          final lines = [
            for (final e in words.evaluate()) (e.widget as Text).data!,
          ];
          expect(lines.length, inInclusiveRange(2, 3));
          for (final e in words.evaluate()) {
            final rect = tester.getRect(find.byWidget(e.widget));
            expect(rect.left, greaterThanOrEqualTo(-1));
            expect(rect.right, lessThanOrEqualTo(width + 1));
          }
          // A name is whole or not in the sentence at all.
          final said = lines.join(' ');
          for (final name in [
            'Bartholomew',
            'Maximiliano',
            'Wolfgangamadeus',
          ]) {
            final cut = RegExp(
              '${name.substring(0, 4)}\\w*',
            ).allMatches(said).map((m) => m[0]!).where((w) => w != name);
            expect(cut, isEmpty, reason: '$name cut in "$said"');
          }
          // And the board under it is still whole.
          expect(truncatedText(tester), isEmpty);
        });
      }
    }

    for (final size in const [Size(411, 915), Size(360, 780)]) {
      for (final scale in [1.0, 1.3, 1.6]) {
        testWidgets('a tie with No one hangs a 20-letter name, whole, at '
            '${size.width.toInt()} wide, text x$scale', (tester) async {
          const name = 'Wolfgangamadeusmozar';
          final results = threeAllWithNoOne(hanged: name);
          for (final viewer in [0, 1, 3]) {
            await _pump(
              tester,
              results,
              size: size,
              scale: scale,
              viewer: viewer,
              host: viewer == 0,
            );
            expect(tester.takeException(), isNull);
            final words = find.descendant(
              of: find.byType(BannerSlice),
              matching: find.byType(Text),
            );
            final said = [
              for (final e in words.evaluate()) (e.widget as Text).data!,
            ].join(' ');
            expect(said, startsWith('A tie hangs $name. '));
            expect(find.bySemanticsLabel(said), findsOneWidget);
          }
        });
      }
    }

    testWidgets('where the tie has no room for a long name of two words, the '
        'name stays and the tie goes', (tester) async {
      const name = 'Rosalind Fairweather';
      for (final viewer in [0, 1]) {
        await _pump(
          tester,
          threeAllWithNoOne(hanged: name),
          scale: 1.6,
          viewer: viewer,
          host: viewer == 0,
        );
        expect(tester.takeException(), isNull);
        final words = find.descendant(
          of: find.byType(BannerSlice),
          matching: find.byType(Text),
        );
        final said = [
          for (final e in words.evaluate()) (e.widget as Text).data!,
        ].join(' ');
        expect(said, startsWith('$name hanged. '));
      }
    });

    testWidgets('a sentence of two parts is two lines, never one', (
      tester,
    ) async {
      await _pump(tester, recordedResults('results_doppelganger'));
      final lines = find.descendant(
        of: find.byType(BannerSlice),
        matching: find.byType(Text),
      );
      expect(lines.evaluate().length, 2);
    });

    testWidgets('a word wider than the room keeps 24 and stops growing', (
      tester,
    ) async {
      final results = recordedResults('results_tie');
      final players = (results['players'] as List).cast<Map<String, dynamic>>();
      players[2]['display_name'] = 'Wolfgangamadeusmozart';
      await _pump(tester, results, scale: 1.6);
      expect(tester.takeException(), isNull);
      for (final e
          in find
              .descendant(
                of: find.byType(BannerSlice),
                matching: find.byType(Text),
              )
              .evaluate()) {
        final rect = tester.getRect(find.byWidget(e.widget));
        expect(rect.right, lessThanOrEqualTo(360 + 1));
      }
    });
  });

  group('the foot', () {
    testWidgets('the host: What happened, Leave, the amber Play again; no '
        'Edit deck', (tester) async {
      await _pump(tester, recordedResults('results'));
      // "What happened" on one line, or two where one leaves the middle
      // cards no room.
      expect(find.bySemanticsLabel(EndCopy.whatHappened), findsOneWidget);
      for (final word in ['Leave', 'Play again']) {
        expect(find.text(word), findsOneWidget, reason: word);
      }
      expect(find.text('Edit deck'), findsNothing);
      expect(find.byType(PrimaryButton), findsOneWidget);
    });

    testWidgets('a guest: Leave, the amber Play again and who starts the '
        'next game, on a slip', (tester) async {
      await _pump(tester, recordedResults('results'), viewer: 1, host: false);
      expect(find.text('Leave'), findsOneWidget);
      expect(
        find.widgetWithText(PaperSlip, 'Are you in?\nAna starts.'),
        findsOneWidget,
      );
      expect(_markedTag(), findsNothing);
      expect(find.text('Edit deck'), findsNothing);
      expect(
        find.widgetWithText(PrimaryButton, EndCopy.playAgain),
        findsOneWidget,
      );
    });

    testWidgets(
      'a guest\'s Play again, marked, is the Go again stamp that calls '
      'onMark; the amber is gone',
      (tester) async {
        var marks = 0;
        final results = recordedResults('results_marked');
        final dev = GameOutcome.fromJson(results).seats[3];
        expect(dev.name, 'Dev');
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 780);
        addTearDown(tester.view.reset);
        await pumpEndBoardOn(
          tester,
          results,
          viewer: 3,
          host: false,
          onMark: () => marks++,
        );
        expect(_markedTag(), findsOneWidget);
        expect(find.byType(PrimaryButton), findsNothing);
        expect(
          tester.getSize(_markedTag()).height,
          greaterThanOrEqualTo(ButtonSize.large.primaryHeight),
        );
        await pressLikeAFinger(tester, _markedTag());
        await tester.pump();
        expect(marks, 1);
      },
    );

    testWidgets('every name and the host\'s line whole on the guest\'s '
        'foot, marked, at 360x780 and text 1.6', (tester) async {
      for (final scale in [1.0, 1.6]) {
        await _pump(
          tester,
          recordedResults('results_marked'),
          viewer: 3,
          host: false,
          scale: scale,
        );
        expect(truncatedText(tester), isEmpty, reason: 'x$scale');
        expect(
          find.bySemanticsLabel('Ana starts the next game.'),
          findsOneWidget,
        );
      }
    });

    testWidgets('every touch target is 48 tall, scraps included', (
      tester,
    ) async {
      await _pump(tester, recordedResults('results'));
      for (final scrap in find.byType(PaperScrap).evaluate()) {
        expect(
          tester.getSize(find.byWidget(scrap.widget)).height,
          greaterThanOrEqualTo(48),
        );
      }
      expect(
        tester.getSize(find.byType(PrimaryButton)).height,
        greaterThanOrEqualTo(48),
      );
    });

    testWidgets('no timeline, no "What happened"', (tester) async {
      final results = recordedResults('results');
      results['night_timeline'] = null;
      await _pump(tester, results);
      expect(find.bySemanticsLabel(EndCopy.whatHappened), findsNothing);
      expect(find.text('Play again'), findsOneWidget);
    });
  });

  group('the board', () {
    testWidgets('a marked player\'s card wears its stamp and says so; a gone '
        'player\'s card wears its stamp, hangs crooked and says so', (
      tester,
    ) async {
      await _pump(tester, recordedResults('results_left'));
      final cards = {
        for (final c in tester.widgetList<BoardCard>(find.byType(BoardCard)))
          c.name: c,
      };
      final plan = tester
          .widget<EndBoardWindow>(find.byType(EndBoardWindow))
          .plan;
      final fin = plan.cards.firstWhere((c) => c.name == 'Fin');
      expect(cards['Fin']!.angle, fin.leftAngle);
      expect(cards['Fin']!.semantics, contains(EndCopy.leftWord));
      final dev = plan.cards.firstWhere((c) => c.name == 'Dev');
      expect(cards['Dev']!.angle, dev.angle);
      expect(cards['Dev']!.semantics, contains(EndCopy.againWord));
      expect(cards['Ana']!.semantics, isNot(contains(EndCopy.againWord)));
      expect(_boardTags(EndCopy.leftTag), findsOneWidget);
      expect(_boardTags(EndCopy.againTag), findsOneWidget);
    });

    test('a stamp is as much wider and taller than its word as the plan '
        'keeps', () {
      expect(
        InkStamp.across(InkStamp.tight, inner: false),
        EndMetrics.stampAcross,
      );
      expect(InkStamp.down(InkStamp.tight, inner: false), EndMetrics.stampDown);
    });

    testWidgets('a mark as it comes changes the card, not the plan', (
      tester,
    ) async {
      final results = recordedResults('results');
      await _pump(tester, results);
      EndBoardWindow window() =>
          tester.widget<EndBoardWindow>(find.byType(EndBoardWindow));
      final plan = window().plan;
      final ben = GameOutcome.fromJson(results).seats[1].id;
      await pumpEndBoardOn(tester, results, marks: EndMarks(again: {ben}));
      expect(identical(window().plan, plan), isTrue);
      expect(_boardTags(EndCopy.againTag), findsOneWidget);
    });

    testWidgets('this phone\'s mark set, its own card glides into view; '
        'another\'s moves nothing', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.reset);
      final results = widened(
        recordedResults('results_doppelganger'),
        add: 2,
        rename: longEndNames,
      );
      final seats = GameOutcome.fromJson(results).seats;
      final me = seats.length - 1;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Future<void> pump(EndMarks marks) => pumpEndBoardOn(
        tester,
        results,
        viewer: me,
        host: false,
        controller: controller,
        marks: marks,
      );
      await pump(EndMarks.none);
      await tester.pumpAndSettle();
      final plan = tester
          .widget<EndBoardWindow>(find.byType(EndBoardWindow))
          .plan;
      expect(plan.scrolls, isTrue);
      final from = youInView(plan, 0) == 0
          ? controller.position.maxScrollExtent
          : 0.0;
      controller.jumpTo(from);
      await tester.pump();
      expect(youInView(plan, from), isNot(from));
      await pump(EndMarks(again: {seats.first.id}));
      await tester.pumpAndSettle();
      expect(controller.offset, from);
      await pump(EndMarks(again: {seats.first.id, seats[me].id}));
      await tester.pumpAndSettle();
      expect(controller.offset, closeTo(youInView(plan, from), 0.5));
    });

    testWidgets('a board that scrolls is drawn at its opening from its first '
        'frame, whoever holds the scroll', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.reset);
      final results = widened(
        recordedResults('results_doppelganger'),
        add: 2,
        rename: longEndNames,
      );
      final controller = ScrollController();
      addTearDown(controller.dispose);
      for (final given in [controller, null]) {
        double? first;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          first = tester
              .state<ScrollableState>(
                find.descendant(
                  of: find.byType(EndBoardWindow),
                  matching: find.byType(Scrollable),
                ),
              )
              .position
              .pixels;
        });
        await pumpEndBoardOn(tester, results, controller: given);
        final plan = tester
            .widget<EndBoardWindow>(find.byType(EndBoardWindow))
            .plan;
        expect(plan.scrolls, isTrue);
        expect(plan.initialScroll, greaterThan(0));
        expect(first, plan.initialScroll);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the seal is on the viewer\'s card alone', (tester) async {
      await _pump(tester, recordedResults('results'), viewer: 2);
      expect(find.byType(YouSeal), findsOneWidget);
    });

    testWidgets('a ribbon on each hanged card, and a tag for each vote on '
        'the hanged', (tester) async {
      await _pump(tester, recordedResults('results'));
      // Fin hanged and Esme, the Hunter's pick: two ribbons; four votes on Fin.
      expect(find.byType(DeathRibbon), findsNWidgets(2));
      expect(find.byType(VoteTag), findsNWidgets(4));
    });

    testWidgets('red banner only when the Werewolf team or the Tanner wins', (
      tester,
    ) async {
      final wins = {
        'results': false,
        'results_tie': false,
        'results_three_players': false,
        'results_doppelganger': false,
        'results_werewolves_win': true,
        'results_nobody_dies': true,
        'results_tanner_alone': true,
      };
      for (final MapEntry(key: sample, value: red) in wins.entries) {
        final n = (recordedResults(sample)['players'] as List).length;
        for (var viewer = 0; viewer < n; viewer++) {
          await _pump(tester, recordedResults(sample), viewer: viewer);
          final arts = tester
              .widgetList<SlicedArt>(find.byType(SlicedArt))
              .map((a) => a.art.piece);
          expect(
            arts.contains(EndPiece.bannerRed),
            red,
            reason: '$sample for seat $viewer',
          );
          expect(arts.contains(EndPiece.banner), !red);
        }
      }
    });

    testWidgets('ten players scroll between the fixed banner and the fixed '
        'foot; the end of the board is reachable', (tester) async {
      final ten = widened(
        recordedResults('results_doppelganger'),
        add: 2,
        rename: longEndNames,
      );
      await _pump(tester, ten);
      final scroll = find.byType(SingleChildScrollView);
      expect(scroll, findsOneWidget);
      final top = tester.getTopLeft(find.text('Play again'));
      final banner = tester.getTopLeft(find.byType(BannerSlice));
      await tester.drag(scroll, const Offset(0, -2000));
      await tester.pump();
      expect(
        (tester.getTopLeft(find.text('Play again')) - top).distance,
        lessThan(0.01),
      );
      expect(tester.getTopLeft(find.byType(BannerSlice)), banner);
      final view = tester.state<ScrollableState>(find.byType(Scrollable));
      expect(
        view.position.pixels,
        closeTo(view.position.maxScrollExtent, 0.01),
      );
      expect(view.position.maxScrollExtent, greaterThan(0));
    });

    testWidgets('six players fit one screen, or pass it by less than their '
        'own card\'s line takes', (tester) async {
      await _pump(tester, recordedResults('results_nobody_dies'));
      expect(find.byType(SingleChildScrollView), findsNothing);
      await _pump(tester, recordedResults('results_moved_dead_card'));
      final plan = tester
          .widget<EndBoardWindow>(find.byType(EndBoardWindow))
          .plan;
      expect(
        plan.boardHeight - plan.viewHeight,
        lessThan(
          EndFootBand.lineCost(
            tester.widget<EndOwnLine>(find.byType(EndOwnLine)).line,
            780,
          ),
        ),
      );
    });
  });

  testWidgets('a strand\'s twine runs down its left column, and level across '
      'to each tag beside it, never behind another card\'s', (tester) async {
    var across = 0;
    for (final MapEntry(key: name, value: results) in toldResults().entries) {
      for (final size in endScreens) {
        await tester.pumpWidget(const SizedBox());
        await _pump(tester, results, size: size);
        final plan = tester
            .widget<EndBoardWindow>(find.byType(EndBoardWindow))
            .plan;
        for (final c in plan.cards) {
          if (c.pin == null) continue;
          final why = '$name, $size, ${c.name}';
          final routes = StrandTwines.routesOf(c);
          final beside = c.tags.where((t) => t.column > 0).toList();
          expect(routes.length, 1 + beside.length, reason: why);
          final (last, down) = routes.first;
          final left = c.tags.where((t) => t.column == 0);
          expect(left.map((t) => t.rect), contains(last), reason: why);
          expect(
            left.map((t) => t.rect.top),
            everyElement(lessThanOrEqualTo(last.top)),
          );
          expect(down.to.dy, last.center.dy, reason: why);
          for (final (tag, route) in routes.skip(1)) {
            across++;
            expect(beside.map((t) => t.rect), contains(tag), reason: why);
            expect(route.from.dy, route.to.dy, reason: why);
            // Seen between the two tags alone.
            final between = c.tags.where(
              (t) =>
                  t.rect.center.dy == tag.center.dy &&
                  t.rect.right > route.from.dx &&
                  t.rect.left < tag.left,
            );
            expect(between.length, 1, reason: why);
          }
        }
      }
    }
    expect(across, greaterThan(0));
  });

  group('the numbers that are also a part\'s own', () {
    test('the tag, the ribbon, the slip and the lantern', () {
      expect(EndMetrics.tagApron, VoteTag.apron);
      expect(EndMetrics.tagLeast, VoteTag.defaultHeight);
      expect(EndMetrics.ribbonInside, DeathMark.ribbonInside);
      expect(EndMetrics.ribbonTurn, DeathMark.ribbonTurn);
      expect(EndMetrics.ribbonBacking, DeathMark.ribbonBacking);
      expect(EndMetrics.ribbonShadow, DeathMark.ribbonShadow);
      for (final w in [20.0, 64.0, 90.0, 117.0]) {
        expect(EndMetrics.ribbonWidth(w), DeathMark.ribbonWidth(w));
        expect(
          EndMetrics.ribbonHeight(EndMetrics.ribbonWidth(w)),
          closeTo(DeathMark.ribbonHeight(DeathMark.ribbonWidth(w)), 1e-9),
        );
      }
      expect(EndMetrics.lanternSize, EndArt.lanternSize);
      expect(EndMetrics.slipHeight, PaperScrap.paperHeight);
      final skin = SkinId.fallback.skin;
      expect(EndMetrics.slipRoom, 2 * Space.md + skin.parts.pinSize);
    });
  });
}

/// A guest's Play again once marked: the "Go again" stamp, in the foot.
Finder _markedTag() => find.descendant(
  of: find.byType(EndFootBand),
  matching: find.byWidgetPredicate(
    (w) => w is InkStamp && w.label == EndCopy.againTag,
  ),
);

Finder _boardTags(String word) => find.descendant(
  of: find.byType(EndBoardWindow),
  matching: find.byWidgetPredicate((w) => w is CardStamp && w.label == word),
);
