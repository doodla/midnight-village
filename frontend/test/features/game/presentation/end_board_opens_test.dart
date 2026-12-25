import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';

import '../../../helpers/end_board_pump.dart';
import '../../../helpers/end_board_rules.dart';
import '../../../helpers/end_names_cut.dart';
import '../../../helpers/end_seated.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/own_line_drawn.dart';
import '../../../helpers/test_fonts.dart';
import '../../../helpers/truncated_text.dart';

// What a phone shows of the end board as it opens, nobody touching it, drawn
// on the real fonts (docs/specs/frontend/end-board.md, section 3, rule 9), at
// tables written out seat by seat (`end_seated.dart`).

const _tall = Size(411, 915);
const _middle = Size(390, 844);
const _short = Size(360, 780);
const _low = Size(360, 640);

Map<String, Map<String, dynamic>> _tables(int n, {bool longNames = false}) => {
  for (final MapEntry(:key, :value) in seatedEnds(
    n,
    longNames: longNames,
  ).entries)
    '$n $key${longNames ? ', long names' : ''}': value,
  if (n == 6 && !longNames) '6 four and two': endSixFourAndTwo(),
  if (n == 7 && !longNames) ...{
    '7 four and three': endSevenFourAndThree(),
    '7 six votes': endSevenSixVotes(),
    '7 six for no one': endSevenNoOne(),
  },
};

/// Eight at the table, one of them with the longest name a player can have.
Map<String, dynamic> _longestNames() =>
    jsonDecode(
          jsonEncode(
            seatedEnds(8, longNames: true)['one-hanged'],
          ).replaceAll('Christopher', 'Rosalind Fairweather'),
        )
        as Map<String, dynamic>;

