import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/core/api/authenticated_client.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/lobby/presentation/join_flow.dart';
import 'package:midnight_village/features/lobby/presentation/join_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/said.dart';
import '../../../helpers/table_setup.dart';

const _guest = '/auth/guest/';
const _history = '/onuw/me/recent-games/';
const _ann = 900;

Map<String, dynamic> _account(String name, int id, {String? access}) {
  final made = ContractSamples.map('http/auth/guest_created');
  return withValues(made, {
    'access': ?access,
    'user': {'id': id, 'display_name': name},
  });
}

/// An access token that says whose it is, as the server's do.
String _tokenOf(int user, {DateTime? ends}) {
  String part(Object value) =>
      base64Url.encode(utf8.encode(json.encode(value))).replaceAll('=', '');
  final claims = {
    'user_id': '$user',
    if (ends != null) 'exp': ends.millisecondsSinceEpoch ~/ 1000,
  };
  return '${part({'alg': 'HS256'})}.${part(claims)}.signature';
}

/// The three ways in, each with the request that seats the player.
enum _Way {
  start('/lobbies/'),
  join('/lobbies/K7QX4M/join/'),
  link('/lobbies/K7QX4M/join/');

  const _Way(this.path);
  final String path;

  Map<String, dynamic> get table => switch (this) {
    start => v2Lobby('created_with_defaults', rename: {'Ana': 'Bob'}),
    _ => v2Lobby('joined', rename: {'Ben': 'Bob'}),
  };
}

Future<TableSetup> _open(
  WidgetTester tester, {
  String? account = 'Ann',
  _Way way = _Way.start,
  bool? lastWon,
}) => TableSetup.pump(
  tester,
  realAuth: true,
  signedInAs: account,
  lastWon: lastWon,
  before: (s) {
    if (account != null) s.saved['access_token'] = _tokenOf(_ann);
  },
  route: way == _Way.link ? '/join/K7QX4M' : '/',
);

Future<void> _press(WidgetTester tester, TableSetup setup, String words) async {
  final button = find.text(words).last;
  await tester.ensureVisible(button);
  await tester.pump();
  await pressLikeAFinger(tester, button);
  await setup.settle(tester);
}

Future<void> _typeName(WidgetTester tester, String name) async {
  await tester.enterText(find.byType(TextField).first, name);
  await tester.pump();
}

Future<void> _go(WidgetTester tester, TableSetup setup, _Way way) async {
  if (way == _Way.join) {
    await _press(tester, setup, JoinCopy.joinTable);
    await tester.enterText(find.byType(TextField).last, 'K7QX4M');
    await tester.pump();
  }
  await _press(
    tester,
    setup,
    way == _Way.start ? JoinCopy.startTable : JoinCopy.join,
  );
}

void _down(TableSetup setup) =>
    setup.http.answer('POST', _guest, 'Server Error', status: 503);

/// The server is back: Bob's account, then his seat.
void _up(TableSetup setup, _Way way) {
  final table = way.table;
  final bob = memberId(table, 'Bob');
  setup.http
    ..answer('POST', _guest, _account('Bob', bob), status: 201)
    ..answerEach(
      method: 'POST',
      path: way.path,
      answer: (_) => setup.sitAt(table, 'Bob'),
    )
    ..answer('POST', way.path, table, status: way == _Way.start ? 201 : 200);
}

List<Object?> _namesAsked(TableSetup setup) => [
  for (final r in setup.http.requests)
    if (r.path == _guest) (r.data as Map)['display_name'],
];

AuthState _auth(WidgetTester tester, TableSetup setup) =>
    setup.container(tester).read(authProvider);

/// Ann's account is still this device's own.
void _expectAnnKept(TableSetup setup) => expect(setup.saved, {
  'access_token': _tokenOf(_ann),
  'refresh_token': 'saved-refresh',
  'user_id': '$_ann',
  'display_name': 'Ann',
});

