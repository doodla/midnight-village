import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';
import 'package:midnight_village/features/lobby/presentation/deck_screen.dart';
import 'package:midnight_village/features/lobby/presentation/where_am_i_provider.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/live_controls.dart';
import '../../../helpers/live_game_setup.dart' show recordedMe;
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/said.dart';
import '../../../helpers/table_setup.dart';

// A Leave the player was told is "Not sent.", then a tap of theirs that is
// not Leave: they stay, and no Leave goes out after it, whether the line still
// says so or is busy again. 03 does not show a lost Leave. The end board's:
// `end_board_stay_test.dart`.

/// Backoff out of the way: only a sign that the line is back sends again.
const _signsOnly = HealTiming(
  firstRetry: Duration(hours: 1),
  maxRetry: Duration(hours: 1),
);
const _second = Duration(seconds: 1);
const _moment = Duration(milliseconds: 50);

String _leave(TableSetup s) => '/lobbies/${s.code}/leave/';

/// The Leaves on their way in the table of [_table].
late HeldReplies _line;

String _start(TableSetup s) => '/onuw/lobbies/${s.code}/start/';

Future<void> _wait(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds; i++) {
    await tester.pump(_second);
  }
}

Future<void> _press(WidgetTester tester, String words) async {
  await tester.ensureVisible(find.text(words).last);
  await tester.pump();
  await pressLikeAFinger(tester, find.text(words).last);
  await tester.pump();
}

Future<void> _share(WidgetTester tester) async {
  await pressControl(tester, (words: TableCopy.share, nth: 0));
  await tester.pump();
}

/// Ana (the host) or Ben (a guest) at the table of five, everything they tap
/// answered but Leave, which hangs.
Future<TableSetup> _table(WidgetTester tester, String viewer) async {
  final body = v2Lobby('detail_auto_deck_5');
  final s = await TableSetup.pump(
    tester,
    lobby: body,
    viewer: viewer,
    healTiming: _signsOnly,
  );
  s
    ..answerPatch(body)
    ..answerGame(recordedMe('me_look_stage'));
  s.http
    ..answer('POST', '/lobbies/${s.code}/practice/', body)
    ..answer(
      'POST',
      _start(s),
      ContractSamples.map('http/game/started_with_look'),
      status: 201,
    )
    ..answer('POST', _leave(s), ContractSamples.map('http/lobby/left'));
  _line = s.http.hold(method: 'POST', path: _leave(s));
  return s;
}

Future<void> _tapLeave(WidgetTester tester, TableSetup s, String viewer) async {
  await _press(tester, CommonCopy.leave);
  if (viewer != 'Ana') return;
  await s.settle(tester);
  await _press(tester, CommonCopy.leave);
}

/// The Leave is told lost on 02; with [again] a sign of the line has made it
/// busy since.
Future<TableSetup> _toldLost(
  WidgetTester tester,
  String viewer, {
  required bool again,
}) async {
  final s = await _table(tester, viewer);
  await _tapLeave(tester, s, viewer);
  await s.settle(tester);
  await _wait(tester, 11);
  expect(said(BannerCopy.notSent), findsOneWidget);
  if (again) {
    s.networkBack();
    await tester.pump(_moment);
    await tester.pump(_moment);
    expect(said(BannerCopy.notSent), findsNothing);
  }
  return s;
}

/// Ana's Leave, lost while she has 03 open.
Future<TableSetup> _lostOn03(WidgetTester tester) async {
  final s = await _table(tester, 'Ana');
  await _tapLeave(tester, s, 'Ana');
  await s.settle(tester);
  await _press(tester, TableCopy.editDeck);
  await s.settle(tester);
  await _wait(tester, 11);
  expect(find.byType(DeckScreen), findsOneWidget);
  expect(said(BannerCopy.notSent), findsNothing);
  return s;
}

