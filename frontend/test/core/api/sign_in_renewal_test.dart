import 'dart:async';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/api_client.dart';
import 'package:midnight_village/core/api/auth_interceptor.dart';
import 'package:midnight_village/core/api/authenticated_client.dart';
import 'package:midnight_village/core/api/sign_in_renewal.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/core/sleep/table_sleep_provider.dart';
import 'package:midnight_village/core/storage/token_claims.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/core/websocket/reopen_on_network_return.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';

import '../../helpers/mock_http_client.dart';
import '../../helpers/one_browser.dart';

// The hour's sign-in is renewed before it ends, while nobody waits for it, once;
// and requests refused together share one answer.

const _renew = '/auth/token/refresh/';
const _ann = 1;

/// The app's own signed-in client, on a phone whose clock and wakings the test
/// holds. What it asks the server for is not the point here (flutter_test
/// refuses it all): only when it renews.
class _Phone {
  _Phone(this.tester, {Duration left = const Duration(hours: 1)})
    : _started = DateTime.now() {
    browser = OneBrowser(OneBrowser.signIn(_ann, 'Ann', ends: now.add(left)));
    tokens = browser.tab().tokens;
    container = ProviderContainer(
      overrides: [
        tokenStorageProvider.overrideWithValue(tokens),
        apiClientProvider.overrideWithValue(ApiClient(dio: http.dio)),
        clockProvider.overrideWithValue(() => now),
        networkReturnsProvider.overrideWithValue(network.stream),
      ],
    );
    addTearDown(() => unawaited(network.close()));
    renewsFor(const Duration(hours: 1));
  }

  final WidgetTester tester;
  final DateTime _started;
  final http = MockHttpClient();
  final network = StreamController<void>.broadcast();
  late final OneBrowser browser;
  late final TokenStorage tokens;
  late final ProviderContainer container;
  var _slept = Duration.zero;
  var _awake = Duration.zero;

  DateTime get now => _started.add(_slept + _awake);
  int get renewals => http.requests.where((r) => r.path == _renew).length;

  void renewsFor(Duration life) => http.answerEach(
    method: 'POST',
    path: _renew,
    answer: (_) => http.answer('POST', _renew, {
      'access': tokenOf(_ann, 'renewed', ends: now.add(life)),
      'refresh': tokenOf(_ann, 'renewed refresh'),
    }, offContract: true),
  );

  /// Whether the server would take a request signed now.
  bool get signsWell => accessTokenExpiry(tokens.held!.access!)!.isAfter(now);

  void refuses(int status) => http.answerEach(
    method: 'POST',
    path: _renew,
    answer: (_) =>
        http.answer('POST', _renew, null, status: status, offContract: true),
  );

  Future<void> asks() async {
    unawaited(
      container
          .read(authenticatedClientProvider)
          .get<Object?>('/me/table/')
          .then<void>((_) {}, onError: (_) {}),
    );
    await tester.pump(const Duration(milliseconds: 10));
  }

  Future<void> plays(int minutes) async {
    for (var i = 0; i < minutes; i++) {
      _awake += const Duration(minutes: 1);
      await tester.pump(const Duration(minutes: 1));
    }
  }

  /// Asleep, no timer runs; then the player picks it up.
  Future<void> sleeps(Duration time) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    _slept += time;
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
  }

  Future<void> close() async {
    container.dispose();
    unawaited(tokens.dispose());
    await tester.pump(const Duration(seconds: 20));
  }
}

DioException _refused(RequestOptions o) => DioException.badResponse(
  statusCode: 401,
  requestOptions: o,
  response: Response<Object?>(requestOptions: o, statusCode: 401),
);

