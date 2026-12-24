import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/api_client.dart';
import 'package:midnight_village/core/api/auth_interceptor.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/core/storage/token_claims.dart';
import 'package:midnight_village/core/storage/user_storage.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/mock_http_client.dart';
import '../../helpers/one_browser.dart';

// Two tabs of one browser share one saved sign-in. A tab goes on as the player
// it shows, whoever signs in beside it, and never writes that player over
// somebody else's; a tab that opens follows the saved one, whole.

const _ann = 1;
const _bob = 2;
const _renew = '/auth/token/refresh/';
const _guest = '/auth/guest/';
const _seat = '/me/table/';

final _soon = DateTime.now().add(const Duration(hours: 1));
final _over = DateTime.now().subtract(const Duration(minutes: 5));

class _App {
  _App(OneBrowser browser) : _tab = browser.tab() {
    container = ProviderContainer(
      overrides: [
        tokenStorageProvider.overrideWithValue(_tab.tokens),
        userStorageProvider.overrideWithValue(UserStorage(storage: _tab)),
        apiClientProvider.overrideWithValue(ApiClient(dio: http.dio)),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(_tab.tokens.dispose);
    final server = http.dio.interceptors.last;
    _signedIn.interceptors
      ..add(
        AuthInterceptor(
          tokenStorage: _tab.tokens,
          unauthenticatedClient: ApiClient(dio: http.dio),
          onAuthFailure: () => container.invalidate(authProvider),
          retryFetch: (options) =>
              (Dio()..interceptors.add(server)).fetch(options),
        ),
      )
      ..add(server);
    http.answer('GET', _seat, null, offContract: true);
  }

  final Tab _tab;
  final http = MockHttpClient();
  final _signedIn = Dio();
  late final ProviderContainer container;

  Future<void> open() async {
    container.listen(authProvider, (_, _) {});
    await pumpEventQueue();
  }

  /// Who this tab shows.
  Object? get shows => switch (container.read(authProvider)) {
    AuthAuthenticated(:final user) => (user.id, user.displayName),
    final other => other,
  };

  /// Whose the tab's last request to [path] was.
  String? sentAs(String path) => tokenOwner(
    http.requests
        .lastWhere((r) => r.path == path)
        .headers['Authorization']
        .toString()
        .split(' ')
        .last,
  );

  Future<void> asksForItsSeat() async {
    await _signedIn.get<Object?>(_seat);
  }

  Future<void> takesTheName(int user, String name) async {
    http.answer(
      'POST',
      _guest,
      {
        'access': tokenOf(user, 'access', ends: _soon),
        'refresh': tokenOf(user, 'refresh'),
        'user': {'id': user, 'display_name': name},
      },
      status: 201,
      offContract: true,
    );
    await container
        .read(authProvider.notifier)
        .createGuest(Door.forTest(), displayName: name);
    await pumpEventQueue();
  }

  void renews(int user) => http.answer('POST', _renew, {
    'access': tokenOf(user, 'renewed', ends: _soon),
    'refresh': tokenOf(user, 'renewed refresh'),
  }, offContract: true);

  /// The server takes no token of [user]'s made before the renewal.
  void refusesTheOld(int user) => http.answerEach(
    method: 'GET',
    path: _seat,
    answer: (request) => http.answer(
      'GET',
      _seat,
      null,
      status:
          request.headers['Authorization'] ==
              'Bearer ${tokenOf(user, 'renewed', ends: _soon)}'
          ? 200
          : 401,
      offContract: true,
    ),
  );
}

/// Whose each part of what the browser holds is.
void _expectSaved(OneBrowser browser, int user, String name) {
  expect(
    {
      'access': tokenOwner(browser.saved['access_token'] ?? ''),
      'refresh': tokenOwner(browser.saved['refresh_token'] ?? ''),
      'user': browser.saved['user_id'],
      'name': browser.saved['display_name'],
    },
    {'access': '$user', 'refresh': '$user', 'user': '$user', 'name': name},
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'a new name in a second tab: the first goes on as its own player',
    () async {
      final browser = OneBrowser(OneBrowser.signIn(_ann, 'Ann', ends: _soon));
      final (a, b) = (_App(browser), _App(browser));
      await a.open();
      await b.open();

      await b.takesTheName(_bob, 'Bob');
      await a.asksForItsSeat();
      await b.asksForItsSeat();

      expect(a.shows, (_ann, 'Ann'));
      expect(a.sentAs(_seat), '$_ann');
      expect(b.shows, (_bob, 'Bob'));
      expect(b.sentAs(_seat), '$_bob');
      _expectSaved(browser, _bob, 'Bob');
    },
  );

  test('the first tab\'s hour ends after that: it is renewed as Ann, and the '
      'saved sign-in stays Bob\'s', () async {
    final browser = OneBrowser(OneBrowser.signIn(_ann, 'Ann', ends: _soon));
    final (a, b) = (_App(browser), _App(browser));
    await a.open();
    await b.open();
    await b.takesTheName(_bob, 'Bob');

    a
      ..renews(_ann)
      ..refusesTheOld(_ann);
    await a.asksForItsSeat();

    expect(a.sentAs(_seat), '$_ann');
    expect(a.shows, (_ann, 'Ann'));
    _expectSaved(browser, _bob, 'Bob');
  });

  test('a tab opening on an ended sign-in, renewed only after another took a '
      'new name: the saved one stays Bob\'s, whole', () async {
    final browser = OneBrowser(OneBrowser.signIn(_ann, 'Ann', ends: _soon));
    final b = _App(browser);
    await b.open();
    browser.saved['access_token'] = tokenOf(_ann, 'access', ends: _over);
    final a = _App(browser)..renews(_ann);
    final renewal = a.http.hold(method: 'POST', path: _renew);
    await a.open();
    expect(renewal.length, 1);

    await b.takesTheName(_bob, 'Bob');
    renewal.releaseAll();
    await pumpEventQueue();
    await a.asksForItsSeat();

    _expectSaved(browser, _bob, 'Bob');
    expect('${(a.shows as (int, String)).$1}', a.sentAs(_seat));
  });

  test('refused for good while another is saved: the tab follows the saved '
      'one, whole, and takes nothing of it away', () async {
    final browser = OneBrowser(OneBrowser.signIn(_ann, 'Ann', ends: _soon));
    final (a, b) = (_App(browser), _App(browser));
    await a.open();
    await b.open();
    await b.takesTheName(_bob, 'Bob');

    a.refusesTheOld(_ann);
    a.http.answer('POST', _renew, null, status: 401, offContract: true);
    await expectLater(a.asksForItsSeat(), throwsA(isA<DioException>()));
    await pumpEventQueue();

    _expectSaved(browser, _bob, 'Bob');
    expect(a.shows, (_bob, 'Bob'));
  });

  test('opened between the two halves of another tab\'s new sign-in: it waits '
      'for the whole of it', () async {
    final browser = OneBrowser({
      ...OneBrowser.signIn(_bob, 'Bob', ends: _soon),
      'user_id': '$_ann',
      'display_name': 'Ann',
    });
    final a = _App(browser);
    a.container.listen(authProvider, (_, _) {});
    await pumpEventQueue();
    browser.saved.addAll({'user_id': '$_bob', 'display_name': 'Bob'});
    await Future<void>.delayed(const Duration(milliseconds: 500));

    expect(a.shows, (_bob, 'Bob'));
  });

  test(
    'the same player in both tabs: one\'s renewal is the other\'s',
    () async {
      final browser = OneBrowser(OneBrowser.signIn(_ann, 'Ann', ends: _soon));
      final (a, b) = (_App(browser), _App(browser));
      await a.open();
      await b.open();
      a
        ..renews(_ann)
        ..refusesTheOld(_ann);
      await a.asksForItsSeat();
      await pumpEventQueue();

      expect(b._tab.tokens.held?.access, tokenOf(_ann, 'renewed', ends: _soon));
      _expectSaved(browser, _ann, 'Ann');
    },
  );
}
