import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/features/lobby/presentation/door_screen.dart';
import 'package:midnight_village/features/lobby/presentation/freed_seat_screen.dart';
import 'package:midnight_village/features/lobby/presentation/friend_street.dart';
import 'package:midnight_village/features/lobby/presentation/join_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/said.dart';
import '../../../helpers/table_setup.dart';

// The host taps a friend's house or name: one slip hangs from the name, and a
// tap on it frees the seat. The friend's phone says so and offers it back.

const _code = 'V9YC2J';
const _takeOff = '/lobbies/$_code/take-off/';
const _join = '/lobbies/$_code/join/';

Words _slip(String name) => TableCopy.freeSeat.fill({'name': name});

List<Map<String, dynamic>> _players(Map<String, dynamic> lobby) =>
    (lobby['players'] as List).cast<Map<String, dynamic>>();

/// Ana's five, without [name].
Map<String, dynamic> _without(String name) {
  final lobby = v2Lobby('detail_auto_deck_5');
  _players(
    lobby,
  ).removeWhere((p) => (p['user'] as Map)['display_name'] == name);
  return lobby;
}

/// The server frees [name]'s seat.
void _frees(TableSetup s, String name) =>
    s.http.answer('POST', _takeOff, _without(name), offContract: true);

Future<TableSetup> _table(
  WidgetTester tester, {
  String viewer = 'Ana',
  Set<String> dropped = const {},
}) => TableSetup.pump(
  tester,
  lobby: v2Lobby('detail_auto_deck_5', dropped: dropped),
  viewer: viewer,
);

Future<void> _tap(WidgetTester tester, TableSetup s, Finder what) async {
  await pressLikeAFinger(tester, what);
  await s.settle(tester);
}

