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

  test('a request the made-up game has no answer to throws', () async {
    await expectLater(
      dio('https://$madeUpHost/api').get<Object?>('/nothing/'),
      throwsA(isA<DioException>()),
    );
  });
}
