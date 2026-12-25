import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/api_client.dart';
import 'package:midnight_village/core/api/auth_interceptor.dart';
import 'package:midnight_village/core/api/in_this_task.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/core/storage/token_claims.dart';
import 'package:midnight_village/core/storage/user_storage.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:mocktail/mocktail.dart';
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

  Future<void> asksForItsSeat() =>
      inThisTask(() => _signedIn.get<Object?>(_seat));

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
    expect(tokenOwner(a._tab.tokens.held?.access ?? ''), '$_bob');
  });

  final bobs = OneBrowser.signIn(_bob, 'Bob', ends: _soon);
  final anns = OneBrowser.signIn(_ann, 'Ann', ends: _soon);
  for (final (written, there) in [
    ('both tokens over Ann\'s', {'user_id': '$_ann', 'display_name': 'Ann'}),
    ('both tokens, the browser\'s first', const <String, String>{}),
    ('one token over Ann\'s', {...anns}..remove('access_token')),
  ]) {
    test('opened when another tab has written $written: it waits for the whole '
        'sign-in', () async {
      final browser = OneBrowser({
        'access_token': bobs['access_token']!,
        if (!there.containsKey('refresh_token'))
          'refresh_token': bobs['refresh_token']!,
        ...there,
      });
      final a = _App(browser);
      await a.open();
      browser.saved.addAll(bobs);
      await Future<void>.delayed(const Duration(milliseconds: 500));

      expect(a.shows, (_bob, 'Bob'));
      expect(tokenOwner(a._tab.tokens.held!.access!), '$_bob');
    });
  }

  test('opened between another tab\'s writes of the player: never the new one '
      'under the old name', () async {
    final browser = OneBrowser(anns);
    final (a, b) = (_App(browser), _App(browser));
    await b.open();
    final second = Completer<void>();
    var written = 0;
    for (final key in ['user_id', 'display_name']) {
      when(
        () => b._tab.write(
          key: key,
          value: any(named: 'value'),
        ),
      ).thenAnswer((i) async {
        if (++written == 2) await second.future;
        browser.saved[key] = i.namedArguments[#value] as String;
      });
    }
    final named = b.takesTheName(_bob, 'Bob');
    await pumpEventQueue();
    expect(written, 2);
    await a.open();
    second.complete();
    await named;
    await Future<void>.delayed(const Duration(milliseconds: 500));

    expect(a.shows, (_bob, 'Bob'));
  });

  test('another tab writes the player between this one\'s two reads of '
      'it', () async {
    final browser = OneBrowser({
      ...bobs,
      'user_id': '$_ann',
      'display_name': 'Ann',
    });
    final a = _App(browser);
    for (final key in ['user_id', 'display_name']) {
      when(() => a._tab.read(key: key)).thenAnswer((_) async {
        final read = browser.saved[key];
        browser.saved.addAll(bobs);
        return read;
      });
    }
    await a.open();
    await Future<void>.delayed(const Duration(milliseconds: 500));

    expect(a.shows, (_bob, 'Bob'));
  });

  test('a save that stopped halfway for good: the tab is the player it can '
      'renew', () async {
    final browser = OneBrowser({
      ...anns,
      'access_token': tokenOf(_bob, 'access', ends: _soon),
    });
    final a = _App(browser)..renews(_ann);
    await a.open();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await a.asksForItsSeat();

    expect(a.shows, (_ann, 'Ann'));
    expect(a.sentAs(_seat), '$_ann');
    _expectSaved(browser, _ann, 'Ann');
  });

  for (final (half, written, kept) in [
    ('one token written', ['access_token'], false),
    ('both tokens written', ['access_token', 'refresh_token'], false),
    (
      'both written, on a browser that keeps all as it is',
      ['access_token', 'refresh_token'],
      true,
    ),
  ]) {
    test('a save that stopped halfway ($half), its sign-in refused: asked '
        'once, then signed out', () async {
      final ended = OneBrowser.signIn(_bob, 'Bob', ends: _over);
      final browser = OneBrowser({
        ...anns,
        for (final key in written) key: ended[key]!,
      });
      final before = {...browser.saved};
      final a = _App(browser);
      a.http.answer('POST', _renew, null, status: 401, offContract: true);
      if (kept) {
        when(
          () => a._tab.write(
            key: any(named: 'key'),
            value: any(named: 'value'),
          ),
        ).thenAnswer((_) async {});
        when(
          () => a._tab.delete(key: any(named: 'key')),
        ).thenAnswer((_) async {});
      }
      await a.open();
      await Future<void>.delayed(const Duration(milliseconds: 1500));

      expect(a.http.requests.where((r) => r.path == _renew), hasLength(1));
      expect(a.shows, isA<AuthUnauthenticated>());
      expect(browser.saved, kept ? before : isEmpty);
    });
  }

  for (final key in ['access_token', 'user_id']) {
    test('a saved $key that cannot be read: the player takes a name '
        'again', () async {
      final browser = OneBrowser(anns);
      final a = _App(browser);
      var broken = true;
      when(() => a._tab.read(key: key)).thenAnswer((_) async {
        if (broken) throw StateError('cannot be decrypted');
        return browser.saved[key];
      });
      when(() => a._tab.delete(key: key)).thenAnswer((_) async {
        broken = false;
        browser.saved.remove(key);
      });
      await a.open();
      expect(a.shows, isA<AuthUnauthenticated>());

      await a.takesTheName(_bob, 'Bob');

      expect(a.shows, (_bob, 'Bob'));
      _expectSaved(browser, _bob, 'Bob');
    });
  }

  test('asked again who it is while another is saved: the tab follows the '
      'saved one', () async {
    final browser = OneBrowser(anns);
    final (a, b) = (_App(browser), _App(browser));
    await a.open();
    await b.open();
    await b.takesTheName(_bob, 'Bob');
    a.container.invalidate(authProvider);
    await Future<void>.delayed(const Duration(milliseconds: 500));

    expect(a.shows, (_bob, 'Bob'));
    _expectSaved(browser, _bob, 'Bob');
  });

  test('opening on an ended sign-in, refused only after another took a new '
      'name: the tab follows the saved one, whole', () async {
    final browser = OneBrowser(anns);
    final b = _App(browser);
    await b.open();
    browser.saved['access_token'] = tokenOf(_ann, 'access', ends: _over);
    final a = _App(browser);
    a.http.answer('POST', _renew, null, status: 401, offContract: true);
    final refusal = a.http.hold(method: 'POST', path: _renew);
    await a.open();
    await b.takesTheName(_bob, 'Bob');
    refusal.releaseAll();
    await pumpEventQueue();

    expect(a.shows, (_bob, 'Bob'));
    _expectSaved(browser, _bob, 'Bob');
  });

  for (final status in [200, 401]) {
    test('a try at start answered $status after a new name: the new name '
        'stays', () async {
      final browser = OneBrowser(OneBrowser.signIn(_ann, 'Ann', ends: _over));
      final a = _App(browser)..renews(_ann);
      if (status == 401) {
        a.http.answer('POST', _renew, null, status: 401, offContract: true);
      }
      final first = a.http.hold(method: 'POST', path: _renew);
      await a.open();
      expect(first.length, 1);
      a.http.stopHolding(method: 'POST', path: _renew);
      a.renews(_ann);
      a.container.invalidate(authProvider);
      await pumpEventQueue();
      expect(a.shows, (_ann, 'Ann'));

      await a.takesTheName(_bob, 'Bob');
      first.releaseAll();
      await pumpEventQueue();
      await a.asksForItsSeat();

      expect(a.shows, (_bob, 'Bob'));
      expect(a.sentAs(_seat), '$_bob');
      _expectSaved(browser, _bob, 'Bob');
    });
  }

  for (final full in [true, false]) {
    test('a save that stopped halfway, on a browser whose storage '
        '${full ? 'is full' : 'hangs'}: the sign-in stays', () async {
      final browser = OneBrowser({
        ...bobs,
        'user_id': '$_ann',
        'display_name': 'Ann',
      });
      final before = {...browser.saved};
      final a = _App(browser);
      when(
        () => a._tab.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenAnswer(
        (_) => full ? throw StateError('full') : Completer<void>().future,
      );
      await a.open();
      await Future<void>.delayed(const Duration(milliseconds: 500));

      expect(a.shows, (_bob, 'Ann'));
      expect(browser.saved, before);
    });
  }

  test('a save that stopped after the tokens: whose account it is is put '
      'right', () async {
    final browser = OneBrowser({
      ...bobs,
      'user_id': '$_ann',
      'display_name': 'Ann',
    });
    await _App(browser).open();
    await Future<void>.delayed(const Duration(milliseconds: 500));

    _expectSaved(browser, _bob, 'Ann');
  });

  test('a renewal whose save hangs for good: neither the tap it was for nor a '
      'new name waits for it', () async {
    final browser = OneBrowser(anns);
    final a = _App(browser)
      ..renews(_ann)
      ..refusesTheOld(_ann);
    await a.open();
    when(
      () => a._tab.write(
        key: any(named: 'key'),
        value: any(named: 'value'),
      ),
    ).thenAnswer((i) async {
      final value = i.namedArguments[#value] as String;
      if (tokenOwner(value) == '$_ann') await Completer<void>().future;
      browser.saved[i.namedArguments[#key] as String] = value;
    });

    var answered = false;
    unawaited(a.asksForItsSeat().then((_) => answered = true));
    await pumpEventQueue();
    expect(answered, isTrue);
    unawaited(a.takesTheName(_bob, 'Bob'));
    await pumpEventQueue();

    expect(a.shows, (_bob, 'Bob'));
    _expectSaved(browser, _bob, 'Bob');
  });

  test('refused for good while another is saved: what the old screen sends '
      'before that one is shown is never sent as them', () async {
    final browser = OneBrowser(anns);
    final (a, b) = (_App(browser), _App(browser));
    await a.open();
    await b.open();
    await b.takesTheName(_bob, 'Bob');
    a.refusesTheOld(_ann);
    a.http.answer('POST', _renew, null, status: 401, offContract: true);
    final looking = Completer<void>();
    when(() => a._tab.read(key: 'user_id')).thenAnswer((_) async {
      await looking.future;
      return browser.saved['user_id'];
    });
    Future<void> asks() =>
        a.asksForItsSeat().then<void>((_) {}, onError: (_) {});

    await asks();
    final late = a.http.hold(method: 'GET', path: _seat);
    final asked = asks();
    await pumpEventQueue();
    expect(late.length, 1);
    looking.complete();
    await pumpEventQueue();
    expect(a.shows, (_bob, 'Bob'));
    a.http.stopHolding(method: 'GET', path: _seat);
    late.releaseAll();
    await asked;
    await pumpEventQueue();

    final seats = a.http.requests.where((r) => r.path == _seat);
    expect(seats.map((r) => tokenOwner('${r.headers['Authorization']}')), [
      '$_ann',
      null,
    ]);
    expect(a.shows, (_bob, 'Bob'));
    _expectSaved(browser, _bob, 'Bob');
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
