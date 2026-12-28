import 'dart:convert';

import 'package:dio/dio.dart';

/// Observe just the test phone's votes. The server sees a real pick and
/// answers it, but this phone never gets that first reply.
class VoteWire {
  late Future<void> Function() disconnect;
  int offers = 0;
  final votes = <int, Map<String, dynamic>>{};
  final replies = <int, Map<String, dynamic>>{};
  int? dropped;
  final posts = <Object?>[];
  bool replayAnswered = false;

  void sent(dynamic data) {
    final frame = jsonDecode(data as String) as Map;
    if (frame['type'] == 'action' && frame['kind'] == 'vote') {
      votes[frame['id'] as int] = frame['body'] as Map<String, dynamic>;
    }
  }

  bool pass(dynamic data) {
    final frame = jsonDecode(data as String) as Map<String, dynamic>;
    if (frame['type'] == 'actions' && frame['version'] == 1) offers++;
    if (frame['type'] == 'action_reply') {
      final id = frame['id'] as int;
      if (votes.containsKey(id)) {
        replies[id] = frame;
        if (dropped == null && votes[id]!['lock'] == false) {
          dropped = id;
          return false;
        }
      }
    }
    return true;
  }

  static bool _vote(RequestOptions request) =>
      request.method == 'POST' && request.path.endsWith('/vote/');

  /// Count all attempts and observe the real server's answer separately.
  Dio http(String baseUrl) =>
      Dio(BaseOptions(baseUrl: baseUrl))
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              if (_vote(request)) posts.add(request.data);
              handler.next(request);
            },
            onResponse: (response, handler) {
              if (_vote(response.requestOptions)) replayAnswered = true;
              handler.next(response);
            },
          ),
        );
}
