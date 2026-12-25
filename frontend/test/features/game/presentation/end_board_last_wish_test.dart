import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/death_mark.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/end/end_foot.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/said.dart';
import '../../../helpers/shell_setup.dart';

// A guest in What happened as the host plays again: their last wish decides.
// "Play again" goes to the table with the host; taken back, or Leave since, it
// does not, whether that request was answered or lost, before or after the news.

const _signsOnly = HealTiming(
  firstRetry: Duration(hours: 1),
  maxRetry: Duration(hours: 1),
  tablePoll: Duration(hours: 1),
);

enum _Tap { mark, takeBack, leave }

enum _News { beforeAnswer, afterAnswer }

typedef _Order = ({_Tap last, bool lost, _News news, AppScreen shows});

const _orders = <_Order>[
  (last: .mark, lost: false, news: .beforeAnswer, shows: .table),
  (last: .mark, lost: false, news: .afterAnswer, shows: .table),
  (last: .mark, lost: true, news: .beforeAnswer, shows: .table),
  // Told lost, and the server is without the mark.
  (last: .mark, lost: true, news: .afterAnswer, shows: .end),
  // Too late to take back (409): as a tap after the news.
  (last: .takeBack, lost: false, news: .beforeAnswer, shows: .table),
  (last: .takeBack, lost: false, news: .afterAnswer, shows: .end),
  (last: .takeBack, lost: true, news: .beforeAnswer, shows: .end),
  (last: .takeBack, lost: true, news: .afterAnswer, shows: .end),
  // A Leave answered before the news has left already.
  (last: .leave, lost: false, news: .beforeAnswer, shows: .join),
  (last: .leave, lost: true, news: .beforeAnswer, shows: .end),
  (last: .leave, lost: true, news: .afterAnswer, shows: .end),
];

String _code(ShellSetup s) => s.me['lobby_code'] as String;
String _again(ShellSetup s) => '/lobbies/${_code(s)}/again/';
String _leave(ShellSetup s) => '/lobbies/${_code(s)}/leave/';

int _leaves(ShellSetup s) => s.http.requests
    .where((r) => r.method == 'POST' && r.path == _leave(s))
    .length;

/// Ben, a guest (Ana hosts), in What happened.
Future<ShellSetup> _inStory(WidgetTester tester) async {
  final results = recordedResults('results');
  final s = await ShellSetup.pump(
    tester,
    resultsMeFor(results, viewer: 'Ben', host: 'Ana'),
    learned: Cue.values.toSet(),
    healTiming: _signsOnly,
    timesOut: true,
    before: (s) => s.answerResults(results),
  );
  await s.settle(tester);
  s.socket(connected: true);
  await s.settle(tester);
  await pressLikeAFinger(tester, said(EndCopy.whatHappened).first);
  await s.settle(tester);
  return s;
}

Finder _marked() => find.descendant(
  of: find.byType(EndFootBand),
  matching: find.byWidgetPredicate(
    (w) => w is InkStamp && w.label == EndCopy.againTag,
  ),
);

Future<void> _press(WidgetTester tester, _Tap tap) =>
    pressLikeAFinger(tester, switch (tap) {
      _Tap.mark => find.widgetWithText(PrimaryButton, EndCopy.playAgain),
      _Tap.takeBack => _marked(),
      _Tap.leave => find.text(EndCopy.leave),
    });

/// "Play again", and the server has it.
Future<void> _says(WidgetTester tester, ShellSetup s) async {
  s.http.answer('POST', _again(s), ContractSamples.load('http/lobby/again'));
  await _press(tester, _Tap.mark);
  await s.settle(tester);
  expect(_marked(), findsOneWidget);
}