/// The server made Ben the host: Ana's phone was away a while and is back, or
/// where it sits was [read].
Future<void> _benHosts(
  WidgetTester tester,
  TableSetup s, {
  bool read = false,
}) async {
  final body = v2Lobby('detail_auto_deck_5');
  final ben = {'id': memberId(body, 'Ben'), 'display_name': 'Ben'};
  s.http
    ..answer('GET', '/lobbies/${s.code}/', withValues(body, {'host': ben}))
    ..answer('GET', '/me/table/', serverMyTable(code: s.code, isHost: false));
  if (read) {
    s.container(tester).invalidate(myTableProvider);
    await s.settle(tester);
    expect(find.byType(AtTableScreen), findsOneWidget);
    return;
  }
  const away = [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ];
  for (final state in [...away, ...away.reversed.skip(1)]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await s.settle(tester);
  expect(find.byType(AtTableScreen), findsOneWidget);
}

/// The line is back and says so, twice: how many Leaves go out.
Future<int> _leavesFrom(WidgetTester tester, TableSetup s, int sent) async {
  s.networkBack();
  await _wait(tester, 5);
  s.networkBack();
  await _wait(tester, 25);
  return s.count('POST', _leave(s)) - sent;
}

void main() {
  for (final again in [false, true]) {
    final state = again ? 'busy again' : 'shown lost';
    for (final (place, viewer) in [
      ('02, the host', 'Ana'),
      ('02, a guest', 'Ben'),
    ]) {
      testWidgets('$place, a Leave told lost and $state: every live control '
          'but Leave ends it', (tester) async {
        final first = await _toldLost(tester, viewer, again: again);
        final controls = [
          for (final control in liveControls(tester))
            if (control.words != CommonCopy.leave &&
                control.words != BannerCopy.tryAgain)
              control,
        ];
        await first.close(tester);
        expect(controls, isNotEmpty);
        final went = <String>[];
        for (final control in controls) {
          final s = await _toldLost(tester, viewer, again: again);
          final sent = s.count('POST', _leave(s));
          await pressControl(tester, control);
          await tester.pump(_moment);
          final after = await _leavesFrom(tester, s, sent);
          if (after > 0) went.add('${control.words} ($after)');
          await s.close(tester);
        }
        expect(went, isEmpty, reason: 'Leaves sent after a tap to stay');
      });
    }

    testWidgets('a Leave told lost and $state: "Stay" in the leave sheet ends '
        'it, and so does closing the sheet', (tester) async {
      for (final close in ['stay', 'beside', 'back']) {
        final s = await _toldLost(tester, 'Ben', again: false);
        await tester.binding.handlePopRoute();
        await s.settle(tester);
        if (again) s.networkBack();
        await tester.pump(_moment);
        expect(find.text(TableCopy.stay), findsOneWidget);
        final sent = s.count('POST', _leave(s));
        switch (close) {
          case 'stay':
            await _press(tester, TableCopy.stay);
          case 'beside':
            await pressAtLikeAFinger(tester, const Offset(20, 20));
          case 'back':
            await tester.binding.handlePopRoute();
        }
        await s.settle(tester);
        expect(find.text(TableCopy.stay), findsNothing);
        expect(await _leavesFrom(tester, s, sent), 0, reason: close);
        await s.close(tester);
      }
    });

    testWidgets('a Leave told lost and $state: the tap to stay frees 02 at '
        'once, and a new Leave is a new one', (tester) async {
      final s = await _toldLost(tester, 'Ben', again: again);
      await _share(tester);
      expect(said(BannerCopy.notSent), findsNothing);
      final sent = s.count('POST', _leave(s));
      s.http.stopHolding(method: 'POST', path: _leave(s));
      s.offTheTableOnceLeft(s.code);
      await _press(tester, CommonCopy.leave);
      await s.settle(tester);
      expect(s.count('POST', _leave(s)), sent + 1);
      expect(find.byType(AtTableScreen), findsNothing);
      await s.close(tester);
    });
  }

  for (final how in ['Done', 'the phone\'s Back']) {
    for (final again in [false, true]) {
      testWidgets('a Leave lost while 03 shows is not told there, so $how is '
          'not staying: 02 says "Not sent."${again ? ', busy again' : ''}, '
          'and only a tap there ends it', (tester) async {
        final s = await _lostOn03(tester);
        how == 'Done'
            ? await _press(tester, DeckCopy.done)
            : await tester.binding.handlePopRoute();
        await s.settle(tester);
        expect(find.byType(AtTableScreen), findsOneWidget);
        expect(said(BannerCopy.notSent), findsOneWidget);
        if (again) {
          s.networkBack();
          await tester.pump(_moment);
          await tester.pump(_moment);
          expect(said(BannerCopy.notSent), findsNothing);
        }
        final sent = s.count('POST', _leave(s));
        await _share(tester);
        expect(said(BannerCopy.notSent), findsNothing);
        expect(await _leavesFrom(tester, s, sent), 0);
        await s.close(tester);
      });
    }
  }

  testWidgets('a Leave lost while 03 shows goes on whatever is tapped there', (
    tester,
  ) async {
    final s = await _lostOn03(tester);
    final sent = s.count('POST', _leave(s));
    await _press(tester, DeckCopy.chips.last);
    expect(await _leavesFrom(tester, s, sent), greaterThan(0));
    await s.close(tester);
  });

  testWidgets('a screen reader\'s tap means staying as a finger\'s does, and '
      'its Leave does not', (tester) async {
    final hears = tester.ensureSemantics();
    void tap(String words) {
      final node = tester.getSemantics(find.bySemanticsLabel(words).last);
      tester.platformDispatcher.onSemanticsActionEvent!(
        SemanticsActionEvent(
          type: SemanticsAction.tap,
          nodeId: node.id,
          viewId: tester.view.viewId,
        ),
      );
    }

    for (final (words, stays) in [
      (TableCopy.share, true),
      (CommonCopy.leave, false),
    ]) {
      final s = await _toldLost(tester, 'Ben', again: false);
      final sent = s.count('POST', _leave(s));
      tap(words);
      await tester.pump(_moment);
      final after = await _leavesFrom(tester, s, sent);
      expect(after, stays ? 0 : greaterThan(0), reason: words);
      await s.close(tester);
    }
    hears.dispose();
  });

  testWidgets('a first Leave still on its way is not ended by another tap', (
    tester,
  ) async {
    final s = await _table(tester, 'Ben');
    await _tapLeave(tester, s, 'Ben');
    await _share(tester);
    expect(await _leavesFrom(tester, s, 1), greaterThan(0));
    await s.close(tester);
  });

  testWidgets('Try again on a lost Leave sends it, and one told lost before '
      'it still ends at a tap to stay', (tester) async {
    final s = await _toldLost(tester, 'Ben', again: false);
    final sent = s.count('POST', _leave(s));
    await _press(tester, BannerCopy.tryAgain);
    await tester.pump(_moment);
    expect(s.count('POST', _leave(s)), sent + 1);
    await _share(tester);
    expect(await _leavesFrom(tester, s, sent + 1), 0);
    await s.close(tester);
  });

  testWidgets('a Start waiting behind a lost settings change stops a lost '
      'Leave at the tap, before the Start itself goes', (tester) async {
    final s = await _table(tester, 'Ana');
    final path = '/lobbies/${s.code}/';
    s.http.hold(method: 'PATCH', path: path);
    await _press(tester, TableCopy.editDeck);
    await s.settle(tester);
    await _press(tester, DeckCopy.chips.last);
    await _press(tester, DeckCopy.done);
    await s.settle(tester);
    await _wait(tester, 11);
    await _tapLeave(tester, s, 'Ana');
    await _wait(tester, 11);
    expect(said(BannerCopy.notSent), findsOneWidget);
    final sent = s.count('POST', _leave(s));
    await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
    s.networkBack();
    await _wait(tester, 5);
    expect(s.count('POST', _start(s)), 0, reason: 'it waits for the change');
    expect(s.count('POST', _leave(s)), sent);
    await s.close(tester);
  });

  testWidgets('a copy already out when the player stays and that lands: the '
      'phone goes where the server says', (tester) async {
    final s = await _toldLost(tester, 'Ben', again: true);
    await _share(tester);
    expect(find.byType(AtTableScreen), findsOneWidget);
    s.http.answer(
      'GET',
      '/me/table/',
      ContractSamples.map('http/lobby/my_table_none'),
    );
    _line.releaseAll();
    await s.settle(tester);
    expect(find.text(JoinCopy.startTable), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('the host role moved off a phone with 03 open: its Leave, told '
      'lost on 02, ends at a tap to stay', (tester) async {
    final s = await _table(tester, 'Ana');
    await _press(tester, TableCopy.editDeck);
    await s.settle(tester);
    expect(find.byType(DeckScreen), findsOneWidget);
    await _benHosts(tester, s);
    await _press(tester, CommonCopy.leave);
    await _wait(tester, 11);
    expect(said(BannerCopy.notSent), findsOneWidget);
    final sent = s.count('POST', _leave(s));
    await _share(tester);
    expect(said(BannerCopy.notSent), findsNothing);
    expect(await _leavesFrom(tester, s, sent), 0);
    await s.close(tester);
  });

  testWidgets('a Leave lost on 03, then the host role moves: 02 tells it, and '
      'a tap to stay ends it', (tester) async {
    final s = await _lostOn03(tester);
    await _benHosts(tester, s, read: true);
    expect(said(BannerCopy.notSent), findsOneWidget);
    final sent = s.count('POST', _leave(s));
    await _share(tester);
    expect(said(BannerCopy.notSent), findsNothing);
    expect(await _leavesFrom(tester, s, sent), 0);
    await s.close(tester);
  });
}
