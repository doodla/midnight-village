import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/rebuilt_for_nothing.dart';
import '../../../helpers/shell_setup.dart';

/// How much the app builds again in a whole game although nothing it shows has
/// changed ([RebuiltForNothing]).
///
/// One phone's seat of the recorded six-seat game (`ws_stream/six_seats`) is
/// played through the real shell: every event its socket got and every tap it
/// made. `rebuild_budget.json` says how many parts each moment may build for
/// nothing. More fails: some part listens to more than it shows (watch it with
/// `select`, where it is shown). Far fewer asks for the budget to be lowered, so
/// it only ever goes down. It counts; no clock.
void main() {
  final budgetFile = File(
    'test/features/game/presentation/rebuild_budget.json',
  );

  testWidgets('a game builds no more for nothing than rebuild_budget.json '
      'says', (tester) async {
    tester.view.physicalSize = const Size(411, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = _Game(tester);
    await game.play();

    if (Platform.environment['UPDATE_REBUILD_BUDGET'] != null) {
      budgetFile.writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(game.nothing)}\n',
      );
      return;
    }
    const again =
        'If that is right, write it anew with UPDATE_REBUILD_BUDGET=1 and '
        'review the diff of rebuild_budget.json.';
    final budget = (jsonDecode(budgetFile.readAsStringSync()) as Map)
        .cast<String, int>();
    expect(
      game.nothing.keys,
      budget.keys,
      reason: 'The game has other moments. $again',
    );
    final asked = game.count.askedBy.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final who = [
      for (final e in asked.take(6)) '${e.key} ${e.value}',
    ].join(', ');
    for (final MapEntry(key: moment, value: most) in budget.entries) {
      final n = game.nothing[moment]!;
      expect(
        n,
        lessThanOrEqualTo(most * 1.05 + 5),
        reason:
            '$moment. Who asked, in the whole game: $who. '
            '$again',
      );
      expect(
        n,
        greaterThanOrEqualTo(most * 0.8 - 20),
        reason: '$moment builds less now, so the budget goes down. $again',
      );
    }
  });
}

class _Game {
  _Game(this.tester);

  final WidgetTester tester;
  final count = RebuiltForNothing();

  /// Moment -> parts built for nothing in it.
  final nothing = <String, int>{};

  Future<void> play() async {
    final items = ContractSamples.stream('ws_stream/six_seats')['Ana']!;
    final me =
        items
                .map((i) => i['answer'])
                .whereType<Map<String, dynamic>>()
                .firstWhere((a) => a['method'] == 'GET')['body']
            as Map<String, dynamic>;
    final start = DateTime.parse(me['stage_started_at'] as String);
    count.start();
    addTearDown(count.stop);
    final setup = await ShellSetup.pump(
      tester,
      me,
      learned: Cue.values.toSet(),
      clock: start,
    );
    setup.socket(connected: true);
    await setup.settle(tester);
    final notifier = ProviderScope.containerOf(
      tester.element(find.byType(TableShell)),
    ).read(liveGameProvider(setup.gameId).notifier);

    var opened = false;
    var stage = 'your card';
    count.take(); // the first build of everything
    for (final (i, item) in items.indexed) {
      if (item['answer'] != null) {
        opened = true;
        continue;
      }
      if (!opened) continue;
      String moment;
      if (item['event'] case final Map<String, dynamic> event) {
        if (event['type'] == 'me') {
          final now = event['me'] as Map<String, dynamic>;
          setup.answerMe(now);
          if (event['results'] case final Map<String, dynamic> results) {
            setup.answerResults(results);
          }
          final next = now['phase'] as String;
          moment = '$stage -> $next';
          stage = next;
        } else if (event['type'] == 'play_again') {
          break;
        } else {
          moment = '$stage: ${event['type']}';
        }
        setup.ws.addServerEvent(jsonEncode(event));
      } else {
        final request = item['request'] as Map<String, dynamic>;
        final path = request['path'] as String;
        if (path.endsWith('/play-again/')) break;
        final answer = items
            .skip(i + 1)
            .map((i) => i['answer'])
            .whereType<Map<String, dynamic>>()
            .first;
        setup.http.answer(
          'POST',
          path.replaceAll('{game_id}', setup.gameId),
          answer['body'],
          status: answer['status'] as int,
        );
        final sent = (request['sent'] as Map? ?? {}).cast<String, dynamic>();
        moment = '$stage: tap ${path.split('/').reversed.elementAt(1)}';
        await _tap(notifier, path, sent);
      }
      await _counted(setup, moment);
      if (moment == 'night -> discussion') {
        // What the night told stays open until a finger puts it away.
        await pressAtLikeAFinger(tester, const Offset(205, 20));
        await _counted(setup, 'the result put away');
        expect(find.byType(TalkView), findsOneWidget);
      }
    }
    count.stop();
    await setup.close(tester);
  }

  Future<void> _counted(ShellSetup setup, String moment) async {
    await setup.settle(tester);
    await setup.settle(tester);
    nothing[moment] = (nothing[moment] ?? 0) + count.take().nothing;
  }

  Future<void> _tap(
    LiveGameNotifier notifier,
    String path,
    Map<String, dynamic> sent,
  ) async {
    final target = sent['target_player_id'] as int?;
    final done = switch (path.split('/').reversed.elementAt(1)) {
      'ready' => notifier.setReady(sent['ready'] as bool),
      'action' => notifier.choose(sent['stage'] as String, [
        for (final pick in (sent['picks'] as List).cast<Map<String, dynamic>>())
          if (pick['player_id'] case final int id)
            PlayerPick(id)
          else
            CenterPick(pick['center_index'] as int),
      ]),
      'seen' => notifier.acknowledgeNightResults(),
      'vote' when sent['lock'] == true => notifier.lockVote(target),
      'vote' => notifier.pickVote(target),
      final other => throw StateError('a tap this test does not know: $other'),
    };
    await tester.pump(const Duration(milliseconds: 50));
    await done;
  }
}
