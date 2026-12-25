import 'package:dio/dio.dart' show RequestOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show TextField;
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';
import 'package:midnight_village/features/lobby/presentation/door_screen.dart';
import 'package:midnight_village/features/lobby/presentation/join_screen.dart';
import 'package:midnight_village/features/lobby/presentation/where_am_i_provider.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/live_controls.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/sheet/sheet_data.dart';
import '../../../helpers/said.dart';
import '../../../helpers/table_setup.dart';

// One tap on Leave leaves a table with no game running, however this phone
// came to sit there, and takes nobody out of a running one. The server here
// judges each Leave by what it says it was for (`after_game`, `joined_at`).

const _finished = '0b8f7c1e-1111-4c2d-9a6f-1e0b3c4d5e6f';
const _running = '4e9d2a70-2222-4c2d-9a6f-1e0b3c4d5e6f';
const _stay = '2024-03-07T21:25:38Z';
const _laterStay = '2024-03-07T21:40:02Z';

final Map<String, dynamic> _table = v2Lobby('detail_auto_deck_5');
final _code = _table['code'] as String;
final int _ben = memberId(_table, 'Ben');
final _leave = '/lobbies/$_code/leave/';
final _join = '/lobbies/$_code/join/';

/// The table's server: Ben has played [game] there.
class _Server {
  _Server(this.http, {this.seated = false}) {
    http
      ..answerEach(method: 'POST', path: _leave, answer: _leaves)
      ..answerEach(
        method: 'POST',
        path: _join,
        answer: (_) {
          if (closed) return;
          seated = true;
          _tells();
        },
      )
      ..answer('GET', '/lobbies/$_code/', _table);
    opens();
    _tells();
  }

  final MockHttpClient http;
  bool seated;
  bool closed = false;
  String game = _finished;
  bool playing = false;
  String stay = _stay;

  void opens() {
    closed = false;
    http.answer('POST', _join, serverJoined(_table));
  }

  void playsWithoutBen() {
    closed = true;
    http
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
  }

  void plays(String id) {
    game = id;
    playing = true;
    http.answer(
      'GET',
      '/onuw/games/$id/me/',
      withValues(recordedMe('me_look_stage'), {'game_id': id}),
    );
    _tells();
  }

  /// Ben's seat was given up and taken again, and his phone has not heard.
  void seatsAgain() {
    stay = _laterStay;
    final now = v2Lobby('detail_auto_deck_5');
    for (final player
        in (now['players'] as List).cast<Map<String, dynamic>>()) {
      if ((player['user'] as Map)['id'] == _ben) player['joined_at'] = stay;
    }
    http.answer('GET', '/lobbies/$_code/', now);
  }

  /// The host has gone, and Ben hosts.
  void hostedByBen() {
    _host = true;
    final now = v2Lobby('detail_auto_deck_5');
    final ben = (now['players'] as List)
        .cast<Map<String, dynamic>>()
        .map((p) => (p['user'] as Map).cast<String, dynamic>())
        .firstWhere((user) => user['id'] == _ben);
    now['host'] = {...(now['host'] as Map).cast<String, dynamic>(), ...ben};
    http.answer('GET', '/lobbies/$_code/', now);
    _tells();
  }

  bool _host = false;

  void _tells() => http.answer(
    'GET',
    '/me/table/',
    seated
        ? serverMyTable(
            code: _code,
            isHost: _host,
            status: playing ? 'in_game' : 'waiting',
            gameId: game,
            phase: playing ? 'night' : 'results',
          )
        : serverMyTable(),
  );

  void _leaves(RequestOptions request) {
    final said = (request.data as Map).cast<String, Object?>();
    if (!seated || (said['joined_at'] ?? stay) != stay) {
      http.answer(
        'POST',
        _leave,
        ContractSamples.map('http/lobby/leave_not_member'),
        status: 400,
      );
    } else if (said.containsKey('after_game') && said['after_game'] != game) {
      http.answer(
        'POST',
        _leave,
        {'detail': 'The table has dealt since that tap.', 'code': 'game_dealt'},
        status: 409,
        offContract: true,
      );
    } else {
      seated = false;
      _tells();
      http.answer('POST', _leave, ContractSamples.map('http/lobby/left'));
    }
  }

  /// What each Leave said it was for.
  List<Map<String, Object?>> get left => [
    for (final r in http.requests)
      if (r.method == 'POST' && r.path == _leave)
        (r.data as Map).cast<String, Object?>(),
  ];
}

typedef _Phone = ({TableSetup s, _Server server});

Future<_Phone> _opened(
  WidgetTester tester, {
  String route = '/',
  bool seated = false,
}) async {
  late final _Server server;
  final s = await TableSetup.pump(
    tester,
    signedInAs: 'Ben',
    userId: _ben,
    route: route,
    healTiming: const HealTiming(),
    before: (s) => server = _Server(s.http, seated: seated),
  );
  return (s: s, server: server);
}

Future<void> _press(WidgetTester tester, TableSetup s, Finder what) async {
  await pressLikeAFinger(tester, what);
  await tester.pump();
  await s.settle(tester);
}

