import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/board_layout.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';

import '../../helpers/component_sheet.dart' show holdDown;
import '../../helpers/finger.dart';
import '../../helpers/fit_checks.dart';
import '../../helpers/night_board_rules.dart';
import '../../helpers/same_for_every_role.dart' show ownCardProblems;
import '../../helpers/sheet/sheet_data.dart';
import '../../helpers/truncated_text.dart';
import 'board_harness.dart';

// A short desktop Chrome window, including page zoom after a game has
// started. The upright-phone cover does not apply to a desktop browser.
Future<BoardHarness> _open(
  WidgetTester tester,
  Viewer viewer,
  int seats,
  Size viewport,
  double scale,
) async {
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final board = BoardHarness(
    tableOf(viewer.nightMe, add: seats - viewer.seats.length),
    dress: NightBoard.defaultDress,
  );
  await board.pump(tester);
  tester.view.physicalSize = viewport;
  await tester.pump();
  await tester.pump();
  expect(tester.takeException(), isNull);
  expect(find.byType(FaceDownCard), findsNWidgets(seats + 3));
  for (final face in tester.widgetList<FaceDownCard>(
    find.byType(FaceDownCard),
  )) {
    final hit = tester.getSize(find.byWidget(face));
    expect(face.cardWidth, greaterThan(0), reason: face.semanticLabel);
    expect(
      hit.shortestSide,
      greaterThanOrEqualTo(BoardLayout.minTap),
      reason: face.semanticLabel,
    );
  }
  expect(truncatedText(tester), isEmpty);
  expect(brokenWords(tester), isEmpty);
  expect(nightBoardProblems(tester, viewport), isEmpty);
  return board;
}

final _action = find.byType(PrimaryButton);
final _clock = find.byType(ClockBanner);

Finder get _scroll => find.ancestor(of: you, matching: find.byType(Scrollable));

void _clockInReach(WidgetTester tester, Size size) {
  final clock = tester.getRect(_clock);
  expect((Offset.zero & size).intersect(clock), clock);
  expect(clock.bottom, lessThanOrEqualTo(tester.getRect(_action).top));
  expect(tester.widget<ClockBanner>(_clock).countdown?.secondsNow, 14);
}

void _reachable(WidgetTester tester, Finder target, Rect action) {
  final rect = tester.getRect(target);
  expect(rect.top, greaterThanOrEqualTo(0));
  expect(rect.bottom, lessThanOrEqualTo(action.top));
  expect(target.hitTestable(), findsOneWidget);
}

Future<void> _choose(
  WidgetTester tester,
  BoardHarness board,
  List<NightPick> picks,
) async {
  expect(board.sent, isEmpty);
  expect(button(tester).$2, ButtonPhase.ready);
  await pressLikeAFinger(tester, _action);
  await tester.pump();
  expect(board.stages, [board.prompt.stage]);
  expect(board.sent, [picks]);
  expect(button(tester), (NightCopy.chosen, ButtonPhase.done));
  expect(tester.takeException(), isNull);
}

