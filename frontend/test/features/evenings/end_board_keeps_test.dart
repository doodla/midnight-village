import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/storage/device_preferences.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/contract/contract_samples.dart';
import '../../helpers/finger.dart';
import '../../helpers/mock_http_client.dart';
import '../../helpers/outcome_samples.dart';
import '../../helpers/shell_setup.dart';

// The end board through the real shell, and what the phone keeps of it: the
// finished game, once it stands on the board, and nothing while it is played.
// A phone that cannot store, or whose storage was cleared while its sign-in
// lives, plays on.

Future<List<String>> _kept() async => [
  ...(await DevicePreferences().readStrings('mv.kept.')).keys,
];

Future<ShellSetup> _atTheEnd(
  WidgetTester tester, {
  DevicePreferences? preferences,
}) async {
  final results = ContractSamples.map('http/game/results_five');
  final s = await ShellSetup.pump(
    tester,
    resultsMeFor(results, viewer: 'Ben', host: 'Ana'),
    preferences: preferences,
    before: (s) => s.answerResults(results),
  );
  await s.settle(tester);
  expect(find.byType(EndBoardView), findsOneWidget);
  return s;
}

/// The guest's mark goes out and shows: the board still works.
Future<void> _playsOn(WidgetTester tester, ShellSetup s) async {
  final path = '/lobbies/${s.me['lobby_code']}/again/';
  s.http.answer('POST', path, ContractSamples.map('http/lobby/again'));
  await pressLikeAFinger(tester, find.text(EndCopy.playAgain).first);
  await s.settle(tester);
  expect(s.http.requests.where((r) => r.path == path), hasLength(1));
}

void main() {
  testWidgets('a game still played leaves nothing on the phone', (
    tester,
  ) async {
    final s = await ShellSetup.pump(tester, recordedMe('me_voting_locked'));
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.vote);
    expect(await _kept(), isEmpty);
    await s.close(tester);
  });

  testWidgets('its end board is kept, once', (tester) async {
    final s = await _atTheEnd(tester);
    expect(await _kept(), ['mv.kept.v1.${s.gameId}']);
    s.resume();
    await s.settle(tester);
    expect(await _kept(), hasLength(1));
    await s.close(tester);
  });

  testWidgets('a phone that refuses to store shows the board and plays '
      'on', (tester) async {
    final s = await _atTheEnd(
      tester,
      preferences: DevicePreferences(open: () => throw StateError('full')),
    );
    await _playsOn(tester, s);
    expect(await _kept(), isEmpty);
    await s.close(tester);
  });

  testWidgets('the browser cleared what the phone kept while its sign-in '
      'lives: it plays on, and remembers from here', (tester) async {
    final s = await _atTheEnd(tester);
    await (await SharedPreferences.getInstance()).clear();
    await _playsOn(tester, s);
    expect(await _kept(), isEmpty);
    await s.close(tester);

    final next = await _atTheEnd(tester);
    expect(await _kept(), hasLength(1));
    await next.close(tester);
  });
}
