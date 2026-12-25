import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/features/lobby/presentation/door_screen.dart';
import 'package:midnight_village/features/lobby/presentation/join_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart' show serverJoined;
import '../../../helpers/fake_wakelock_service.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/said.dart';
import '../../../helpers/table_setup.dart';

// A friend who joins while the table plays waits at its door (01's picture,
// their name, one line, Leave) and is seated by itself at the next game.

const _code = 'V9YC2J';
const _join = '/lobbies/$_code/join/';
const _table = '/lobbies/$_code/';
const _leave = '/lobbies/$_code/leave/';

void _leaves(TableSetup s) =>
    s.http.answer('POST', _leave, ContractSamples.map('http/lobby/left'));

void _playing(TableSetup s, {String status = 'in_game'}) => s.http
  ..answer(
    'POST',
    _join,
    ContractSamples.map('http/lobby/join_closed'),
    status: 400,
  )
  ..answer(
    'GET',
    _table,
    v2Lobby('detail_in_game')
      ..['code'] = _code
      ..['status'] = status,
  );

/// Its result up (or its game on), and no phone there any more.
Map<String, dynamic> _gone({String status = 'finished'}) {
  final table = v2Lobby('detail_in_game')
    ..['code'] = _code
    ..['status'] = status;
  for (final player in (table['players'] as List).cast<Map>()) {
    player['connected'] = false;
  }
  return table;
}

/// The host played again: the table seats Ben.
void _open(TableSetup s) {
  s.http.answer('POST', _join, ContractSamples.map('http/lobby/joined'));
  s.sitAt(v2Lobby('detail_auto_deck_5'), 'Ben');
}

Future<TableSetup> _ben(
  WidgetTester tester, {
  String route = '/',
  FakeWakelockService? wakelock,
}) async {
  final s = await TableSetup.pump(
    tester,
    signedInAs: 'Ben',
    userId: 42,
    route: route,
    wakelock: wakelock,
    healTiming: const HealTiming(),
    before: _playing,
  );
  if (route == '/') {
    await pressLikeAFinger(tester, find.text(JoinCopy.joinTable));
    await s.settle(tester);
    await tester.enterText(find.byType(TextField).last, _code);
    await tester.pump();
  }
  await pressLikeAFinger(tester, find.text(JoinCopy.join));
  await s.settle(tester);
  expect(find.byType(DoorScreen), findsOneWidget);
  return s;
}

/// What each Leave said it was for.
List<Object?> _left(TableSetup s) => [
  for (final r in s.http.requests)
    if (r.method == 'POST' && r.path == _leave) r.data,
];

int _joins(TableSetup s) => s.count('POST', _join);
int _reads(TableSetup s) => s.count('GET', _table);

/// [time] goes by, a frame each half second.
Future<void> _wait(WidgetTester tester, Duration time) async {
  for (var t = Duration.zero; t < time;) {
    await tester.pump(const Duration(milliseconds: 500));
    t += const Duration(milliseconds: 500);
  }
}

void _go(WidgetTester tester, List<AppLifecycleState> states) =>
    states.forEach(tester.binding.handleAppLifecycleStateChanged);

final _seated = find.text(TableCopy.hostDeals.fill({'host': 'Ana'}));

