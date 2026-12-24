import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/api_client.dart';
import 'package:midnight_village/core/api/auth_interceptor.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/said.dart';
import '../../../helpers/shell_setup.dart';

// A tap as the hour's sign-in runs out: the app renews it and sends the tap
// again by itself. When the network fails on the way, the tap is "Not sent."
// with "Try again" as any other lost tap, never quietly gone.

const _refresh = '/auth/token/refresh/';

/// 09 with a name picked, on a phone whose sign-in the server no longer
/// takes: `POST /vote/` is a 401 until it is signed with the renewed token,
/// then [locked] answers it.
Future<ShellSetup> _atTheVote(
  WidgetTester tester, {
  required void Function(ShellSetup s) locked,
}) async {
  FlutterSecureStorage.setMockInitialValues({});
  final tokens = TokenStorage();
  await tokens.saveTokens(accessToken: 'old', refreshToken: 'r');
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_voting_picked'),
    learned: const {...Cue.values},
    before: (s) {
      final server = s.http.dio.interceptors.last;
      final plain = Dio()..interceptors.add(server);
      s.http.dio.interceptors.insert(
        0,
        AuthInterceptor(
          tokenStorage: tokens,
          unauthenticatedClient: ApiClient(dio: plain),
          onAuthFailure: () => fail('signed out'),
          retryFetch: plain.fetch,
        ),
      );
    },
  );
  await s.settle(tester);
  final vote = '/onuw/games/${s.gameId}/vote/';
  s.http.answerEach(
    method: 'POST',
    path: vote,
    answer: (request) => request.headers['Authorization'] == 'Bearer old'
        // The same body at every address; recorded at one.
        ? s.http.answer(
            'POST',
            vote,
            ContractSamples.map('http/auth/token_expired'),
            status: 401,
            offContract: true,
          )
        : locked(s),
  );
  return s;
}

void _renews(ShellSetup s) => s.http.answer(
  'POST',
  _refresh,
  ContractSamples.map('http/auth/token_refreshed'),
);

Future<void> _lock(WidgetTester tester, ShellSetup s) async {
  await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
  await s.settle(tester);
}

ButtonPhase _phase(WidgetTester tester) =>
    tester.widget<PrimaryButton>(find.byType(PrimaryButton).last).phase;

void _expectLost(WidgetTester tester) {
  expect(
    find.descendant(
      of: find.byType(PrimaryButton).last,
      matching: find.text(BannerCopy.tryAgain),
    ),
    findsOneWidget,
  );
  expect(_phase(tester), ButtonPhase.ready, reason: 'the server has no vote');
}

void main() {
  testWidgets('the renewal gets no answer: the button says "Try again", '
      'which renews the sign-in and locks the vote', (tester) async {
    final s = await _atTheVote(
      tester,
      locked: (s) => s.answerPost('/vote/', 'game/vote_locked'),
    );
    s.http.answer('POST', _refresh, 'Server Error', status: 503);
    await _lock(tester, s);
    await tester.pump(testHealTiming.lostAfter);
    await s.settle(tester);
    _expectLost(tester);

    _renews(s);
    await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
    await s.settle(tester);

    expect(find.text(BannerCopy.tryAgain), findsNothing);
    expect(_phase(tester), ButtonPhase.done, reason: 'locked');
    int votes() =>
        s.http.requests.where((r) => r.path.endsWith('/vote/')).length;
    final sent = s.http.requests.where((r) => r.path.endsWith('/vote/'));
    expect({for (final vote in sent) '${vote.data}'}, hasLength(1));
    final before = votes();
    await tester.pump(testHealTiming.maxRetry * 3);
    expect(votes(), before, reason: 'taken: never sent again');
    await s.close(tester);
  });

  testWidgets('renewed, but the vote sent again gets no answer: "Try '
      'again"', (tester) async {
    final s = await _atTheVote(tester, locked: (s) => s.failPost('/vote/'));
    _renews(s);
    await _lock(tester, s);
    _expectLost(tester);
    await s.close(tester);
  });

  testWidgets('renewed, and the vote sent again comes too late (409): the '
      'game is read again', (tester) async {
    final s = await _atTheVote(
      tester,
      locked: (s) =>
          s.answerPost('/vote/', 'game/vote_after_reveal', status: 409),
    );
    _renews(s);
    final read = s.meFetches;
    await _lock(tester, s);
    expect(s.meFetches, greaterThan(read));
    expect(said(BannerCopy.notSent), findsNothing);
    expect(find.text(BannerCopy.tryAgain), findsNothing);
    await s.close(tester);
  });
}