void main() {
  for (final (size, scale, seats) in const [
    (Size(640, 320), 1.0, 7),
    (Size(640, 360), 1.3, 8),
    (Size(640, 320), 2.0, 10),
    (Size(568, 320), 1.6, 10),
  ]) {
    testWidgets('$size x$scale, $seats seats: reach You and both center picks '
        'with Choose pinned', (tester) async {
      final board = await _open(tester, Viewer.seer, seats, size, scale);
      final action = tester.getRect(_action);
      expect(action.bottom, lessThanOrEqualTo(size.height));
      expect(_action.hitTestable(), findsOneWidget);
      final first = board.seats.firstWhere((s) => s.id != board.selfId);
      _reachable(tester, card(first.name), action);
      await tester.dragFrom(
        Offset(action.center.dx, action.top - BoardLayout.minTap),
        Offset(0, -size.height),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.getRect(_action), action);
      _reachable(tester, you, action);
      expect(await ownCardProblems(tester), isEmpty);
      expect(lifted(tester), isEmpty);
      for (final label in NightCopy.center) {
        _reachable(tester, card(label), action);
      }
      await tapCard(tester, NightCopy.right);
      expect(button(tester).$2, ButtonPhase.locked);
      await tapCard(tester, NightCopy.left);
      expect(lifted(tester), [NightCopy.left, NightCopy.right]);
      await _choose(tester, board, [const CenterPick(2), const CenterPick(0)]);
    });
  }

  testWidgets('same eight-seat board for a sleeper and a Seer at half '
      'height, last player reachable and sent by id', (tester) async {
    const size = Size(640, 360);
    List<Rect> places() => [
      tester.getRect(find.byType(ClockBanner)),
      for (final e in find.byType(FaceDownCard).evaluate())
        tester.getRect(find.byWidget(e.widget)),
      tester.getRect(_action),
    ];
    await _open(tester, Viewer.villager, 8, size, 1);
    final same = places();
    final board = await _open(tester, Viewer.seer, 8, size, 1);
    expect(places(), same);
    final last = board.seats.lastWhere((s) => s.id != board.selfId);
    final target = card(last.name);
    await tester.ensureVisible(target);
    await tester.pump();
    _reachable(tester, target, tester.getRect(_action));
    await tapCard(tester, last.name);
    expect(lifted(tester), [last.name]);
    await _choose(tester, board, [PlayerPick(last.id)]);
  });

  for (final (size, scale) in const [
    (Size(320, 568), 2.0),
    (Size(320, 568), 1.6),
    (Size(360, 640), 1.3),
    (Size(390, 844), 1.0),
  ]) {
    testWidgets('$size x$scale still has the entire board at once', (
      tester,
    ) async {
      await _open(tester, Viewer.seer, 8, size, scale);
      expect(offBoard(tester), isEmpty);
      _clockInReach(tester, size);
      expect(_scroll, findsNothing);
    });
  }

  testWidgets('safe width and height decide whether the board needs the '
      'scroll frame at large text', (tester) async {
    const size = Size(352, 610);
    await _open(tester, Viewer.seer, 8, size, 2);
    Future<void> inset({double right = 16, double top = 30}) async {
      final padding = FakeViewPadding(
        left: 16,
        right: right,
        top: top,
        bottom: 12,
      );
      tester.view.padding = padding;
      tester.view.viewPadding = padding;
      await tester.pump();
      await tester.pump();
      _clockInReach(tester, size);
      expect(truncatedText(tester), isEmpty);
      expect(tester.takeException(), isNull);
    }

    await inset();
    expect(_scroll, findsNothing);
    await inset(right: 17);
    expect(_scroll, findsOneWidget);
    await inset(top: 31);
    expect(_scroll, findsOneWidget);
    await inset();
    expect(_scroll, findsNothing);
  });

  for (final startShort in [false, true]) {
    testWidgets('resize while holding You from '
        '${startShort ? "short to tall" : "tall to short"} at 2x text '
        'keeps the pick, face and clock, then covers on release', (
      tester,
    ) async {
      const tall = Size(390, 844);
      const short = Size(640, 360);
      final from = startShort ? short : tall;
      final to = startShort ? tall : short;
      final board = await _open(tester, Viewer.seer, 8, from, 2);
      final player = board.seats.firstWhere((s) => s.id != board.selfId);
      final face = find.byType(HeldFace);
      final role = board.face.pages.first.name!;

      void hidden() {
        expect(face, findsNothing);
        expect(find.text(role), findsNothing);
        expect(
          find.bySemanticsLabel(RegExp(RegExp.escape(role))),
          findsNothing,
        );
      }

      void shown(Size size) {
        expect(tester.widget<HeldFace>(face).content, same(board.face));
        expect(
          find.descendant(of: face, matching: find.text(role)),
          findsWidgets,
        );
        final bounds = tester.getRect(face);
        expect(bounds.height, greaterThan(0));
        expect((Offset.zero & size).intersect(bounds), bounds);
        expect(bounds.top, greaterThanOrEqualTo(tester.getRect(_clock).bottom));
        expect(lifted(tester), [player.name]);
        expect(board.sent, isEmpty);
      }

      _clockInReach(tester, from);
      hidden();
      await tapCard(tester, player.name);
      await tester.pump();
      expect(lifted(tester), [player.name]);
      await tester.ensureVisible(you);
      await tester.pump();
      _reachable(tester, you, tester.getRect(_action));
      final press = await holdDown(tester, you);
      shown(from);
      tester.view.physicalSize = to;
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      _clockInReach(tester, to);
      shown(to);
      // The same finger must be able to read the end, without moving
      // the underlying board or lifting to start a second gesture.
      final end = board.face.pages.first.steps!.text.morning.lines.last;
      final line = find.descendant(of: face, matching: find.text(end));
      final clock = tester.getRect(_clock);
      final place = tester.getRect(you);
      await press.moveTo(Offset(to.width / 2, to.height - 1));
      await tester.pump();
      await press.moveTo(Offset(to.width / 2, 1));
      await tester.pump();
      await tester.pump();
      final last = tester.getRect(line);
      expect(tester.getRect(face).intersect(last), last);
      expect(tester.getRect(_clock), clock);
      expect(tester.getRect(you), place);
      await press.up();
      await tester.pump();
      hidden();
      expect(lifted(tester), [player.name]);
      expect(_scroll, startShort ? findsNothing : findsOneWidget);
      await tester.ensureVisible(you);
      await tester.pump();
      expect(await ownCardProblems(tester), isEmpty);
      await tester.ensureVisible(_clock);
      await tester.pump();
      _clockInReach(tester, to);
      await _choose(tester, board, [PlayerPick(player.id)]);
    });
  }
}
