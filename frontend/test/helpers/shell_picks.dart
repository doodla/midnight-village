import 'extra_time.dart';
import 'mock_http_client.dart';
import 'pick_line.dart' show withPicks;
import 'shell_setup.dart';

/// Where the mock sees [s]'s tapped cards ([MockHttpClient.pickOnly]).
String picksPath(ShellSetup s) =>
    '/onuw/games/${s.gameId}/action/${MockHttpClient.pickOnly}';

/// The next `/me/` gives [picks] back, at a table with extra time; off
/// contract, as only a Seer's tapped card is recorded.
void serverHas(ShellSetup s, Map<String, dynamic> me, List<Object?> picks) =>
    s.http.answer(
      'GET',
      '/onuw/games/${s.gameId}/me/',
      withPicks(withExtraTime(me), picks),
      offContract: true,
    );

/// A server that takes every tapped card, and says so in `/me/` from then on.
void takesPicks(ShellSetup s, Map<String, dynamic> me) {
  serverHas(s, me, const []);
  s.http.answerEach(
    method: 'POST',
    path: picksPath(s),
    answer: (request) {
      final picks = (request.data as Map)['picks'] as List;
      s.http.answer('POST', picksPath(s), {
        'status': 'picked',
        'picks': picks,
      }, offContract: true);
      serverHas(s, me, picks);
    },
  );
}
