import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/shell_picks.dart';
import '../../../helpers/shell_setup.dart';

// A card tapped while the line is down, on the whole screen: its tick stays,
// and it goes to the server the moment the line is back.

/// The Robber's turn with a minute left, and the line then cut.
Future<(ShellSetup, Map<String, dynamic>)> _cut(WidgetTester tester) async {
  final me = recordedMe('me_choose_prompt_robber');
  final s = await ShellSetup.pump(
    tester,
    me,
    learned: Cue.values.toSet(),
    clock: DateTime.parse(
      me['deadline'] as String,
    ).subtract(const Duration(minutes: 1)),
    before: (s) => serverHas(s, me, const []),
  );
  await s.settle(tester);
  s
    ..noNetwork = true
    ..socket(connected: false)
    ..failMe()
    ..http.answer('POST', picksPath(s), 'Server Error', status: 503);
  await tester.pump(const Duration(milliseconds: 500));
  return (s, me);
}

void _back(ShellSetup s) => s
  ..noNetwork = false
  ..networkBack()
  ..socket(connected: true);

Future<void> _seconds(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds * 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester tester, String name) => pressLikeAFinger(
  tester,
  find.ancestor(of: find.text(name), matching: find.byType(FaceDownCard)),
);

List<String?> _ticked(WidgetTester tester) => [
  for (final card in tester.widgetList<FaceDownCard>(find.byType(FaceDownCard)))
    if (card.selected) card.semanticLabel,
];

List<Object?> _sentLast(ShellSetup s) =>
    (s.http.picks.last.data as Map)['picks'] as List;

void main() {
  for (final (what, taps, ticked) in [
    ('a card tapped', ['Ana'], ['Ana']),
    ('another tapped after it', ['Ana', 'Cleo'], ['Cleo']),
    ('a card put back', ['Ana', 'Ana'], <String>[]),
  ]) {
    testWidgets('the line is down, $what: it stands as it is, and goes to the '
        'server as the line is back', (tester) async {
      final (s, me) = await _cut(tester);
      for (final name in taps) {
        await _tap(tester, name);
        await _seconds(tester, 1);
      }
      expect(_ticked(tester), ticked);
      await _seconds(tester, 3);
      expect(_ticked(tester), ticked);
      final whileDown = s.http.picks.length;
      takesPicks(s, me);
      _back(s);
      await _seconds(tester, 5);
      expect(_ticked(tester), ticked);
      expect(s.http.picks.length, greaterThan(whileDown));
      expect(_sentLast(s), hasLength(ticked.length));
      await s.close(tester);
    });
  }

  testWidgets('the server refuses the card: its tick goes', (tester) async {
    final (s, _) = await _cut(tester);
    await _tap(tester, 'Ana');
    await _seconds(tester, 3);
    expect(_ticked(tester), ['Ana']);
    s.answerMe(recordedMe('me_choose_prompt_robber'));
    s.http.answer(
      'POST',
      picksPath(s),
      {'code': 'wrong_stage', 'detail': 'Too late.'},
      status: 409,
      offContract: true,
    );
    _back(s);
    await _seconds(tester, 5);
    expect(_ticked(tester), isEmpty);
    await s.close(tester);
  });

  testWidgets('the night ended meanwhile: the talk is there, and the card is '
      'sent no more', (tester) async {
    final (s, me) = await _cut(tester);
    await _tap(tester, 'Ana');
    await _seconds(tester, 3);
    final talk = talkAfter(
      me,
      ContractSamples.map('http/game/me_discussion_choose_robber'),
    );
    s
      ..answerPost('/night-results/seen/', 'game/night_results_seen')
      ..answerMe(talk);
    final sent = s.http.picks.length;
    _back(s);
    s.ws.addServerEvent(GameEvents.ownView(talk));
    await _seconds(tester, 5);
    expect(find.byType(NightBoard), findsNothing);
    expect(find.byType(TalkScreen), findsOneWidget);
    expect(s.http.picks.length, lessThanOrEqualTo(sent + 1));
    await s.close(tester);
  });
}