void main() {
  setUpAll(loadAppFonts);

  Future<void> eachOpened(
    WidgetTester tester,
    Iterable<int> sizes,
    Size screen,
    void Function(String why) check, {
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = screen;
    addTearDown(tester.view.reset);
    for (final n in sizes) {
      for (final longNames in [false, true]) {
        for (final MapEntry(:key, :value) in _tables(
          n,
          longNames: longNames,
        ).entries) {
          for (final host in [true, false]) {
            await tester.pumpWidget(const SizedBox());
            await pumpEndBoardOn(
              tester,
              value,
              viewer: host ? 0 : n - 1,
              host: host,
              scale: scale,
            );
            final why = '$key, ${host ? 'host' : 'guest'}, $screen x$scale';
            expect(tester.takeException(), isNull, reason: why);
            check(why);
          }
        }
      }
    }
  }

  for (final (screen, scale) in [
    (_tall, 1.0),
    (_tall, 1.3),
    (_tall, 1.6),
    (_middle, 1.0),
    (_short, 1.0),
    (_low, 1.0),
  ]) {
    testWidgets('no wish hides a name where all could be seen, and no edge '
        'cuts through one, on $screen at text $scale', (tester) async {
      final cut = <String>[];
      await eachOpened(tester, [for (var n = 3; n <= 10; n++) n], screen, (
        why,
      ) {
        final plan = drawnPlan(tester);
        expectOpensByTheRule(plan, name: why);
        expect(coverFaults(plan), isEmpty, reason: why);
        if (cleanCostsOne(plan)) return;
        cut.addAll(namesCut(plan).map((name) => '$why: $name'));
      }, scale: scale);
      expect(cut, isEmpty);
    });
  }

  testWidgets('the tables of six, seven and eight where names or votes were '
      'hidden open with every card whole at $_tall, for the host and a '
      'guest, and only the votes under the foot, or cut by it, that a name or '
      'that cut needs the room of', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = _tall;
    addTearDown(tester.view.reset);
    for (final (name, results, players, votes) in [
      ('6 four and two', endSixFourAndTwo(), 6, <String>[]),
      ('7 four and three', endSevenFourAndThree(), 7, <String>[]),
      ('7 six votes', endSevenSixVotes(), 7, <String>[]),
      ('7 six for no one', endSevenNoOne(), 7, <String>[]),
      ('8 one hanged', _tables(8)['8 one-hanged']!, 8, <String>[]),
      (
        '8 one hanged, a card moved',
        _tables(8)['8 one-hanged-moved']!,
        8,
        <String>[],
      ),
    ]) {
      for (final host in [true, false]) {
        final why = '$name, ${host ? 'host' : 'guest'}';
        await tester.pumpWidget(const SizedBox());
        await pumpEndBoardOn(
          tester,
          results,
          viewer: host ? 0 : players - 1,
          host: host,
        );
        final plan = drawnPlan(tester);
        expect(cardsOutOfView(plan), isEmpty, reason: why);
        expect(votesOutOfView(plan), votes, reason: why);
      }
    }
  });

  testWidgets('five who all vote for no one see every card, name and vote '
      'whole at $_short, and no air stands open between two rows', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = _short;
    addTearDown(tester.view.reset);
    for (final viewer in [0, 1, 2, 3, 4]) {
      final why = 'seat $viewer';
      await tester.pumpWidget(const SizedBox());
      await pumpEndBoardOn(
        tester,
        endFiveNoOne(),
        viewer: viewer,
        host: viewer == 0,
      );
      final plan = drawnPlan(tester);
      expect(cardsOutOfView(plan), isEmpty, reason: why);
      expect(votesOutOfView(plan), isEmpty, reason: why);
      expect(coverFaults(plan), isEmpty, reason: why);
      expectOpensByTheRule(plan, name: why);
    }
  });

  testWidgets('the rule finds the name, the vote or the hanged card that an '
      'opening hides for nothing', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (screen, n, table, longNames, says) in [
      (_short, 10, 'one-and-no-one', false, ' names, not '),
      (_tall, 10, 'one-and-no-one', true, ' names, not '),
      (_middle, 10, 'one-hanged', false, 'a hanged card cut'),
      (_low, 4, 'two-hanged', true, 'a hanged card cut'),
    ]) {
      tester.view.physicalSize = screen;
      final why = '$n $table on $screen';
      await tester.pumpWidget(const SizedBox());
      await pumpEndBoardOn(
        tester,
        seatedEnds(n, longNames: longNames)[table]!,
        viewer: 0,
        host: true,
      );
      final plan = drawnPlan(tester);
      expectOpensByTheRule(plan, name: why);
      final said = <String>[];
      for (var at = 0.0; at < plan.boardHeight - plan.viewHeight; at += 4) {
        try {
          expectOpensByTheRule(openedAt(plan, at), name: why);
        } on TestFailure catch (e) {
          said.add(e.message!);
        }
      }
      expect(said.where((m) => m.contains(says)), isNotEmpty, reason: why);
    }
  });

  testWidgets('where cards are out of view above the roof or under the foot, '
      'the edge of one shows there, and a strand of votes that runs on ends '
      'in a tag cut, but where that would cost a vote', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var hiding = 0;
    final bare = <String>[];
    for (final (n, screen, scale) in [
      (10, _tall, 1.0),
      (8, _tall, 1.3),
      (8, _tall, 1.0),
      (8, _low, 1.0),
      (10, _low, 1.0),
    ]) {
      tester.view.physicalSize = screen;
      for (final table in ['one-hanged', 'one-hanged-moved']) {
        for (final host in [true, false]) {
          final why = '$n $table, ${host ? 'host' : 'guest'}, $screen x$scale';
          await tester.pumpWidget(const SizedBox());
          await pumpEndBoardOn(
            tester,
            seatedEnds(n)[table]!,
            viewer: host ? 0 : n - 1,
            host: host,
            scale: scale,
          );
          final plan = drawnPlan(tester);
          if (cardsOutOfView(plan).isNotEmpty) hiding++;
          bare.addAll(bareEnds(plan).map((end) => '$why: $end'));
          expect(bareStrands(plan), isEmpty, reason: why);
          expect(namesCut(plan), isEmpty, reason: why);
        }
      }
    }
    expect(hiding, 13, reason: 'the others have every card in view');
    // An edge there would cost a vote.
    expect(bare, [
      for (final (n, table) in [
        (8, 'one-hanged'),
        (8, 'one-hanged-moved'),
        (10, 'one-hanged-moved'),
      ])
        for (final who in ['host', 'guest'])
          '$n $table, $who, $_low x1.0: roof',
    ]);
  });

  testWidgets('seven to ten: the rows close up, so with one hanged every vote '
      'is whole and on a large phone the row above, where one is hidden, shows '
      'under the roof; a hanged card alone on its row stays over its votes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var hiding = 0, alone = 0;
    final bare = <String>[], cut = <String>[];
    for (final screen in [_low, _short, _tall]) {
      tester.view.physicalSize = screen;
      for (var n = 7; n <= 10; n++) {
        for (final longNames in [false, true]) {
          final why = '$n${longNames ? ', long names' : ''} on $screen';
          await tester.pumpWidget(const SizedBox());
          await pumpEndBoardOn(
            tester,
            seatedEnds(n, longNames: longNames)['one-hanged']!,
          );
          final plan = drawnPlan(tester);
          if (votesOutOfView(plan).isNotEmpty) cut.add(why);
          if (cardsOutOfView(plan).isNotEmpty) hiding++;
          if (screen == _tall) bare.addAll(bareEnds(plan).map((e) => '$n: $e'));
          final hung = plan.cards.indexWhere((c) => c.hanged);
          if (plan.rows.any((r) => r.length == 1 && r.single == hung)) {
            alone++;
            expect(
              plan.cards[hung].rect.center.dx,
              closeTo(plan.boardWidth / 2, 1),
              reason: why,
            );
          }
        }
      }
    }
    expect(hiding, greaterThan(5));
    // Taller with its votes than that phone's window, or with every name in
    // view and a tag cut at the foot.
    expect(cut, ['9, long names on $_low', '7, long names on $_short']);
    // There an edge would cost a name or a vote, as on the smaller phones.
    expect(bare, ['9: roof'], reason: 'nine with the longest names');
    expect(alone, greaterThan(0));
  });

  testWidgets('who starts the next game costs the board no height at $_tall: '
      'the slip stands between the buttons, every word whole', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = _tall;
    addTearDown(tester.view.reset);
    Future<double> window({required bool host, String? name}) async {
      await tester.pumpWidget(const SizedBox());
      await pumpEndBoardOn(
        tester,
        endSevenFourAndThree(),
        viewer: 4,
        host: host,
        hostName: name,
      );
      expect(tester.takeException(), isNull, reason: name);
      expect(truncatedText(tester), isEmpty, reason: name);
      return tester.getSize(find.byType(EndBoardWindow)).height;
    }

    final hosts = await window(host: true);
    for (final name in ['Ada', 'Penelope', 'Christopher']) {
      expect(await window(host: false, name: name), hosts, reason: name);
      final slip = tester.getRect(find.byType(PaperSlip));
      final again = tester.getRect(find.byType(PrimaryButton));
      final leave = tester.getRect(find.widgetWithText(PaperScrap, 'Leave'));
      expect(slip.left, greaterThanOrEqualTo(leave.right), reason: name);
      expect(slip.right, lessThanOrEqualTo(again.left), reason: name);
      expect((slip.center.dy - again.center.dy).abs(), lessThan(1));
    }
  });

  testWidgets('the board opens where it stays: from the first frame of the '
      'reveal until long after, no foot grows and nothing scrolls', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = _tall;
    addTearDown(tester.view.reset);
    for (final MapEntry(key: name, value: results) in {
      ..._tables(7),
      ..._tables(8),
    }.entries) {
      for (final host in [true, false]) {
        final why = '$name, ${host ? 'host' : 'guest'}';
        final scroll = ScrollController();
        await tester.pumpWidget(const SizedBox());
        await pumpEndBoardOn(
          tester,
          results,
          viewer: host ? 0 : 4,
          host: host,
          controller: scroll,
          reveal: true,
        );
        (Rect, double, double) stands() => (
          tester.getRect(find.byType(EndBoardWindow)),
          drawnPlan(tester).boardHeight,
          scroll.hasClients ? scroll.offset : 0,
        );
        final first = stands();
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 250));
          expect(stands(), first, reason: '$why, after ${(i + 1) * 250} ms');
        }
        await tester.pumpWidget(const SizedBox());
        scroll.dispose();
      }
    }
  });

  for (final (screen, scale) in [
    (_tall, 1.0),
    (_tall, 1.3),
    (_low, 1.0),
    (_low, 1.3),
    (_low, 1.6),
  ]) {
    testWidgets('on $screen at text $scale nothing moves when another player '
        'comes to host, or nobody, or this phone; a guest\'s "Play again" '
        'stays a whole button, and every name is whole', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = screen;
      addTearDown(tester.view.reset);
      for (final results in [
        seatedEnds(8)['one-hanged']!,
        seatedEnds(8, longNames: true)['one-hanged']!,
        _longestNames(),
      ]) {
        final names = [for (final s in outcomeOf(results).seats) s.name];
        final leave = find.widgetWithText(PaperScrap, 'Leave');
        final again = find.byType(PrimaryButton);
        final scroll = ScrollController();
        Future<(Rect, double, double, Rect, double, double)> stands({
          String? name,
          bool host = false,
        }) async {
          await pumpEndBoardOn(
            tester,
            results,
            viewer: 4,
            scale: scale,
            host: host,
            hostName: name,
            hostLeft: name == null,
            controller: scroll,
          );
          final why = '$name, host $host';
          expect(tester.takeException(), isNull, reason: why);
          expect(truncatedText(tester), isEmpty, reason: why);
          final button = tester.getRect(again);
          expect(button.height, greaterThanOrEqualTo(48), reason: why);
          expect(
            button.width,
            greaterThanOrEqualTo(ButtonSize.compact.minWidth),
            reason: why,
          );
          return (
            tester.getRect(find.byType(EndBoardWindow)),
            drawnPlan(tester).boardHeight,
            scroll.offset,
            tester.getRect(leave),
            button.top,
            button.bottom,
          );
        }

        await tester.pumpWidget(const SizedBox());
        final first = await stands(name: names.first);
        final left = tester.getRect(again).left;
        for (final name in [names[1], names[5], names.last]) {
          expect(await stands(name: name), first, reason: name);
          expect(tester.getRect(again).left, left, reason: name);
        }
        expect(await stands(), first, reason: 'nobody hosts');
        expect(await stands(host: true), first, reason: 'this phone hosts');
        await tester.pumpWidget(const SizedBox());
        scroll.dispose();
      }
    });
  }
}