/// As long as a held request takes to be told lost.
Future<void> _toldLost(WidgetTester tester) async {
  for (var i = 0; i < 11; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
}

/// The host plays again, and this phone hears it.
Future<void> _news(WidgetTester tester, ShellSetup s) async {
  s
    ..answerLobby(_code(s))
    ..answerTable(
      serverMyTable(
        code: _code(s),
        isHost: false,
        gameId: s.gameId,
        phase: 'results',
      ),
    )
    ..ws.addServerEvent(ContractSamples.map('ws/game/play_again'));
  await s.settle(tester);
}

/// The host deals, and this phone's next game is on 04.
void _deals(ShellSetup s) {
  final id = ContractSamples.map('ws/lobby/game_started')['game_id'] as String;
  s.http.answer(
    'GET',
    '/onuw/games/$id/me/',
    recordedMe('me_look_stage')
      ..['game_id'] = id
      ..['player_id'] = s.me['player_id']
      ..['lobby_code'] = _code(s),
  );
  s
    ..answerTable(serverMyTable(code: _code(s), status: 'in_game', gameId: id))
    ..lobbyWs.addServerEvent(ContractSamples.map('ws/lobby/game_started'));
}

Future<void> _done(WidgetTester tester, ShellSetup s) async {
  await s.close(tester);
  await tester.pump(const Duration(seconds: 11));
}

void main() {
  for (final order in _orders) {
    final (:last, :lost, :news, :shows) = order;
    final late = news == _News.beforeAnswer;

    testWidgets('last ${last.name}, ${lost ? 'lost' : 'answered'}, the news '
        '${news.name}: ${shows.name}', (tester) async {
      final s = await _inStory(tester);
      if (last != _Tap.mark) await _says(tester, s);
      final path = last == _Tap.leave ? _leave(s) : _again(s);
      final (sample, status) = switch (last) {
        _Tap.leave => ('left', 200),
        _ when late => ('again_wrong_stage', 409),
        _Tap.mark => ('again', 200),
        _Tap.takeBack => ('again_cleared', 200),
      };
      s.http.answer(
        'POST',
        path,
        ContractSamples.load('http/lobby/$sample'),
        status: status,
      );
      final held = s.http.hold(method: 'POST', path: path);
      if (lost) s.http.hold(method: 'POST', path: path);
      await _press(tester, last);
      if (late) await _news(tester, s);
      if (lost) {
        await _toldLost(tester);
      } else {
        if (last == _Tap.leave) {
          s
            ..answerHome()
            ..answerTable(serverMyTable());
        }
        held.releaseAll();
        await s.settle(tester);
      }
      if (!late) await _news(tester, s);
      expect(s.screenOn(tester), shows);
      expect(
        find.text(BannerCopy.tryAgain),
        lost && last == _Tap.leave ? findsOneWidget : findsNothing,
        reason: 'a mark has nothing left to try',
      );
      await _done(tester, s);
    });
  }

  testWidgets('a Leave told lost, then the news: it goes when the line is '
      'back, from the story to 01', (tester) async {
    final s = await _inStory(tester);
    await _says(tester, s);
    s.http
      ..answer('POST', _leave(s), ContractSamples.map('http/lobby/left'))
      ..hold(method: 'POST', path: _leave(s))
      ..hold(method: 'POST', path: _leave(s));
    await _press(tester, _Tap.leave);
    await _toldLost(tester);
    expect(said(BannerCopy.notSent), findsOneWidget);
    await _news(tester, s);
    expect(s.screenOn(tester), AppScreen.end);
    s
      ..answerHome()
      ..answerTable(serverMyTable())
      ..networkBack();
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.join);
    await _done(tester, s);
  });

  for (final last in [_Tap.takeBack, _Tap.leave]) {
    testWidgets('${last.name} lost, the news, then the deal: into the new '
        'game, and the line back leaves them there', (tester) async {
      final s = await _inStory(tester);
      await _says(tester, s);
      final path = last == _Tap.leave ? _leave(s) : _again(s);
      s.http
        ..answer('POST', _leave(s), ContractSamples.map('http/lobby/left'))
        ..hold(method: 'POST', path: path)
        ..hold(method: 'POST', path: path);
      await _press(tester, last);
      await _toldLost(tester);
      await _news(tester, s);
      expect(s.screenOn(tester), AppScreen.end);
      _deals(s);
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.yourCard);
      final sent = _leaves(s);
      s.networkBack();
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.yourCard);
      expect(_leaves(s), sent);
      await _done(tester, s);
    });
  }

  testWidgets('a Leave the server refused, then Play again: the news takes '
      'them to the table', (tester) async {
    final s = await _inStory(tester);
    s.http.answer(
      'POST',
      _leave(s),
      {'detail': 'Not now.', 'code': 'not_now'},
      status: 409,
      offContract: true,
    );
    await _press(tester, _Tap.leave);
    await s.settle(tester);
    expect(said(BannerCopy.cannotLeave), findsOneWidget);
    await _says(tester, s);
    await _news(tester, s);
    expect(s.screenOn(tester), AppScreen.table);
    await _done(tester, s);
  });

  testWidgets('a Leave told lost, then Play again off and on (they stay): '
      'the news takes them to the table, and the Leave never goes', (
    tester,
  ) async {
    final s = await _inStory(tester);
    await _says(tester, s);
    s.http
      ..answer('POST', _leave(s), ContractSamples.map('http/lobby/left'))
      ..hold(method: 'POST', path: _leave(s))
      ..hold(method: 'POST', path: _leave(s));
    await _press(tester, _Tap.leave);
    await _toldLost(tester);
    s.http.answer(
      'POST',
      _again(s),
      ContractSamples.load('http/lobby/again_cleared'),
    );
    await _press(tester, _Tap.takeBack);
    await s.settle(tester);
    expect(said(BannerCopy.notSent), findsNothing);
    await _says(tester, s);
    final sent = _leaves(s);
    await _news(tester, s);
    expect(s.screenOn(tester), AppScreen.table);
    s.networkBack();
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.table);
    expect(_leaves(s), sent);
    await _done(tester, s);
  });
}
