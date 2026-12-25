import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/shell_setup.dart';

// Play again and 02's Start have the same place under the thumb. With a quick
// server the second half of a double tap on Play again started the next game
// before anyone had looked; so did a guest's tap as the host played again
// (`FootGuard`).

const _ms = Duration(milliseconds: 1);

/// The settled end board of [viewer]'s phone, Ana the host, and the middle of
/// its Play again. A deal would be taken.
Future<(ShellSetup, Offset)> _atTheEnd(
  WidgetTester tester, {
  required String viewer,
  required bool still,
}) async {
  tester.view
    ..physicalSize = const Size(411, 823)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    resultsMeFor(recordedResults('results'), viewer: viewer, host: 'Ana'),
    learned: Cue.values.toSet(),
    disableAnimations: still,
    upright: true,
    before: (s) => s.answerResults(recordedResults('results')),
  );
  await s.settle(tester);
  final code = s.me['lobby_code'], table = s.playedAgain();
  s.http
    ..answer('POST', '/lobbies/$code/play-again/', table)
    ..answer('GET', '/lobbies/$code/', table)
    ..answer('POST', '/onuw/lobbies/$code/start/', null, status: 503);
  final button = find.descendant(
    of: find.byType(EndBoardView),
    matching: find.text(EndCopy.playAgain),
  );
  return (s, tester.getCenter(button.last));
}

int _starts(ShellSetup s) =>
    s.http.requests.where((r) => r.path.endsWith('/start/')).length;

/// The server has taken the table back to the lobby.
void _backAtTheTable(ShellSetup s, {required bool host}) => s.answerTable(
  serverMyTable(
    code: s.me['lobby_code'] as String,
    status: 'waiting',
    isHost: host,
  ),
);

/// The host's tap on Play again; the server has it as the finger lifts.
Future<void> _playsAgain(WidgetTester tester, ShellSetup s, Offset at) =>
    pressAtLikeAFinger(
      tester,
      at,
      beforeLift: () => _backAtTheTable(s, host: true),
    );

/// Pumps to 02's first frame.
Future<void> _toTheLobby(WidgetTester tester) async {
  for (var i = 0; i < 100 && find.byType(AtTableView).evaluate().isEmpty; i++) {
    await tester.pump(_ms * 5);
  }
  expect(find.byType(AtTableView), findsOneWidget);
}

int _playedAgain(ShellSetup s) =>
    s.http.requests.where((r) => r.path.endsWith('/play-again/')).length;

void main() {
  for (final still in [false, true]) {
    final how = still ? ', reduce motion' : '';

    for (final after in [0, 50, 120, 200]) {
      testWidgets('the host\'s double tap on Play again, the second $after ms '
          'after the lobby is there, starts no game$how', (tester) async {
        final (s, at) = await _atTheEnd(tester, viewer: 'Ana', still: still);
        await _playsAgain(tester, s, at);
        await _toTheLobby(tester);
        await tester.pump(_ms * after);
        await pressAtLikeAFinger(tester, at);
        await s.settle(tester);
        expect(_playedAgain(s), 1);
        expect(_starts(s), 0);
        expect(s.screenOn(tester), AppScreen.table);
        await s.close(tester);
      });
    }

    for (final (answered, after) in [
      for (final answered in [300, 400, 700]) ...[
        (answered, 0),
        (answered, 150),
      ],
    ]) {
      testWidgets('Play again answered after $answered ms, a second press '
          '$after ms after the lobby is there starts no game$how', (
        tester,
      ) async {
        final (s, at) = await _atTheEnd(tester, viewer: 'Ana', still: still);
        final answer = s.http.hold(
          method: 'POST',
          path: '/lobbies/${s.me['lobby_code']}/play-again/',
        );
        await pressAtLikeAFinger(tester, at);
        await tester.pump(_ms * answered);
        _backAtTheTable(s, host: true);
        answer.releaseAll();
        await _toTheLobby(tester);
        await tester.pump(fingerFrame);
        await tester.pump(_ms * after);
        await pressAtLikeAFinger(tester, at);
        await s.settle(tester);
        expect(_playedAgain(s), 1);
        expect(_starts(s), 0);
        await s.close(tester);
      });
    }

    testWidgets('a moment on, the host\'s tap there is Start$how', (
      tester,
    ) async {
      final (s, at) = await _atTheEnd(tester, viewer: 'Ana', still: still);
      await _playsAgain(tester, s, at);
      await _toTheLobby(tester);
      await tester.pump(_ms * 320);
      expect(find.text(TableCopy.start), findsOneWidget);
      await pressAtLikeAFinger(tester, at);
      await tester.pump(_ms * 100);
      expect(_starts(s), greaterThan(0));
      await s.close(tester);
    });

    // Their lobby has no button there today: this keeps it so.
    for (final after in [0, 200, 450]) {
      testWidgets('a guest\'s tap $after ms after the host played again does '
          'nothing in the lobby$how', (tester) async {
        final (s, at) = await _atTheEnd(tester, viewer: 'Ben', still: still);
        _backAtTheTable(s, host: false);
        s.ws.addServerEvent(ContractSamples.map('ws/game/play_again'));
        await _toTheLobby(tester);
        await tester.pump(_ms * after);
        final sent = s.http.requests.where((r) => r.method == 'POST').length;
        await pressAtLikeAFinger(tester, at);
        await tester.pump(_ms * 100);
        expect(s.http.requests.where((r) => r.method == 'POST').length, sent);
        await s.close(tester);
      });
    }

    testWidgets('a guest\'s finger down on Leave as the host plays again '
        'does not leave on its lift$how', (tester) async {
      final (s, _) = await _atTheEnd(tester, viewer: 'Ben', still: still);
      final leave = find.descendant(
        of: find.byType(EndBoardView),
        matching: find.text(EndCopy.leave),
      );
      final finger = await tester.startGesture(tester.getCenter(leave.last));
      await tester.pump(_ms * 100);
      _backAtTheTable(s, host: false);
      s.ws.addServerEvent(ContractSamples.map('ws/game/play_again'));
      await _toTheLobby(tester);
      await finger.up();
      await s.settle(tester);
      expect(s.http.requests.where((r) => r.path.endsWith('/leave/')), isEmpty);
      expect(s.screenOn(tester), AppScreen.table);
      await s.close(tester);
    });
  }
}