void main() {
  for (final route in ['/', '/join/$_code']) {
    testWidgets('waits while the table plays, and sits down by itself when '
        'the host plays again (from $route)', (tester) async {
      final s = await _ben(tester, route: route);
      expect(find.text(JoinCopy.nextGame), findsOneWidget);
      expect(find.text('Ben'), findsOneWidget);
      expect(find.byType(JoinView), findsNothing);
      expect(said(BannerCopy.lobbyClosed), findsNothing);

      await _wait(tester, const Duration(seconds: 21));
      expect(_reads(s), inInclusiveRange(4, 6), reason: 'every 5 seconds');
      expect(_joins(s), 1, reason: 'no seat is asked for while they play');

      _playing(s, status: 'finished');
      await _wait(tester, const Duration(seconds: 5));
      final before = _joins(s);
      await _wait(tester, const Duration(seconds: 15));
      expect(_joins(s) - before, inInclusiveRange(7, 10));
      expect(find.byType(DoorScreen), findsOneWidget, reason: 'it stays put');

      _open(s);
      await _wait(tester, const Duration(seconds: 2));
      await s.settle(tester);
      expect(_seated, findsOneWidget);
      final after = _joins(s) + _reads(s);
      await _wait(tester, const Duration(seconds: 12));
      expect(_joins(s), lessThanOrEqualTo(after));
      expect(find.byType(DoorScreen), findsNothing);
      await s.close(tester);
    });
  }

  testWidgets('a result talked over for minutes: the seat is still asked for '
      'quickly', (tester) async {
    final s = await _ben(tester);
    _playing(s, status: 'finished');
    await _wait(tester, const Duration(minutes: 6));
    final before = _joins(s);
    await _wait(tester, const Duration(seconds: 15));
    expect(_joins(s) - before, inInclusiveRange(7, 10));
    _open(s);
    await _wait(tester, const Duration(seconds: 2));
    await s.settle(tester);
    expect(_seated, findsOneWidget);
    await s.close(tester);
  });

  testWidgets('every phone at the table locked over the result, and the host '
      'back for a quick restart: the friend is seated', (tester) async {
    final s = await _ben(tester);
    s.http.answer('GET', _table, _gone());
    await _wait(tester, const Duration(minutes: 6));
    expect(find.text(BannerCopy.tryAgain), findsNothing);
    _open(s);
    await _wait(tester, const Duration(seconds: 2));
    await s.settle(tester);
    expect(_seated, findsOneWidget);
    await s.close(tester);
  });

  testWidgets('a long talk with every phone locked: the wait goes on, and '
      'the next game has the friend', (tester) async {
    final s = await _ben(tester);
    s.http.answer('GET', _table, _gone(status: 'in_game'));
    await _wait(tester, const Duration(minutes: 20));
    expect(find.text(BannerCopy.tryAgain), findsNothing);
    _playing(s, status: 'finished');
    await _wait(tester, const Duration(seconds: 11));
    _open(s);
    await _wait(tester, const Duration(seconds: 2));
    await s.settle(tester);
    expect(_seated, findsOneWidget);
    await s.close(tester);
  });

  testWidgets('back while an answer is still out: asked again as it comes', (
    tester,
  ) async {
    final s = await _ben(tester);
    _playing(s, status: 'finished');
    await _wait(tester, const Duration(seconds: 12));
    final held = s.http.hold(method: 'POST', path: _join);
    await _wait(tester, const Duration(seconds: 2));
    _go(tester, [AppLifecycleState.inactive, AppLifecycleState.hidden]);
    _go(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
    await tester.pump();
    final reads = _reads(s);
    held.release();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_reads(s), reads + 1);
    await s.close(tester);
  });

  testWidgets('every phone at the table gone for good: the asking stops, and '
      'a tap asks again', (tester) async {
    final s = await _ben(tester);
    s.http.answer('GET', _table, _gone());
    await _wait(tester, const Duration(minutes: 11));
    final asked = _joins(s) + _reads(s);
    await _wait(tester, const Duration(minutes: 5));
    expect(_joins(s) + _reads(s), asked);
    await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
    await _wait(tester, const Duration(seconds: 5));
    expect(_joins(s) + _reads(s), greaterThan(asked + 2));
    await s.close(tester);
  });

  testWidgets('ten minutes after a result nobody plays on from, it asks '
      'slowly', (tester) async {
    final s = await _ben(tester);
    _playing(s, status: 'finished');
    await _wait(tester, const Duration(minutes: 11));
    final before = _joins(s);
    await _wait(tester, const Duration(seconds: 30));
    expect(_joins(s) - before, inInclusiveRange(2, 4));
    await s.close(tester);
  });

  testWidgets('missed one: the next game is waited for, asked gently again', (
    tester,
  ) async {
    final s = await _ben(tester);
    _playing(s, status: 'finished');
    await _wait(tester, const Duration(seconds: 6));
    _playing(s);
    await _wait(tester, const Duration(seconds: 65));
    final joins = _joins(s);
    await _wait(tester, const Duration(seconds: 30));
    expect(_joins(s), joins);
    expect(find.byType(DoorScreen), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('hidden, nothing is asked; back, at once', (tester) async {
    final s = await _ben(tester);
    _go(tester, [AppLifecycleState.inactive, AppLifecycleState.hidden]);
    await tester.pump();
    final reads = _reads(s);
    await tester.pump(const Duration(minutes: 3));
    expect(_reads(s), reads);

    _open(s);
    s.http.answer('GET', _table, v2Lobby('detail_auto_deck_5'));
    _go(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
    await tester.pump(const Duration(milliseconds: 100));
    await s.settle(tester);
    expect(_seated, findsOneWidget);
    await s.close(tester);
  });

  testWidgets('slower after five minutes; after an hour it stops, the screen '
      'may sleep, and one tap asks again', (tester) async {
    final lock = FakeWakelockService();
    final s = await _ben(tester, wakelock: lock);
    expect(lock.isEnabled, isTrue);
    await _wait(tester, const Duration(minutes: 5, seconds: 10));
    final reads = _reads(s);
    await _wait(tester, const Duration(minutes: 1));
    expect(_reads(s) - reads, inInclusiveRange(5, 7));

    expect(find.text(BannerCopy.tryAgain), findsNothing);
    final line = tester.getRect(find.text(JoinCopy.nextGame));
    await _wait(tester, const Duration(minutes: 55));
    expect(tester.getRect(find.text(JoinCopy.nextGame)), line);
    expect(find.text(BannerCopy.tryAgain).hitTestable(), findsOneWidget);
    expect(lock.isEnabled, isFalse);
    final asked = _reads(s);
    await _wait(tester, const Duration(minutes: 1));
    expect(_reads(s), asked);

    await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
    await _wait(tester, const Duration(seconds: 6));
    expect(_reads(s), greaterThan(asked));
    expect(find.text(BannerCopy.tryAgain).hitTestable(), findsNothing);
    expect(lock.isEnabled, isTrue);
    await s.close(tester);
  });

  testWidgets('Leave: a clean 01, and nothing more is asked', (tester) async {
    final s = await _ben(tester);
    await pressLikeAFinger(tester, find.text(CommonCopy.leave));
    await s.settle(tester);
    expect(find.byType(JoinView), findsOneWidget);
    expect(find.text(JoinCopy.joinTable), findsOneWidget);
    final asked = _reads(s) + _joins(s);
    await _wait(tester, const Duration(seconds: 20));
    expect(_reads(s) + _joins(s), asked);
    await s.close(tester);
  });

  testWidgets('Leave while the seat is on its way gives it back', (
    tester,
  ) async {
    final s = await _ben(tester);
    _playing(s, status: 'waiting');
    s.http.answer('POST', _join, serverJoined(v2Lobby('detail_auto_deck_5')));
    _leaves(s);
    final held = s.http.hold(method: 'POST', path: _join);
    await _wait(tester, const Duration(seconds: 6));
    expect(held.length, 1);
    await pressLikeAFinger(tester, find.text(CommonCopy.leave));
    await s.settle(tester);
    held.releaseAll();
    await s.settle(tester);
    expect(_left(s), [
      {'joined_at': '2024-03-07T21:25:38Z'},
    ], reason: 'the stay the knock took, dealt or not');
    expect(find.byType(JoinView), findsOneWidget);
    await s.close(tester);
  });

  for (final route in ['/', '/join/$_code']) {
    testWidgets('their name is taken by then: 01 asks for another, the '
        'table kept (from $route)', (tester) async {
      final s = await _ben(tester, route: route);
      _playing(s, status: 'waiting');
      s.http.answer(
        'POST',
        _join,
        ContractSamples.map('http/lobby/join_name_taken'),
        status: 409,
      );
      await _wait(tester, const Duration(seconds: 6));
      await s.settle(tester);
      expect(said(BannerCopy.nameTaken), findsOneWidget);
      final name = tester.widget<EditableText>(find.byType(EditableText).first);
      expect(name.controller.text, 'Ben');
      expect(name.focusNode.hasFocus, isTrue);
      expect(name.controller.selection.baseOffset, 3);

      // The code is still in it: one tap asks again.
      await _wait(tester, const Duration(seconds: 1));
      final before = _joins(s);
      await pressLikeAFinger(tester, find.text(JoinCopy.join));
      await s.settle(tester);
      expect(_joins(s), before + 1);
      await s.close(tester);
    });
  }

  testWidgets('the table is gone, or filled up: 01 says so', (tester) async {
    var s = await _ben(tester);
    s.http.answer(
      'GET',
      _table,
      ContractSamples.map('http/lobby/not_found'),
      status: 404,
    );
    await _wait(tester, const Duration(seconds: 6));
    await s.settle(tester);
    expect(find.text(BannerCopy.tableClosed), findsOneWidget);
    await s.close(tester);

    s = await _ben(tester);
    _playing(s, status: 'waiting');
    s.http.answer(
      'POST',
      _join,
      ContractSamples.map('http/lobby/join_full'),
      status: 400,
    );
    await _wait(tester, const Duration(seconds: 6));
    await s.settle(tester);
    expect(find.text(BannerCopy.lobbyFull), findsOneWidget);
    await s.close(tester);
  });

  testWidgets(
    'no answer twice: the lantern goes out, said as lost, until one comes',
    (tester) async {
      final s = await _ben(tester);
      final line = tester.getRect(find.text(JoinCopy.nextGame));
      s.http.answer('GET', _table, 'Server Error', status: 503);
      await _wait(tester, const Duration(seconds: 11));
      expect(said(BannerCopy.offline), findsOneWidget);
      expect(tester.getRect(find.text(JoinCopy.nextGame)), line);
      // It asks on by itself: nothing to tap.
      expect(find.text(BannerCopy.tryAgain), findsNothing);
      _playing(s);
      await _wait(tester, const Duration(seconds: 6));
      expect(said(BannerCopy.offline), findsNothing);
      expect(find.byType(DoorScreen), findsOneWidget);
      await s.close(tester);
    },
  );

  // The seat is learned from /me/table/, before the knock's own answer or
  // without it.
  for (final late in [false, true]) {
    testWidgets('seated while away, the answer ${late ? 'late' : 'lost'}: at '
        'the table, and Leave there is a clean 01', (tester) async {
      final s = await _ben(tester);
      _playing(s, status: 'waiting');
      _leaves(s);
      s.http.answer('POST', _join, ContractSamples.map('http/lobby/joined'));
      final held = s.http.hold(method: 'POST', path: _join);
      await _wait(tester, const Duration(seconds: 6));
      expect(held.length, 1);
      _go(tester, [AppLifecycleState.inactive, AppLifecycleState.hidden]);
      await tester.pump();
      _open(s);
      _go(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
      await s.settle(tester);
      expect(_seated, findsOneWidget);
      if (late) held.releaseAll();
      await _wait(tester, const Duration(seconds: 12));
      await s.settle(tester);
      expect(_seated, findsOneWidget, reason: 'the seat is not given back');

      s.offTheTableOnceLeft(_code);
      final joins = _joins(s);
      await pressLikeAFinger(tester, find.text(CommonCopy.leave).first);
      await s.settle(tester);
      await _wait(tester, const Duration(seconds: 12));
      expect(find.byType(DoorScreen), findsNothing);
      expect(find.byType(JoinView), findsOneWidget);
      expect(_joins(s), joins);
      await s.close(tester);
    });
  }

  testWidgets('Leave, and the seat on its way gets no answer: given back', (
    tester,
  ) async {
    final s = await _ben(tester);
    _playing(s, status: 'waiting');
    _leaves(s);
    s.http.answer('POST', _join, 'Server Error', status: 503);
    final held = s.http.hold(method: 'POST', path: _join);
    await _wait(tester, const Duration(seconds: 6));
    await pressLikeAFinger(tester, find.text(CommonCopy.leave));
    await s.settle(tester);
    held.releaseAll();
    await s.settle(tester);
    expect(_left(s), [<String, Object?>{}], reason: 'no answer named the stay');
    expect(find.byType(JoinView), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('Leave, then Join again: the old seat is not given back', (
    tester,
  ) async {
    final s = await _ben(tester);
    _playing(s, status: 'waiting');
    _leaves(s);
    s.http.answer('POST', _join, ContractSamples.map('http/lobby/joined'));
    final held = s.http.hold(method: 'POST', path: _join);
    await _wait(tester, const Duration(seconds: 6));
    await pressLikeAFinger(tester, find.text(CommonCopy.leave));
    await s.settle(tester);
    _open(s);
    await pressLikeAFinger(tester, find.text(JoinCopy.joinTable));
    await s.settle(tester);
    await tester.enterText(find.byType(TextField).last, _code);
    await tester.pump();
    await pressLikeAFinger(tester, find.text(JoinCopy.join));
    await tester.pump(const Duration(milliseconds: 200));
    held.releaseAll();
    await _wait(tester, const Duration(seconds: 2));
    await s.settle(tester);
    expect(s.count('POST', _leave), 0);
    expect(_seated, findsOneWidget);
    await s.close(tester);
  });

  testWidgets('closed in the minute after the game: 01 says it is closed', (
    tester,
  ) async {
    final s = await _ben(tester);
    _playing(s, status: 'finished');
    await _wait(tester, const Duration(seconds: 6));
    s.http.answer(
      'POST',
      _join,
      ContractSamples.map('http/lobby/join_not_found'),
      status: 404,
    );
    await _wait(tester, const Duration(seconds: 3));
    await s.settle(tester);
    expect(find.text(BannerCopy.tableClosed), findsOneWidget);
    await s.close(tester);
  });
}
