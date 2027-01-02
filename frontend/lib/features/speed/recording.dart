import 'dart:convert';

/// One phone's game at a table of ten, as `just speed-record` heard it from a
/// local server (`tool/speed_run/README.md`). Fetched by the speed run alone.
class Recording {
  Recording._(this.playerId, this.playerName, this.taps, this.steps);

  factory Recording.parse(String text) {
    final json = jsonDecode(text) as Map<String, dynamic>;
    final me = json['me'] as Map<String, dynamic>;
    return Recording._(
      me['id'] as int,
      me['display_name'] as String,
      json['taps'] as Map<String, dynamic>,
      [for (final step in json['steps'] as List) RecordedStep._(step as Map)],
    );
  }

  static const asset = 'assets/speed_run/ten.json';

  final int playerId;
  final String playerName;

  /// By moment: the names tapped in it, in order.
  final Map<String, dynamic> taps;
  final List<RecordedStep> steps;
}

/// What the phone was told at one step. Each body is kept as the text it is
/// answered with, so a replay does no work in a moment that is measured.
class RecordedStep {
  RecordedStep._(Map<dynamic, dynamic> json)
    : name = json['name'] as String,
      at = DateTime.fromMillisecondsSinceEpoch(
        ((json['at'] as num) * 1000).round(),
        isUtc: true,
      ),
      by = (json['by'] as Map?)?['path'] as String?,
      answer = jsonEncode((json['by'] as Map?)?['answer']),
      says = {
        for (final socket in const ['lobby', 'game'])
          socket: [
            for (final message in json[socket] as List? ?? const [])
              jsonEncode(message),
          ],
      },
      beats = _texts(json['beats'] as Map),
      reads = _texts(json['reads'] as Map);

  static Map<String, String> _texts(Map<dynamic, dynamic> bodies) => {
    for (final MapEntry(:key, :value) in bodies.entries)
      key as String: jsonEncode(value),
  };

  final String name;

  /// The server's clock at it.
  final DateTime at;

  /// The phone's own request that brought it, and the answer that got; null
  /// where the rest of the table did.
  final String? by;
  final String answer;

  /// Per socket (`lobby`, `game`): what it said, and its heartbeat.
  final Map<String, List<String>> says;
  final Map<String, String> beats;

  /// Path to body: the reads whose answer changed at this step.
  final Map<String, String> reads;
}
