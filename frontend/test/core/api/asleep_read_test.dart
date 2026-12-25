import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/authenticated_client.dart';
import 'package:midnight_village/core/sleep/table_sleep.dart';

import '../../../integration_test/helpers/server_bodies.dart';
import '../../helpers/mock_http_client.dart';

/// A read asked for while the table sleeps waits, typed as every reader asks
/// for it: it neither fails, which would set its healing going, nor leaves.
void main() {
  test('it waits, two askers share it, and both are answered after the '
      'tap', () async {
    final http = MockHttpClient()
      ..answer('GET', '/stats/online/', ServerBodies.onlineStats);
    final sleep = TableSleep()..saidByLine();
    addTearDown(sleep.dispose);
    final client = AuthenticatedClient.forTesting(dio: http.dio, sleep: sleep);

    final ended = <String>[];
    Future<void> ask(String who) => client
        .get<Map<String, dynamic>>('/stats/online/')
        .then((Response<Map<String, dynamic>> answer) {
          expect(answer.data, ServerBodies.onlineStats);
          ended.add(who);
        }, onError: (Object e) => ended.add('$who: $e'));
    final asked = [ask('one'), ask('other')];
    await pumpEventQueue();
    expect(ended, isEmpty);
    expect(http.requests, isEmpty);

    sleep.wake();
    await Future.wait(asked);
    expect(ended, ['one', 'other']);
    expect(http.requests, hasLength(1));
  });
}
