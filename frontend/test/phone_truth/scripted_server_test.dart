import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/phone_truth/scripted_server.dart';

/// The page of `tool/phone_truth` plays a made-up game and must never reach a
/// real server: any other address than the made-up one throws, by HTTP and by
/// socket.
void main() {
  final server = ScriptedServer({
    'user_id': 1,
    'name': 'Ben',
    'code': 'J3MU5Z',
    'game_id': 'g',
    'lobbies': [
      {'code': 'J3MU5Z'},
    ],
    'answers': <String, dynamic>{},
    'online': {'online': 3},
    'script': <dynamic>[],
  }, answersAfter: Duration.zero);

  Dio dio(String base) =>
      Dio(BaseOptions(baseUrl: base))..httpClientAdapter = server;

  test('the made-up address is answered', () async {
    final answer = await dio(
      'https://$madeUpHost/api',
    ).get<Map<String, dynamic>>('/stats/online/');
    expect(answer.data, {'online': 3});
  });

  for (final real in [
    'https://api.example.com/api',
    'https://$madeUpHost.example.com/api',
    'http://localhost:8000/api',
  ]) {
    test('a request to $real throws', () async {
      await expectLater(
        dio(real).get<Object?>('/stats/online/'),
        throwsA(
          isA<DioException>().having((e) => e.error, 'error', isStateError),
        ),
      );
      expect(
        () => server.open(Uri.parse('$real/ws/lobby/J3MU5Z/')),
        throwsStateError,
      );
    });
  }

  test('a build given no address is refused', () {
    expect(
      () => ScriptedServer.refuseReal(Uri.parse('/api')),
      throwsStateError,
    );
  });

  test('a page that opens in the talk finds it running, and plays on once the '
      "game's socket listens", () async {
    final said = <String>[];
    final running = ScriptedServer(
      {
        'code': 'J3MU5Z',
        'game_id': 'g',
        'lobbies': [
          {'code': 'J3MU5Z'},
        ],
        'tables': {
          'discussion': {'table': 'in the talk'},
        },
        'answers': <String, dynamic>{},
        'opens_in': {
          'phase': 'discussion',
          'stage_started_at': '2024-03-07T20:54:20Z',
          'deadline': '2024-03-07T20:59:20Z',
        },
        'script': [
          {'after': 0, 'say': 'open'},
        ],
      },
      now: () => DateTime.utc(2030),
      answersAfter: Duration.zero,
      said: said.add,
    );
    final app = Dio(BaseOptions(baseUrl: 'https://$madeUpHost/api'))
      ..httpClientAdapter = running;

    final table = await app.get<Map<String, dynamic>>('/me/table/');
    expect(table.data, {'table': 'in the talk'});
    final me = await app.get<Map<String, dynamic>>('/onuw/games/g/me/');
    expect(me.data?['stage_started_at'], '2030-01-01T00:00:00Z');
    expect(me.data?['deadline'], '2030-01-01T00:05:00Z');

    running.open(Uri.parse('wss://$madeUpHost/ws/lobby/J3MU5Z/'));
    await pumpEventQueue();
    expect(said, isEmpty);
    running.open(Uri.parse('wss://$madeUpHost/ws/game/g/'));
    await pumpEventQueue();
    expect(said, ['open']);
  });

  test("the player's own vote is kept, in /me/ and in every count", () async {
    Map<String, dynamic> count(List<int> pending) => {
      'stage': 'vote',
      'done': 3 - pending.length,
      'needed': 3,
      'pending': pending,
      'gone': <int>[],
    };
    final voting = ScriptedServer({
      'user_id': 2,
      'code': 'J3MU5Z',
      'game_id': 'g',
      'lobbies': [
        {'code': 'J3MU5Z'},
      ],
      'answers': {
        'POST vote': [
          {
            'stage': 'vote',
            'lock': true,
            'body': {
              'status': 'submitted',
              'progress': count([3]),
            },
          },
        ],
      },
      'opens_in': {
        'phase': 'voting',
        'stage_started_at': '2024-03-07T20:56:00Z',
        'my_vote': null,
        'progress': count([1, 2, 3]),
      },
      'script': [
        {
          'after': 0,
          'events': [
            {
              'type': 'progress',
              ...count([3]),
            },
          ],
        },
      ],
    }, answersAfter: Duration.zero);
    final app = Dio(BaseOptions(baseUrl: 'https://$madeUpHost/api'))
      ..httpClientAdapter = voting;
    Future<Map<String, dynamic>> me() async =>
        (await app.get<Map<String, dynamic>>('/onuw/games/g/me/')).data!;

    final heard = <String>[];
    voting
        .open(Uri.parse('wss://$madeUpHost/ws/game/g/'))
        .stream
        .listen((event) => heard.add(event as String));
    await pumpEventQueue();
    expect(jsonDecode(heard.single), {
      'type': 'progress',
      ...count([2, 3]),
    });
    expect((await me())['progress'], count([2, 3]));

    final answer = await app.post<Map<String, dynamic>>(
      '/onuw/games/g/vote/',
      data: {'stage': 'vote.1', 'target_player_id': 3, 'lock': true},
    );
    expect(answer.data?['progress'], count([3]));
    expect(await me(), containsPair('progress', count([3])));
    expect((await me())['my_vote'], {'target_player_id': 3, 'locked': true});
  });

  test('a request the made-up game has no answer to throws', () async {
    await expectLater(
      dio('https://$madeUpHost/api').get<Object?>('/nothing/'),
      throwsA(isA<DioException>()),
    );
  });
}
