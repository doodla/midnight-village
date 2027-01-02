import 'extra_time.dart';
import 'mock_http_client.dart';
import 'pick_line.dart' show withPicks;
import 'shell_setup.dart';

/// Where the mock sees [s]'s tapped cards ([MockHttpClient.pickOnly]).
String picksPath(ShellSetup s) =>
    '/onuw/games/${s.gameId}/action/${MockHttpClient.pickOnly}';

/// The next `/me/` gives [picks] back, at a table with extra time; off
/// contract, as only a Seer's tapped card is recorded.
void serverHas(
  ShellSetup s,
  Map<String, dynamic> me,
  List<Object?> picks, {
  int extra = 10,
}) => s.http.answer(
  'GET',
  '/onuw/games/${s.gameId}/me/',
  withPicks(withExtraTime(me, extra), picks),
  offContract: true,
);

/// A server that takes every tapped card, and says so in `/me/` from then on,
/// at a table with [extra] seconds of extra time.
void takesPicks(ShellSetup s, Map<String, dynamic> me, {int extra = 10}) {
  serverHas(s, me, const [], extra: extra);
  s.http.answerEach(
    method: 'POST',
    path: picksPath(s),
    answer: (request) {
      final picks = (request.data as Map)['picks'] as List;
      s.http.answer('POST', picksPath(s), {
        'status': 'picked',
        'picks': picks,
      }, offContract: true);
      serverHas(s, me, picks, extra: extra);
    },
  );
}

/// The recorded talk [me] as the talk after the night of [night]: it opens as
/// that night's deadline passes, whatever its own table's clock was.
Map<String, dynamic> talkAfter(
  Map<String, dynamic> night,
  Map<String, dynamic> me,
) {
  final opens = DateTime.parse(night['deadline'] as String);
  return {
    ...me,
    'stage_started_at': opens.toIso8601String(),
    'deadline': opens.add(const Duration(minutes: 5)).toIso8601String(),
  };
}