void main() {
  testWidgets('renewed once, in quiet, before the hour ends', (tester) async {
    final phone = _Phone(tester);
    await phone.asks();
    await phone.plays(45);
    expect(phone.renewals, 0);
    await phone.plays(14);
    expect(phone.renewals, 1);
    expect(phone.tokens.held?.refresh, tokenOf(_ann, 'renewed refresh'));
    await phone.close();
  });

  testWidgets('a tab nobody uses for five hours renews once, then is silent, '
      'its network coming and going too', (tester) async {
    final phone = _Phone(tester);
    await phone.asks();
    await phone.plays(55);
    phone.network.add(null);
    await phone.plays(245);
    expect(phone.renewals, 1);
    await phone.close();
  });

  testWidgets('at a table that sleeps nothing is renewed until it wakes', (
    tester,
  ) async {
    final phone = _Phone(tester);
    await phone.asks();
    final sleep = phone.container.read(tableSleepProvider)..saidByLine();
    phone.network.add(null);
    await phone.plays(300);
    expect(phone.renewals, 0);
    sleep.wake();
    await tester.pump(const Duration(seconds: 1));
    expect(phone.renewals, 1);
    await phone.close();
  });

  testWidgets('a tab nobody uses does not renew what another tab renewed', (
    tester,
  ) async {
    final phone = _Phone(tester);
    await phone.asks();
    await phone.plays(45);
    final renewed = tokenOf(
      _ann,
      'by the other',
      ends: phone.now.add(const Duration(hours: 1)),
    );
    await phone.browser.tab().tokens.saveTokens(
      accessToken: renewed,
      refreshToken: tokenOf(_ann, 'refresh by the other'),
    );
    await phone.plays(1);
    expect(phone.tokens.held?.access, renewed);
    await phone.plays(300);
    expect(phone.renewals, 0);
    await phone.close();
  });

  for (final apart in [7, 49, 59]) {
    testWidgets('a tab used every $apart minutes for five hours never signs '
        'with a token that has ended', (tester) async {
      final phone = _Phone(tester);
      await phone.asks();
      for (var at = apart; at <= 300; at += apart) {
        await phone.plays(apart);
        expect(phone.signsWell, isTrue, reason: 'after $at minutes');
        await phone.asks();
      }
      await phone.close();
    });
  }

  testWidgets('asleep past the end: renewed as the phone wakes', (
    tester,
  ) async {
    final phone = _Phone(tester);
    await phone.asks();
    await phone.sleeps(const Duration(hours: 2));
    expect(phone.renewals, 1);
    await phone.sleeps(const Duration(minutes: 1));
    expect(phone.renewals, 1, reason: 'the new one has an hour');
    await phone.close();
  });

  testWidgets('no network: nothing is said or changed, and it is renewed when '
      'the network returns', (tester) async {
    final phone = _Phone(tester)..refuses(503);
    await phone.asks();
    final before = {...phone.browser.saved};
    await phone.plays(75);
    final tried = phone.renewals;
    expect(tried, inInclusiveRange(2, 11));
    expect(phone.browser.saved, before);
    expect(tester.takeException(), isNull);

    phone.renewsFor(const Duration(hours: 1));
    phone.network.add(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(phone.renewals, tried + 1);
    expect(phone.tokens.held?.refresh, tokenOf(_ann, 'renewed refresh'));
    await phone.close();
  });

  testWidgets('refused in the background: nothing is signed out, and it is not '
      'asked again', (tester) async {
    final phone = _Phone(tester)..refuses(401);
    await phone.asks();
    final before = {...phone.browser.saved};
    await phone.plays(59);
    phone.network.add(null);
    await tester.pump(const Duration(milliseconds: 10));
    expect(phone.renewals, 1);
    expect(phone.browser.saved, before);
    await phone.close();
  });

  testWidgets('a phone whose clock is hours ahead does not renew on and on', (
    tester,
  ) async {
    final phone = _Phone(tester, left: const Duration(hours: -3))
      ..renewsFor(const Duration(hours: -3));
    await phone.asks();
    await phone.plays(5);
    expect(phone.renewals, 1);
    await phone.close();
  });

  for (final (line, dead, trips, waited) in [
    ('on its way', false, 1, const Duration(milliseconds: 300)),
    ('on a dead line', true, 2, const Duration(seconds: 2)),
  ]) {
    test('a request refused while the renewal ahead is $line', () {
      fakeAsync((async) {
        final started = DateTime.now();
        DateTime now() => started.add(async.elapsed);
        final http = MockHttpClient()
          ..answer('POST', _renew, {
            'access': tokenOf(_ann, 'renewed'),
            'refresh': tokenOf(_ann, 'renewed refresh'),
          }, offContract: true);
        final tokens = OneBrowser(
          OneBrowser.signIn(
            _ann,
            'Ann',
            ends: started.add(const Duration(minutes: 5)),
          ),
        ).tab().tokens;
        final renewal = SignInRenewal(
          tokenStorage: tokens,
          client: ApiClient(dio: http.dio),
          now: now,
        );
        unawaited(tokens.accessToken);
        async.flushMicrotasks();
        final ahead = http.hold(method: 'POST', path: _renew);
        renewal.look();
        async.elapse(const Duration(milliseconds: 10));
        http.stopHolding(method: 'POST', path: _renew);
        expect(ahead.length, 1);

        final asked = async.elapsed;
        Duration? renewed;
        unawaited(
          renewal
              .forRequest(tokenOf(_ann, 'refresh'))
              .then((_) => renewed = async.elapsed - asked),
        );
        async.elapse(const Duration(milliseconds: 300));
        if (!dead) ahead.release();
        async.elapse(const Duration(seconds: 5));

        expect(http.requests, hasLength(trips));
        expect(renewed, waited);
        renewal.dispose();
        unawaited(tokens.dispose());
      });
    });
  }

  group('requests refused together', () {
    late MockHttpClient http;
    late AuthenticatedClient client;
    late TokenStorage tokens;
    late int signedOut;
    late Future<Response<dynamic>> Function(RequestOptions) again;

    setUp(() {
      http = MockHttpClient();
      tokens = OneBrowser(OneBrowser.signIn(_ann, 'Ann')).tab().tokens;
      signedOut = 0;
      again = (o) async => throw _refused(o);
      final server = http.dio.interceptors.last;
      final app = Dio();
      client = AuthenticatedClient(
        baseUrl: '',
        dio: app,
        interceptor: AuthInterceptor(
          tokenStorage: tokens,
          unauthenticatedClient: ApiClient(dio: http.dio),
          onAuthFailure: () => signedOut++,
          retryFetch: (o) => again(o),
        ),
      );
      app.interceptors.add(server);
      for (var i = 0; i < 5; i++) {
        http.answer('GET', '/read/$i', null, status: 401, offContract: true);
      }
    });
    tearDown(() => tokens.dispose());

    int renewals() => http.requests.where((r) => r.path == _renew).length;

    Future<List<DioException>> five() => Future.wait([
      for (var i = 0; i < 5; i++)
        client
            .get<Object?>('/read/$i')
            .then<DioException>(
              (_) => fail('answered'),
              onError: (Object e) => e as DioException,
            ),
    ]);

    test('the renewal fails: one try is the answer for all five, and a request '
        'made after it tries again', () async {
      http.answer('POST', _renew, null, status: 503, offContract: true);
      final told = await five();
      expect(told.map((e) => e.response), everyElement(isNull));
      expect(renewals(), 1);
      expect(signedOut, 0);

      await five();
      expect(renewals(), 2);
    });

    test('the renewal is refused: signed out once', () async {
      http.answer('POST', _renew, null, status: 401, offContract: true);
      final told = await five();
      expect(told.map((e) => e.response?.statusCode), everyElement(401));
      expect(renewals(), 1);
      expect(signedOut, 1);
    });

    test('a tap sent while the old renewal hangs makes its own', () async {
      http
        ..answer('POST', '/tap/', null, status: 401, offContract: true)
        ..answer('POST', _renew, {
          'access': tokenOf(_ann, 'renewed'),
          'refresh': tokenOf(_ann, 'renewed refresh'),
        }, offContract: true);
      again = (o) async => Response(requestOptions: o, statusCode: 200);
      final hanging = http.hold(method: 'POST', path: _renew);
      final read = expectLater(
        client.get<Object?>('/read/0'),
        throwsA(isA<DioException>()),
      );
      await pumpEventQueue();
      http.stopHolding(method: 'POST', path: _renew);

      final tap = client.post<Object?>(Door.forTest(), '/tap/');
      await pumpEventQueue();
      hanging.lose();

      await read;
      expect((await tap).statusCode, 200);
      expect(renewals(), 2);
    });

    test('a request sent while the refusal is on its way: signed out '
        'once', () async {
      http.answer('POST', _renew, null, status: 401, offContract: true);
      final refusal = http.hold(method: 'POST', path: _renew);
      final first = five();
      await pumpEventQueue();
      final late = five();
      await pumpEventQueue();
      refusal.releaseAll();
      await (first, late).wait;
      expect(renewals(), 1);
      expect(signedOut, 1);
    });
  });

  test('a tap after the renewal ahead makes one trip', () async {
    final http = MockHttpClient();
    final tokens = OneBrowser(OneBrowser.signIn(_ann, 'Ann')).tab().tokens;
    addTearDown(tokens.dispose);
    await tokens.saveTokens(
      accessToken: tokenOf(_ann, 'renewed'),
      refreshToken: tokenOf(_ann, 'renewed refresh'),
    );
    http.answer('POST', '/vote/', null, offContract: true);
    final app = Dio();
    final client = AuthenticatedClient(
      baseUrl: '',
      dio: app,
      interceptor: AuthInterceptor(
        tokenStorage: tokens,
        unauthenticatedClient: ApiClient(dio: http.dio),
        onAuthFailure: () => fail('signed out'),
      ),
    );
    app.interceptors.add(http.dio.interceptors.last);
    await client.post<Object?>(Door.forTest(), '/vote/');
    expect(http.requests, hasLength(1));
  });
}
