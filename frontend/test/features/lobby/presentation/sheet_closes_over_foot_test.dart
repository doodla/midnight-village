import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/player_row.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sheet_scaffold.dart';
import 'package:midnight_village/features/lobby/presentation/notes_line.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/live_game_setup.dart' show recordedMe;
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/screen_sweep.dart';
import '../../../helpers/table_setup.dart';

// The second tap of a double tap on a sheet's button never presses "Start the
// game" under it: it would send the whole table into the night (`FootGuard`).

const _ms = Duration(milliseconds: 1);
const _lobby = 'detail_auto_deck_5';

final _sheet = find.byType(SheetScaffold);
final _start = find.text(TableCopy.start);
final _startButton = find.widgetWithText(PrimaryButton, TableCopy.start);

/// Ana's table of five, hers to start, on the phone at [size].
class _Table {
  _Table(this.tester, this.s);

  final WidgetTester tester;
  final TableSetup s;

  static Future<_Table> pump(WidgetTester tester, {Size? size}) async {
    tester.view.devicePixelRatio = 1;
    sweepPhone(tester, size ?? sweepSizes.first);
    addTearDown(tester.view.reset);
    final s = await TableSetup.pump(
      tester,
      lobby: v2Lobby(_lobby),
      viewer: 'Ana',
      realAuth: true,
    );
    s.http.answer(
      'POST',
      '/onuw/lobbies/${s.code}/start/',
      ContractSamples.map('http/game/started_with_look'),
      status: 201,
    );
    s.http.answer(
      'POST',
      '/lobbies/${s.code}/rename/',
      v2Lobby(_lobby, rename: {'Ana': 'Anna'}),
    );
    s.answerGame(recordedMe('me_look_stage'));
    return _Table(tester, s);
  }

  int get started =>
      s.http.requests.where((r) => r.path.endsWith('/start/')).length;

  Offset get startAt => tester.getCenter(_start);

  /// Their own name tapped, another typed; where "Done" is.
  Future<Offset> typesAnna() async {
    await pressLikeAFinger(
      tester,
      find.byWidgetPredicate((w) => w is PlayerRow && w.own),
    );
    await s.settle(tester);
    await tester.enterText(find.byType(EditableText), 'Anna');
    await tester.pump();
    final done = tester.getCenter(
      find.descendant(of: _sheet, matching: find.byType(PrimaryButton)),
    );
    expect(tester.getRect(_startButton).contains(done), isTrue);
    return done;
  }

  /// A tap [wait] after the last, drawn frame by frame meanwhile.
  Future<void> tapAfter(int wait, Offset at) async {
    for (var left = wait; left > 0; left -= 10) {
      tester.binding.scheduleFrame();
      await tester.pump(_ms * 10);
    }
    await pressAtLikeAFinger(tester, at);
  }
}

void main() {
  for (final wait in [40, 80, 120, 150, 250]) {
    testWidgets('Done, and again $wait ms later: the name is saved and no '
        'game starts', (tester) async {
      final t = await _Table.pump(tester);
      final done = await t.typesAnna();
      await pressAtLikeAFinger(tester, done);
      await t.tapAfter(wait, done);
      await t.s.settle(tester);
      expect(_sheet, findsNothing);
      expect(t.s.saved['display_name'], 'Anna');
      expect(t.started, 0);
      expect(_start, findsOneWidget);
    });

    testWidgets('the answer long after Done, and a tap $wait ms after the '
        'sheet closed: no game starts', (tester) async {
      final t = await _Table.pump(tester);
      final path = '/lobbies/${t.s.code}/rename/';
      final answer = t.s.http.hold(method: 'POST', path: path);
      final done = await t.typesAnna();
      await pressAtLikeAFinger(tester, done);
      await tester.pump(const Duration(milliseconds: 1500));
      expect(_sheet, findsOneWidget);
      t.s.http.stopHolding(method: 'POST', path: path);
      answer.releaseAll();
      await tester.pump(_ms);
      await t.tapAfter(wait, done);
      await t.s.settle(tester);
      expect(_sheet, findsNothing);
      expect(t.s.saved['display_name'], 'Anna');
      expect(t.started, 0);
    });

    testWidgets('the deck\'s Done, and again $wait ms later: no game starts', (
      tester,
    ) async {
      final t = await _Table.pump(tester);
      await tester.ensureVisible(find.text(TableCopy.editDeck));
      await t.s.settle(tester);
      await pressLikeAFinger(tester, find.text(TableCopy.editDeck));
      await t.s.settle(tester);
      final done = tester.getCenter(find.text(DeckCopy.done));
      await pressAtLikeAFinger(tester, done);
      await t.tapAfter(wait, done);
      await t.s.settle(tester);
      expect(find.text(DeckCopy.headline), findsNothing);
      expect(t.started, 0);
    });
  }

  testWidgets('a meant tap 400 ms after the sheet closed starts the game', (
    tester,
  ) async {
    final t = await _Table.pump(tester);
    await pressAtLikeAFinger(tester, await t.typesAnna());
    await t.tapAfter(400, t.startAt);
    expect(t.started, 1);
    await t.s.settle(tester);
  });

  testWidgets('everything but the foot answers as the sheet closes', (
    tester,
  ) async {
    final t = await _Table.pump(tester);
    await pressAtLikeAFinger(tester, await t.typesAnna());
    await tester.pump(_ms * 20);
    await pressLikeAFinger(
      tester,
      find.byWidgetPredicate((w) => w is PlayerRow && w.own),
    );
    await t.s.settle(tester);
    expect(_sheet, findsOneWidget);
  });

  testWidgets('a screen reader starts the game as soon as the sheet is gone', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final t = await _Table.pump(tester);
    await pressAtLikeAFinger(tester, await t.typesAnna());
    await tester.pump(_ms * 20);
    await tester.pump(_ms * 210);
    expect(_sheet, findsNothing);
    tester.semantics.tap(find.semantics.byLabel(TableCopy.start).first);
    await tester.pump();
    expect(t.started, 1);
    await t.s.settle(tester);
    semantics.dispose();
  });

  testWidgets('another sheet: the tap after its close is nobody\'s', (
    tester,
  ) async {
    final t = await _Table.pump(tester);
    unawaited(showNotesSlip(tester.element(_start)));
    await t.s.settle(tester);
    expect(_sheet, findsOneWidget);
    Navigator.of(tester.element(_sheet)).pop();
    await t.tapAfter(120, t.startAt);
    await t.s.settle(tester);
    expect(_sheet, findsNothing);
    expect(t.started, 0);
  });
}
