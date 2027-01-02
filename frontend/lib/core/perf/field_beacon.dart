import 'dart:async';

import 'field_recorder.dart';
import 'field_summary.dart';
import 'perf.dart';

/// Captures one summary at the next quiet moment after results, even
/// when the player immediately leaves the board. A hidden tab may never
/// run another timer, so hand it off straight away. Sending the saved
/// summary and confirming delivery are the transport's responsibility.
class FieldBeacon {
  FieldBeacon({
    required this.recorder,
    required this.commit,
    required this.send,
    this.environment,
    this.sent,
  });

  final FieldRecorder recorder;

  /// This build's commit (`BuildId.mine`).
  final String commit;

  /// Returns true when the delivery queue takes ownership of this summary.
  final bool Function(String summary) send;

  /// What the phone says about itself (`perfEnvironment`): read once, when
  /// the first summary is made, never at the app's start. Null: the
  /// recorder's own.
  final Map<String, Object?> Function()? environment;
  Map<String, Object?>? _environment;

  /// After each summary is handed over (the browser forgets its records of
  /// finished requests: `perfClearResourceTimings`).
  final void Function()? sent;

  /// The end board's name for the recorder (`AppScreen.end`).
  static const endBoard = 'end';

  /// What a summary sent at the end board says of its end.
  static const endOfGame = 'end_board';

  Timer? _idle;
  String? _pending;

  void dispose() {
    _idle?.cancel();
    _idle = null;
    _pending = null;
  }

  void screenShown(String screen) {
    if (screen == endBoard) {
      _pending = endOfGame;
      retry();
    }
  }

  /// Save before a possible restart, off the input path. An upcoming
  /// end-of-game summary already covers this disconnect.
  void offline() {
    _pending ??= 'disconnect';
    retry();
  }

  /// On resume or reconnection, retry a refused handoff. Do not start
  /// a new report for every connection change or poll a full queue.
  void retry() {
    if (_pending == null) return;
    _idle ??= Timer.periodic(
      Duration(milliseconds: FieldRecorder.busyFor.round()),
      (timer) {
        if (!recorder.atRest) return;
        timer.cancel();
        _idle = null;
        flush(_pending!);
      },
    );
  }

  void hidden() => flush(_pending == endOfGame ? endOfGame : 'hidden');

  /// Only polls since the last lock? Save them for the next real action.
  bool _hasSamples(String end) =>
      // Bundle otherwise idle connection drops until hide or results. A
      // flapping connection alone must not cause an upload per retry.
      (end != 'disconnect' && droppedSockets(recorder) > 0) ||
      recorder.hasTapCounts ||
      recorder.errors.byScreen.isNotEmpty ||
      recorder.taps.any((t) => t.done) ||
      recorder.requests.any(
        (q) =>
            q.doneAt != null &&
            (end == endOfGame || !q.isPoll || q.unanswered || q.serverFailed),
      );

  /// On refusal keep the samples and their end reason. The next pagehide,
  /// reconnect or resume can try again.
  bool flush(String end) =>
      quietly(() {
        recorder.finishWaiting();
        if (!_hasSamples(end)) {
          dispose();
          return false;
        }
        _pending = end;
        _environment ??= quietly(
          () => environment?.call() ?? recorder.environment,
        );
        final summary = fieldSummaryJson(
          recorder,
          commit: commit,
          end: end,
          environment: _environment,
        );
        if (summary == null || !send(summary)) return false;
        dispose();
        recorder.clear(keepPending: true);
        quietly(() => sent?.call());
        return true;
      }) ??
      false;
}