Future<void> _tapLeave(WidgetTester tester, TableSetup s) =>
    _press(tester, s, find.text(CommonCopy.leave).last);

/// At 02 after joining again, a Leave over a minute old refused as the line
/// comes back: "Not sent.".
Future<_Phone> _toldTooOld(WidgetTester tester) async {
  final phone = await _byCodeAfterAReload(tester);
  final (:s, :server) = phone;
  final line = s.http.hold(method: 'POST', path: _leave);
  await _tapLeave(tester, s);
  for (var i = 0; i < 70; i++) {
    await tester.pump(const Duration(seconds: 1));
    while (line.length > 0) {
      line.lose();
    }
  }
  expect(said(BannerCopy.notSent), findsOneWidget);
  s.http.stopHolding(method: 'POST', path: _leave);
  final sent = server.left.length;
  s.networkBack();
  await s.settle(tester);
  expect(server.left, hasLength(sent + 1));
  expect(said(BannerCopy.notSent), findsOneWidget);
  expect(server.seated, isTrue);
  return phone;
}

Future<void> _joinByCode(WidgetTester tester, TableSetup s) async {
  await _press(tester, s, find.text(JoinCopy.joinTable));
  await tester.enterText(find.byType(TextField).last, _code);
  await tester.pump();
  await _press(tester, s, find.text(JoinCopy.join));
}

Future<_Phone> _byFirstRead(WidgetTester tester) =>
    _opened(tester, seated: true);

Future<_Phone> _byJoiningAgain(WidgetTester tester) async {
  final phone = await _opened(tester, seated: true);
  await _tapLeave(tester, phone.s);
  expect(find.byType(JoinView), findsOneWidget);
  await _joinByCode(tester, phone.s);
  phone.s.http.requests.clear();
  return phone;
}

Future<_Phone> _byCodeAfterAReload(WidgetTester tester) async {
  final phone = await _opened(tester);
  await _joinByCode(tester, phone.s);
  return phone;
}

Future<_Phone> _byLinkAfterAReload(WidgetTester tester) async {
  final phone = await _opened(tester, route: '/join/$_code');
  await _press(tester, phone.s, find.text(JoinCopy.join));
  return phone;
}

Future<_Phone> _byKnocking(WidgetTester tester) async {
  final phone = await _opened(tester, route: '/join/$_code');
  phone.server.playsWithoutBen();
  await _press(tester, phone.s, find.text(JoinCopy.join));
  expect(find.byType(DoorScreen), findsOneWidget);
  phone.server.opens();
  phone.s.http.answer('GET', '/lobbies/$_code/', {
    ..._table,
    'status': 'waiting',
  });
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
  await phone.s.settle(tester);
  return phone;
}

void _noWords() {
  for (final words in [
    BannerCopy.notSent,
    BannerCopy.lobbyClosed,
    BannerCopy.cannotLeave,
  ]) {
    expect(said(words), findsNothing, reason: words);
  }
  expect(find.text(BannerCopy.tryAgain), findsNothing);
}