void main() {
  testWidgets('a table link never asks for either hidden home number', (
    tester,
  ) async {
    final setup = await _open(tester, way: _Way.link, lastWon: true);
    expect(find.byType(JoinView), findsOneWidget);
    expect(setup.count('GET', '/me/table/'), greaterThan(0));
    expect(setup.count('GET', '/stats/online/'), 0);
    expect(setup.count('GET', _history), 0);
    await setup.close(tester);
  });

  for (final way in [_Way.start, _Way.join]) {
    testWidgets('first ${way.name}: no history while waiting for a seat or '
        'fading to the table', (tester) async {
      final setup = await _open(tester, account: null);
      _up(setup, way);
      final seat = setup.http.hold(method: 'POST', path: way.path);
      await _typeName(tester, 'Bob');
      await _go(tester, setup, way);
      expect(seat.length, 1);
      await tester.pump(const Duration(seconds: 3));
      expect(setup.count('GET', _history), 0);
      seat.releaseAll();
      await setup.settle(tester);
      expect(find.byType(JoinView), findsNothing);
      expect(setup.count('GET', _history), 0);
      await setup.close(tester);
    });
  }

  testWidgets('a seat failure shows signed-in home and reads history', (
    tester,
  ) async {
    final setup = await _open(tester, account: null);
    setup.http
      ..answer('POST', _guest, _account('Bob', 12), status: 201)
      ..answer('POST', '/lobbies/', 'Server Error', status: 503);
    await _typeName(tester, 'Bob');
    await _go(tester, setup, _Way.start);
    expect(said(BannerCopy.notSent), findsOneWidget);
    expect(setup.count('GET', _history), 1);
    await setup.close(tester);
  });

  testWidgets('the same account keeps its history while starting', (
    tester,
  ) async {
    final setup = await _open(tester, lastWon: true);
    setup.http.answer('POST', '/lobbies/', 'Server Error', status: 503);
    final seat = setup.http.hold(method: 'POST', path: '/lobbies/');
    await _go(tester, setup, _Way.start);
    expect(seat.length, 1);
    expect(tester.widget<JoinView>(find.byType(JoinView)).lastWon, isTrue);
    seat.releaseAll();
    await setup.settle(tester);
    expect(said(BannerCopy.notSent), findsOneWidget);
    expect(setup.count('GET', _history), 1);
    await setup.close(tester);
  });

  group('a saved account, another name typed, the server out of reach', () {
    for (final way in _Way.values) {
      testWidgets('${way.name}: "Try again" sends the same name each time, '
          'and once answered the player sits down with it', (tester) async {
        final setup = await _open(tester, way: way);
        _down(setup);
        await _typeName(tester, 'Bob');
        await _go(tester, setup, way);

        for (var failed = 1; failed <= 3; failed++) {
          expect(_namesAsked(setup), List.filled(failed, 'Bob'));
          expect(said(BannerCopy.notSent), findsOneWidget);
          if (failed < 3) await _press(tester, setup, BannerCopy.tryAgain);
        }
        _expectAnnKept(setup);

        _up(setup, way);
        await _press(tester, setup, BannerCopy.tryAgain);
        await setup.settle(tester);

        expect(_namesAsked(setup), List.filled(4, 'Bob'));
        expect(setup.count('POST', way.path), 1);
        expect(find.byType(JoinView), findsNothing, reason: 'at the table');
        expect(setup.saved['display_name'], 'Bob');
        expect(setup.saved['user_id'], '${setup.viewerId}');
        await setup.close(tester);
      });
    }

    testWidgets('an answer that never comes is the same: "Try again" sends '
        'the name again, and one seat is asked for', (tester) async {
      final setup = await _open(tester);
      _up(setup, _Way.start);
      final lost = setup.http.hold(method: 'POST', path: _guest);
      await _typeName(tester, 'Bob');
      await _go(tester, setup, _Way.start);
      expect(lost.length, 1);
      await tester.pump(AuthenticatedClient.timeout);
      await setup.settle(tester);
      expect(said(BannerCopy.notSent), findsOneWidget);
      _expectAnnKept(setup);

      setup.http.stopHolding(method: 'POST', path: _guest);
      await _press(tester, setup, BannerCopy.tryAgain);
      // The first answer turns up after all: nobody listens to it.
      lost.releaseAll();
      await setup.settle(tester);

      expect(_namesAsked(setup), ['Bob', 'Bob']);
      expect(setup.count('POST', '/lobbies/'), 1);
      expect(find.byType(JoinView), findsNothing, reason: 'at the table');
      await setup.close(tester);
    });

    testWidgets('two quick taps with a new name ask for one account and one '
        'seat', (tester) async {
      final setup = await _open(tester);
      _up(setup, _Way.start);
      final asked = setup.http.hold(method: 'POST', path: _guest);
      await _typeName(tester, 'Bob');
      final button = tester.getCenter(find.text(JoinCopy.startTable).last);
      for (var tap = 0; tap < 2; tap++) {
        final finger = await tester.startGesture(button);
        await tester.pump(fingerFrame);
        // No frame between this lift and the next touch.
        await finger.up();
      }
      await setup.settle(tester);
      expect(asked.length, 1);

      asked.releaseAll();
      await setup.settle(tester);

      expect(_namesAsked(setup), ['Bob']);
      expect(setup.count('POST', '/lobbies/'), 1);
      expect(find.byType(JoinView), findsNothing, reason: 'at the table');
      await setup.close(tester);
    });

    testWidgets('a second start before the screen has drawn the first asks for '
        'nothing more', (tester) async {
      final setup = await _open(tester);
      _up(setup, _Way.start);
      final asked = setup.http.hold(method: 'POST', path: _guest);
      final flow = setup.container(tester).read(joinFlowProvider.notifier);

      final first = flow.start('Bob');
      final second = flow.start('Bob');
      await setup.settle(tester);
      expect(asked.length, 1);
      expect(await second, isFalse);

      asked.releaseAll();
      await setup.settle(tester);

      expect(await first, isTrue);
      expect(_namesAsked(setup), ['Bob']);
      expect(setup.count('POST', '/lobbies/'), 1);
      await setup.close(tester);
    });

    testWidgets('the player goes back to their own name: one tap sits them '
        'down with the account they had, and none is made', (tester) async {
      final setup = await _open(tester);
      _down(setup);
      await _typeName(tester, 'Bob');
      await _go(tester, setup, _Way.start);

      final table = v2Lobby('created_with_defaults', rename: {'Ana': 'Ann'});
      setup.http.answer('POST', '/lobbies/', table, status: 201);
      await _typeName(tester, 'Ann');
      expect(said(BannerCopy.notSent), findsNothing);
      await _go(tester, setup, _Way.start);

      expect(_namesAsked(setup), ['Bob']);
      expect(setup.count('POST', '/lobbies/'), 1);
      _expectAnnKept(setup);
      expect(
        _auth(tester, setup),
        isA<AuthAuthenticated>().having((a) => a.user.id, 'who', _ann),
      );
      await setup.close(tester);
    });

    testWidgets('01 stays as it was: the typed name, and nothing read again', (
      tester,
    ) async {
      final setup = await _open(tester);
      _down(setup);
      final view = tester.state(find.byType(JoinView));
      final reads = setup.count('GET', '/me/table/');
      await _typeName(tester, 'Bob');
      await _go(tester, setup, _Way.start);

      expect(tester.state(find.byType(JoinView)), same(view));
      expect(find.text('Bob'), findsOneWidget);
      expect(setup.count('GET', '/me/table/'), reads);
      await setup.close(tester);
    });

    testWidgets('made after a failure, with no seat yet: the last game of the '
        'account before is not said of the new one', (tester) async {
      final setup = await _open(tester, lastWon: true);
      bool? lastWon() => tester.widget<JoinView>(find.byType(JoinView)).lastWon;
      expect(lastWon(), isTrue);
      _down(setup);
      await _typeName(tester, 'Bob');
      await _go(tester, setup, _Way.start);

      _up(setup, _Way.start);
      setup.http
        ..answerEach(method: 'POST', path: '/lobbies/', answer: (_) {})
        ..answer('POST', '/lobbies/', 'Server Error', status: 503)
        ..answer('GET', '/onuw/me/recent-games/', 'Server Error', status: 503);
      await _press(tester, setup, BannerCopy.tryAgain);

      expect(setup.saved['display_name'], 'Bob');
      expect(lastWon(), isNull);
      await setup.close(tester);
    });

    testWidgets('a name the server refuses leaves their account kept too, '
        'and "Try again" sends it again', (tester) async {
      final setup = await _open(tester);
      setup.http.answer(
        'POST',
        _guest,
        ContractSamples.map('http/auth/guest_invalid_name'),
        status: 400,
      );
      await _typeName(tester, 'Bob');
      await _go(tester, setup, _Way.start);
      expect(said(BannerCopy.notSent), findsOneWidget);
      _expectAnnKept(setup);

      await _press(tester, setup, BannerCopy.tryAgain);
      expect(_namesAsked(setup), ['Bob', 'Bob']);
      _expectAnnKept(setup);
      await setup.close(tester);
    });
  });

  testWidgets('another tab signed in as someone else meanwhile: "Try again" '
      'never writes over that account; it is read back', (tester) async {
    final setup = await _open(tester);
    _down(setup);
    await _typeName(tester, 'Bob');
    await _go(tester, setup, _Way.start);

    final container = setup.container(tester);
    await container
        .read(tokenStorageProvider)
        .saveTokens(accessToken: _tokenOf(77), refreshToken: 'zed-refresh');
    setup.saved.addAll({'user_id': '77', 'display_name': 'Zed'});
    _up(setup, _Way.start);
    await _press(tester, setup, BannerCopy.tryAgain);

    expect(_namesAsked(setup), ['Bob']);
    expect(setup.saved['refresh_token'], 'zed-refresh');
    expect(
      _auth(tester, setup),
      isA<AuthAuthenticated>().having((a) => a.user.id, 'who', 77),
    );
    await setup.close(tester);
  });

  testWidgets('the saved account is refused (it is gone) while the new name '
      'is on its way: the failure does not bring it back, and "Try again" '
      'sends the name', (tester) async {
    final setup = await _open(tester);
    _down(setup);
    final held = setup.http.hold(method: 'POST', path: _guest);
    await _typeName(tester, 'Bob');
    await _go(tester, setup, _Way.start);

    // As `AuthInterceptor` does when the server refuses the sign-in.
    final container = setup.container(tester);
    await container.read(tokenStorageProvider).deleteTokens();
    container.invalidate(authProvider);
    await setup.settle(tester);
    setup.http.stopHolding(method: 'POST', path: _guest);
    held.releaseAll();
    await setup.settle(tester);
    expect(_auth(tester, setup), isNot(isA<AuthAuthenticated>()));
    expect(said(BannerCopy.notSent), findsOneWidget);

    _up(setup, _Way.start);
    await _press(tester, setup, BannerCopy.tryAgain);
    await setup.settle(tester);
    expect(_namesAsked(setup), ['Bob', 'Bob']);
    expect(find.byType(JoinView), findsNothing, reason: 'at the table');
    await setup.close(tester);
  });

  testWidgets('the saved account not read back yet: "Try again" on the '
      'opening asks for it at once, then 01 shows', (tester) async {
    const renew = '/auth/token/refresh/';
    final setup = await TableSetup.pump(
      tester,
      realAuth: true,
      signedInAs: 'Ann',
      before: (s) {
        s.saved['access_token'] = _tokenOf(_ann, ends: DateTime.utc(2020));
        s.http.answer('POST', renew, 'Server Error', status: 503);
      },
    );
    await setup.settle(tester);
    expect(find.byType(JoinView), findsNothing);
    setup.http.answer(
      'POST',
      renew,
      ContractSamples.map('http/auth/token_refreshed'),
    );
    final sent = setup.count('POST', renew);

    await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
    await tester.pump();
    expect(setup.count('POST', renew), sent + 1);
    await setup.settle(tester);
    expect(find.byType(JoinView), findsOneWidget);
    await setup.close(tester);
  });

  testWidgets('never signed in: "Try again" sends the first name again each '
      'time, then the player sits down', (tester) async {
    final setup = await _open(tester, account: null);
    _down(setup);
    await _typeName(tester, 'Bob');
    await _go(tester, setup, _Way.start);
    await _press(tester, setup, BannerCopy.tryAgain);
    expect(said(BannerCopy.notSent), findsOneWidget);

    _up(setup, _Way.start);
    await _press(tester, setup, BannerCopy.tryAgain);
    await setup.settle(tester);
    expect(_namesAsked(setup), ['Bob', 'Bob', 'Bob']);
    expect(find.byType(JoinView), findsNothing, reason: 'at the table');
    await setup.close(tester);
  });

  testWidgets('the account made, the seat not answered: "Try again" asks for '
      'the seat with that account, never a second one', (tester) async {
    final setup = await _open(tester);
    _up(setup, _Way.start);
    final table = _Way.start.table;
    setup.http
      ..answerEach(method: 'POST', path: '/lobbies/', answer: (_) {})
      ..answer('POST', '/lobbies/', 'Server Error', status: 503);
    await _typeName(tester, 'Bob');
    await _go(tester, setup, _Way.start);
    expect(said(BannerCopy.notSent), findsOneWidget);
    await _press(tester, setup, BannerCopy.tryAgain);
    expect(setup.count('POST', '/lobbies/'), 2);

    setup.http.answer('POST', '/lobbies/', table, status: 201);
    setup.sitAt(table, 'Bob');
    await _press(tester, setup, BannerCopy.tryAgain);
    await setup.settle(tester);
    expect(_namesAsked(setup), ['Bob']);
    expect(setup.count('POST', '/lobbies/'), 3);
    expect(find.byType(JoinView), findsNothing, reason: 'at the table');
    await setup.close(tester);
  });
}
