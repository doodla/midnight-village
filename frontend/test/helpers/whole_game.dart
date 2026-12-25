import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import 'contract/contract_samples.dart';
import 'finger.dart';
import 'mock_http_client.dart';
import 'shell_setup.dart';

/// One phone's seat of the recorded six-seat game (`ws_stream/six_seats`),
/// played through the real shell: every event its socket got and every tap it
/// made.
class WholeGame {
  WholeGame._(this.tester, this.setup, this._items);

  final WidgetTester tester;
  final ShellSetup setup;
  final List<Map<String, dynamic>> _items;

  /// The `/me/` the server is at.
  late var me = setup.me;

  /// The phone at its card, its socket open.
  static Future<WholeGame> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(411, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final items = ContractSamples.stream('ws_stream/six_seats')['Ana']!;
    final me =
        items
                .map((i) => i['answer'])
                .whereType<Map<String, dynamic>>()
                .firstWhere((a) => a['method'] == 'GET')['body']
            as Map<String, dynamic>;
    final setup = await ShellSetup.pump(
      tester,
      me,
      learned: Cue.values.toSet(),
      clock: DateTime.parse(me['stage_started_at'] as String),
    );
    setup.socket(connected: true);
    await setup.settle(tester);
    return WholeGame._(tester, setup, items);
  }

  ProviderContainer get _app =>
      ProviderScope.containerOf(tester.element(find.byType(TableShell)));

  LiveGameNotifier get notifier =>
      _app.read(liveGameProvider(setup.gameId).notifier);

  /// The game as this phone has it.
  LiveGame get live => _app.read(liveGameProvider(setup.gameId)).value!;

  /// Plays it to its end board; [after] each moment, by its name, once the
  /// screen is still.
  Future<void> play(Future<void> Function(String moment) after) async {
    var opened = false;
    var stage = 'your card';
    for (final (i, item) in _items.indexed) {
      if (item['answer'] != null) {
        opened = true;
        continue;
      }
      if (!opened) continue;
      String moment;
      if (item['event'] case final Map<String, dynamic> event) {
        if (event['type'] == 'me') {
          final now = event['me'] as Map<String, dynamic>;
          setup.answerMe(me = now);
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
        final answer = _items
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
        await _tap(path, sent);
      }
      await _still();
      await after(moment);
      if (moment == 'night -> discussion') {
        // What the night told stays open until a finger puts it away.
        await pressAtLikeAFinger(tester, const Offset(205, 20));
        await _still();
        await after('the result put away');
        expect(find.byType(TalkView), findsOneWidget);
      }
    }
  }

  Future<void> _still() async {
    await setup.settle(tester);
    await setup.settle(tester);
  }

  Future<void> _tap(String path, Map<String, dynamic> sent) async {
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
