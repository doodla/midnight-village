import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/said.dart';
import '../../../helpers/shell_setup.dart';
import '../../../helpers/table_setup.dart';

// A phone that says itself it is on no network: a tap that fails is "Not
// sent." at once, and still goes by itself when the line is back. One that
// believes it is online may be wrong: there the tap stays busy meanwhile.

const _signsOnly = HealTiming(
  firstRetry: Duration(hours: 1),
  maxRetry: Duration(hours: 1),
);
const _moment = Duration(milliseconds: 50);

/// One of the three taps, on its screen: what the test needs of either setup.
typedef _Tap = ({
  MockHttpClient http,
  String path,
  Finder control,
  void Function(bool none) noNetwork,
  void Function() networkBack,
  Future<void> Function() close,
});

Future<_Tap> _table(WidgetTester tester, {required bool start}) async {
  final s = await TableSetup.pump(
    tester,
    lobby: v2Lobby('detail_auto_deck_5'),
    viewer: start ? 'Ana' : 'Ben',
    healTiming: _signsOnly,
  );
  s.http.answer(
    'POST',
    '/lobbies/${s.code}/leave/',
    ContractSamples.map('http/lobby/left'),
  );
  s.http.answer(
    'POST',
    '/onuw/lobbies/${s.code}/start/',
    ContractSamples.map('http/game/started_with_look'),
    status: 201,
  );
  s.answerGame(recordedMe('me_look_stage'));
  if (!start) {
    await tester.ensureVisible(find.text(CommonCopy.leave).last);
    await tester.pump();
  }
  return (
    http: s.http,
    path: start
        ? '/onuw/lobbies/${s.code}/start/'
        : '/lobbies/${s.code}/leave/',
    control: start
        ? find.byType(PrimaryButton).last
        : find.text(CommonCopy.leave).last,
    noNetwork: (bool none) => s.noNetwork = none,
    networkBack: s.networkBack,
    close: () => s.close(tester),
  );
}

Future<_Tap> _board(WidgetTester tester, {required bool again}) async {
  final results = recordedResults('results');
  final s = await ShellSetup.pump(
    tester,
    resultsMeFor(results, viewer: again ? 'Ana' : 'Ben', host: 'Ana'),
    learned: Cue.values.toSet(),
    healTiming: _signsOnly,
    timesOut: true,
    before: (s) => s.answerResults(results),
  );
  await s.settle(tester);
  final code = s.me['lobby_code'] as String;
  s.http
    ..answer('POST', '/lobbies/$code/play-again/', s.playedAgain())
    ..answer(
      'POST',
      '/lobbies/$code/leave/',
      ContractSamples.map('http/lobby/left'),
    );
  return (
    http: s.http,
    path: '/lobbies/$code/${again ? 'play-again' : 'leave'}/',
    control: find.text(again ? EndCopy.playAgain : EndCopy.leave).first,
    noNetwork: (bool none) => s.noNetwork = none,
    networkBack: s.networkBack,
    close: () => s.close(tester),
  );
}

void main() {
  for (final (name, open) in [
    ('Leave on 02', (WidgetTester t) => _table(t, start: false)),
    ('Start on 02', (WidgetTester t) => _table(t, start: true)),
    ('Leave on the end board', (WidgetTester t) => _board(t, again: false)),
    ('Play again', (WidgetTester t) => _board(t, again: true)),
  ]) {
    for (final none in [true, false]) {
      testWidgets(
        none
            ? '$name with no network, the phone says so: "Not sent." at once, '
                  'and it goes by itself when the line is back'
            : '$name that fails on a phone that believes it is online: no '
                  'word yet, and it goes by itself',
        (tester) async {
          final tap = await open(tester);
          int sent() =>
              tap.http.requests.where((r) => r.path == tap.path).length;
          tap.noNetwork(none);
          final line = tap.http.hold(method: 'POST', path: tap.path);
          await pressLikeAFinger(tester, tap.control);
          await tester.pump();
          line.lose();
          await tester.pump(_moment);
          await tester.pump(_moment);
          expect(
            said(BannerCopy.notSent),
            none ? findsOneWidget : findsNothing,
          );
          expect(sent(), 1);

          tap.noNetwork(false);
          tap.http.stopHolding(method: 'POST', path: tap.path);
          tap.networkBack();
          await tester.pump(_moment);
          await tester.pump(_moment);
          expect(sent(), 2, reason: 'nobody tapped again');
          expect(said(BannerCopy.notSent), findsNothing);
          await tap.close();
        },
      );

      testWidgets(
        none
            ? '$name that hangs on a phone that says it has no network is '
                  '"Not sent." once in doubt'
            : '$name that hangs on a phone that believes it is online: no '
                  'word yet',
        (tester) async {
          final tap = await open(tester);
          tap.noNetwork(none);
          final line = tap.http.hold(method: 'POST', path: tap.path);
          await pressLikeAFinger(tester, tap.control);
          await tester.pump(const HealTiming().doubtAfter);
          await tester.pump(_moment);
          expect(
            said(BannerCopy.notSent),
            none ? findsOneWidget : findsNothing,
          );
          expect(line.length, 1);
          tap.http.stopHolding(method: 'POST', path: tap.path);
          line.releaseAll();
          await tap.close();
        },
      );
    }
  }
}