void main() {
  for (final dropped in [
    <String>{},
    {'Cleo'},
  ]) {
    testWidgets('two taps free a seat, the phone '
        '${dropped.isEmpty ? 'there' : 'gone'}', (tester) async {
      final s = await _table(tester, dropped: dropped);
      expect(find.text(_slip('Cleo')), findsNothing);
      await _tap(tester, s, find.text('Cleo'));
      expect(find.text(_slip('Cleo')), findsOneWidget);
      expect(s.count('POST', _takeOff), 0);

      _frees(s, 'Cleo');
      await _tap(tester, s, find.text(_slip('Cleo')));
      expect(s.count('POST', _takeOff), 1);
      expect(find.text(_slip('Cleo')), findsNothing);
      expect(find.text('Cleo'), findsNothing);
      expect(find.text('Dev'), findsOneWidget);
      await s.close(tester);
    });
  }

  testWidgets('the slip goes at a tap elsewhere, and moves to another friend', (
    tester,
  ) async {
    final s = await _table(tester);
    await _tap(tester, s, find.text('Cleo'));
    await _tap(tester, s, find.text('Ben'));
    expect(find.text(_slip('Cleo')), findsNothing);
    expect(find.text(_slip('Ben')), findsOneWidget);
    await _tap(tester, s, find.text('Ben'));
    expect(find.text(_slip('Ben')), findsNothing);
    await _tap(tester, s, find.text('Ben'));
    await _tap(tester, s, find.text(_code));
    expect(find.text(_slip('Ben')), findsNothing);
    expect(s.count('POST', _takeOff), 0);
    await s.close(tester);
  });

  testWidgets('never for oneself, and never for a guest', (tester) async {
    final s = await _table(tester);
    await _tap(tester, s, find.text('Ana'));
    expect(find.text(_slip('Ana')), findsNothing);
    await s.close(tester);

    final guest = await _table(tester, viewer: 'Ben');
    await _tap(tester, guest, find.text('Cleo'));
    expect(find.text(_slip('Cleo')), findsNothing);
    await guest.close(tester);
  });

  testWidgets('no answer says "Not sent." and "Try again" sends it', (
    tester,
  ) async {
    final s = await _table(tester);
    s.http.answer('POST', _takeOff, 'Server Error', status: 503);
    await _tap(tester, s, find.text('Cleo'));
    await _tap(tester, s, find.text(_slip('Cleo')));
    await tester.pump(const Duration(seconds: 30));
    await s.settle(tester);
    expect(said(BannerCopy.notSent), findsOneWidget);
    expect(find.text('Cleo'), findsOneWidget);
    _frees(s, 'Cleo');
    await _tap(tester, s, find.text(BannerCopy.tryAgain));
    expect(find.text('Cleo'), findsNothing);
    await s.close(tester);
  });

  testWidgets('a screen reader hears a button with the name', (tester) async {
    final handle = tester.ensureSemantics();
    final s = await _table(tester);
    final node = tester.getSemantics(find.bySemanticsLabel('Cleo'));
    final data = node.getSemanticsData();
    expect(data.label, contains('Cleo'));
    expect(data.flagsCollection.isButton, isTrue);
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    await s.close(tester);
    handle.dispose();
  });

  group('the friend whose seat was freed', () {
    Future<TableSetup> freed(WidgetTester tester) async {
      final s = await _table(tester, viewer: 'Ben');
      s
        ..lobby = null
        ..answerTable()
        ..http.answer('GET', '/lobbies/$_code/', _without('Ben'))
        ..event({'type': 'lobby_update', 'data': _without('Ben')});
      await s.settle(tester);
      return s;
    }

    testWidgets('reads so under their own name, and one tap sits them down '
        'again', (tester) async {
      final s = await freed(tester);
      expect(find.byType(FreedSeatScreen), findsOneWidget);
      expect(find.text(JoinCopy.seatEmpty), findsOneWidget);
      expect(find.text('Ben'), findsOneWidget);
      final lines = s.lobbyConnections.length;
      await tester.pump(const Duration(minutes: 2));
      expect(s.count('POST', _join), 0, reason: 'nothing by itself');
      expect(s.lobbyConnections, hasLength(lines), reason: 'no line knocks');

      s.http.answer('POST', _join, ContractSamples.map('http/lobby/joined'));
      s.sitAt(v2Lobby('detail_auto_deck_5'), 'Ben');
      await _tap(tester, s, find.text(JoinCopy.sitAgain));
      expect(find.byType(FreedSeatScreen), findsNothing);
      expect(find.byType(FriendStreet), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('a game runs by then: the wait for the next one', (
      tester,
    ) async {
      final s = await freed(tester);
      s.http
        ..answer(
          'POST',
          _join,
          ContractSamples.map('http/lobby/join_closed'),
          status: 400,
        )
        ..answer(
          'GET',
          '/lobbies/$_code/',
          v2Lobby('detail_in_game')..['code'] = _code,
        );
      await _tap(tester, s, find.text(JoinCopy.sitAgain));
      expect(find.byType(DoorScreen), findsOneWidget);
      expect(find.text(JoinCopy.nextGame), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('no answer: "Try again" in the same place', (tester) async {
      final s = await freed(tester);
      s.http.answer('POST', _join, 'Server Error', status: 503);
      await _tap(tester, s, find.text(JoinCopy.sitAgain));
      await tester.pump(const Duration(seconds: 30));
      await s.settle(tester);
      expect(find.byType(FreedSeatScreen), findsOneWidget);
      expect(find.text(BannerCopy.tryAgain), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('Leave is 01, and it stays so', (tester) async {
      final s = await freed(tester);
      await _tap(tester, s, find.text(CommonCopy.leave));
      expect(find.byType(FreedSeatScreen), findsNothing);
      expect(find.byType(JoinView), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('the table is full: 01 says so, with no way back offered', (
      tester,
    ) async {
      final s = await _table(tester, viewer: 'Ben');
      final full = _without('Ben')..['max_players'] = 4;
      s
        ..lobby = null
        ..answerTable()
        ..http.answer('GET', '/lobbies/$_code/', full)
        ..event({'type': 'lobby_update', 'data': full});
      await s.settle(tester);
      expect(said(BannerCopy.lobbyFull), findsOneWidget);
      expect(find.text(JoinCopy.sitAgain), findsNothing);
      await s.close(tester);
    });

    testWidgets('the table is gone: 01 says so', (tester) async {
      final s = await _table(tester, viewer: 'Ben');
      s
        ..lobby = null
        ..answerTable()
        ..http.answer(
          'GET',
          '/lobbies/$_code/',
          ContractSamples.map('http/lobby/not_found'),
          status: 404,
        )
        ..event({'type': 'lobby_update', 'data': _without('Ben')});
      await s.settle(tester);
      expect(find.text(JoinCopy.sitAgain), findsNothing);
      expect(said(BannerCopy.tableClosed), findsOneWidget);
      await s.close(tester);
    });
  });

  testWidgets("one's own Leave never says the seat was freed", (tester) async {
    final s = await _table(tester, viewer: 'Ben');
    s
      ..http.answer('GET', '/lobbies/$_code/', _without('Ben'))
      ..offTheTableOnceLeft(_code)
      ..http.answer(
        'POST',
        '/lobbies/$_code/leave/',
        ContractSamples.map('http/lobby/left'),
      );
    await _tap(tester, s, find.text(CommonCopy.leave));
    expect(find.byType(FreedSeatScreen), findsNothing);
    expect(find.byType(JoinView), findsOneWidget);
    await s.close(tester);
  });
}