void main() {
  for (final (how, sits) in [
    ('/me/table/ said so first', _byFirstRead),
    ('they left and joined again', _byJoiningAgain),
    ('the page was opened anew, then the code', _byCodeAfterAReload),
    ('the page was opened anew by the link', _byLinkAfterAReload),
    ('they waited at the door', _byKnocking),
  ]) {
    testWidgets('at a table whose last game they played, seated as $how: one '
        'tap on Leave leaves, five minutes later too', (tester) async {
      final (:s, :server) = await sits(tester);
      expect(find.byType(AtTableScreen), findsOneWidget);
      for (var i = 0; i < 60; i++) {
        s.event({'type': 'beat', 'every': 5.0, 'rev': 1});
        await tester.pump(const Duration(seconds: 5));
      }
      await _tapLeave(tester, s);
      expect(find.byType(JoinView), findsOneWidget);
      expect(server.seated, isFalse);
      expect(server.left.last, {'after_game': _finished, 'joined_at': _stay});
      expect(server.left.length, lessThanOrEqualTo(2));
      _noWords();
      await s.close(tester);
    });

    testWidgets('dealt meanwhile, seated as $how: Leave takes nobody out of '
        'the running game, and the phone goes there', (tester) async {
      final (:s, :server) = await sits(tester);
      expect(find.byType(AtTableScreen), findsOneWidget);
      server.plays(_running);
      await _tapLeave(tester, s);
      expect(server.seated, isTrue);
      expect(server.left, hasLength(1));
      expect(find.byType(TableShell), findsOneWidget);
      expect(find.byType(AtTableScreen), findsNothing);
      _noWords();
      await s.close(tester);
    });
  }

  for (final lobbyAnswers in [true, false]) {
    testWidgets('a Leave for a stay that is over, while they sit there: '
        '${lobbyAnswers ? 'the next tap names the new one' : 'with no lobby '
                  'read, the next tap names none'}, and leaves', (
      tester,
    ) async {
      final (:s, :server) = await _byFirstRead(tester);
      server.seatsAgain();
      if (!lobbyAnswers) s.http.hold(method: 'GET', path: '/lobbies/$_code/');
      await _tapLeave(tester, s);
      expect(find.byType(AtTableScreen), findsOneWidget);
      expect(server.seated, isTrue);
      _noWords();
      await _tapLeave(tester, s);
      expect(find.byType(JoinView), findsOneWidget);
      expect(server.left, [
        {'after_game': _finished, 'joined_at': _stay},
        {'after_game': _finished, if (lobbyAnswers) 'joined_at': _laterStay},
      ]);
      await s.close(tester);
    });
  }

  for (final dealt in [false, true]) {
    testWidgets('joined again, and the line is dead for over a minute after '
        'the Leave: "Not sent." stays, nothing goes by itself, and '
        '${dealt ? 'the next game takes it away' : 'Try again leaves'}', (
      tester,
    ) async {
      final (:s, :server) = await _toldTooOld(tester);
      final sent = server.left.length;
      s.networkBack();
      await tester.pump(const Duration(minutes: 1));
      await s.settle(tester);
      expect(server.left.length, sent);
      expect(server.seated, isTrue);
      expect(find.byType(AtTableScreen), findsOneWidget);
      expect(said(BannerCopy.notSent), findsOneWidget);
      if (dealt) {
        server.plays(_running);
        s.container(tester).invalidate(myTableProvider);
        await s.settle(tester);
        expect(find.byType(TableShell), findsOneWidget);
        expect(server.left.length, sent);
      } else {
        await _press(tester, s, find.text(BannerCopy.tryAgain));
        expect(find.byType(JoinView), findsOneWidget);
        expect(server.left, hasLength(sent + 1));
        expect(server.left.last, {'after_game': _finished, 'joined_at': _stay});
        await _joinByCode(tester, s);
        expect(find.byType(AtTableScreen), findsOneWidget);
      }
      _noWords();
      await s.close(tester);
    });
  }

  testWidgets('a Leave told as too old, then Share: the line is gone, and '
      'nothing is sent after it', (tester) async {
    final (:s, :server) = await _toldTooOld(tester);
    final sent = server.left.length;
    await pressControl(tester, (words: TableCopy.share, nth: 0));
    await s.settle(tester);
    _noWords();
    s.networkBack();
    await tester.pump(const Duration(minutes: 2));
    await s.settle(tester);
    _noWords();
    expect(find.byType(AtTableScreen), findsOneWidget);
    expect(server.seated, isTrue);
    expect(server.left, hasLength(sent));
    await s.close(tester);
  });

  testWidgets('a Leave told as too old, then this friend hosts and their '
      'Start is lost: Try again starts, and leaves nobody', (tester) async {
    final (:s, :server) = await _toldTooOld(tester);
    final sent = server.left.length;
    server.hostedByBen();
    await s.dropLobbySocket();
    await tester.pump(const Duration(seconds: 3));
    await s.settle(tester);
    final start = '/onuw/lobbies/$_code/start/';
    s.http.answer('POST', start, 'Server Error', status: 503);
    await _press(tester, s, find.text(TableCopy.start));
    await s.settle(tester);
    expect(said(BannerCopy.notSent), findsOneWidget);
    final starts = s.count('POST', start);
    expect(starts, greaterThan(0));
    await _press(tester, s, find.text(BannerCopy.tryAgain));
    expect(s.count('POST', start), starts + 1);
    expect(server.left, hasLength(sent));
    expect(server.seated, isTrue);
    await s.close(tester);
  });

  for (final (what, answer, status) in [
    ('they are not at the table (400)', 'leave_not_member', 400),
    ('the table is gone (404)', 'leave_not_found', 404),
  ]) {
    testWidgets('a Leave that landed, its answer lost, and the next copy '
        'told that $what: that one tap leaves', (tester) async {
      final (:s, server: _) = await _byFirstRead(tester);
      s.http.answerEach(method: 'POST', path: _leave, answer: (_) {});
      s.http.answer(
        'POST',
        _leave,
        ContractSamples.map('http/lobby/$answer'),
        status: status,
      );
      final line = s.http.hold(method: 'POST', path: _leave);
      final table = s.http.hold(method: 'GET', path: '/me/table/');
      await pressLikeAFinger(tester, find.text(CommonCopy.leave).last);
      await tester.pump();
      s.http
        ..stopHolding(method: 'POST', path: _leave)
        ..answer('GET', '/me/table/', serverMyTable())
        ..answer(
          'GET',
          '/lobbies/$_code/',
          ContractSamples.map('http/lobby/leave_not_found'),
          status: 404,
          offContract: true,
        );
      line.lose();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(seconds: 1));
        _noWords();
      }
      expect(s.count('POST', _leave), greaterThan(1));
      s.http.stopHolding(method: 'GET', path: '/me/table/');
      table.releaseAll();
      await s.settle(tester);
      expect(find.byType(JoinView), findsOneWidget);
      expect(find.byType(AtTableScreen), findsNothing);
      _noWords();
      await s.close(tester);
    });
  }
}
