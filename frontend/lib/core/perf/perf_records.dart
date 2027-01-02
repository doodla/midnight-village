// What the field recorder keeps (`field_recorder.dart`): times on the page's
// own clock (ms since it opened), kinds and paths. Never a name, a role, a
// card, a vote or anything a server answer says.

import 'breakage.dart';
import 'perf.dart';

/// A point in the frame's callbacks. Only the times leave the recorder.
typedef RecordedFrame = ({int number, double at});

/// One touch on something that takes a tap, from the finger to the screen
/// that answered it.
class TapRecord {
  TapRecord({
    required this.screen,
    required this.control,
    required this.downAt,
    required this.heardDownAt,
  });

  /// The screen it was on (`HomeGate`'s place) and the kind of control.
  final String screen;
  final String control;

  /// The pointer-down's own time stamp, and when the app handled it.
  final double downAt;
  final double heardDownAt;

  /// The lift's own time stamp, and when the app handled it (a tap's
  /// handler runs as the finger lifts).
  double? upAt;
  double? heardUpAt;

  /// Held (the finger stayed down at least a long press): timed from the
  /// down, since a hold answers while the finger is still on the glass.
  var hold = false;

  /// The first frame drawn after the down was handled, and after the lift
  /// (when it was handed to the browser: the engine's own raster finish).
  double? downFrameAt;
  double? upFrameAt;

  /// Which frame to wait for at each step.
  RecordedFrame? downFrameMark;
  RecordedFrame? upFrameMark;
  RecordedFrame? shownMark;

  /// A new touch or the start of recording can precede the engine's
  /// timing batch. A later timing can still refine these estimates.
  var provisional = false;

  /// The request the tap caused (the first it made), if any.
  HttpRecord? request;

  /// A player request (`playerRequest`) started by the tap: its answer was
  /// applied at [appliedAt], and the next frame after that at [shownAt].
  var madePlayerRequest = false;
  double? appliedAt;
  double? shownAt;

  /// The worst frame drawn between the finger and [shownAt].
  double worstFrame = 0;

  var done = false;

  /// It started nothing: no request, no screen change and no frame asked
  /// for once its handler ran. Counted, never timed (the next frame drawn
  /// would be another thing's).
  var idle = false;

  /// The moment the tap acts: the lift, or the down of a hold.
  double get from => hold ? downAt : (upAt ?? downAt);
  double? get heardAt => hold ? heardDownAt : heardUpAt;
  double? get screenAt => hold ? downFrameAt : upFrameAt;

  /// The kind of tap, for the summary: where, what, and what it sent.
  String get kind {
    final sent = request;
    final what = sent == null ? '' : ' ${sent.method} ${sent.path}';
    return '$screen ${hold ? 'hold' : 'tap'} $control$what';
  }

  /// Each leg, in ms (null: did not happen, or not yet).
  double? get heard => _gap(from, heardAt);
  double? get toScreen => idle ? null : _gap(from, screenAt);
  double? get toLeft => _gap(from, request?.leftAt);
  double? get roundTrip => request?.roundTrip;
  double? get toApplied =>
      _gap(request?.netEnd ?? request?.arrivedAt ?? request?.doneAt, appliedAt);
  double? get toShown => _gap(appliedAt, shownAt);
  double? get total => idle ? null : _gap(from, shownAt ?? screenAt);
}

/// The browser's record of one request (Resource Timing, ms on the page's
/// clock): when it went out and when its answer was in; and, where the
/// server lets the page read them (`Timing-Allow-Origin`), the new
/// connection's cost (DNS, TCP, TLS; 0 on a reused one), when the request
/// itself went and when the first byte came. A CORS preflight has no record
/// of its own: it is in the time before the request went.
typedef NetTiming = ({
  double start,
  double end,
  double? setup,
  double? requestAt,
  double? firstByteAt,
});

/// One HTTP request.
class HttpRecord {
  HttpRecord({
    required this.id,
    required this.queuedAt,
    required this.screen,
    required this.cause,
  });

  final int id;
  final double queuedAt;
  final String screen;

  /// What led to it: `tap` (made by a tap's handler), `event` (within a
  /// second of a socket message, a screen change or another answer), or
  /// `poll` (nothing did: a timer).
  final String cause;

  /// What a screen change it leads to is timed from: the tap or socket
  /// message it came from, and when (null: none, a timer).
  ({String cause, double at})? origin;

  var method = '';

  /// The path with every id, code and query removed.
  var path = '';
  double? leftAt;
  double? arrivedAt;
  double? doneAt;
  int? status;

  /// The app itself gave it up (cancelled): no failure.
  var dropped = false;

  /// It ended and no answer came.
  bool get unanswered => doneAt != null && status == null && !dropped;
  bool get serverFailed => (status ?? 0) >= 500;

  /// The browser's own record of the request (Resource Timing): when it
  /// went out and when the whole answer was in, before the app's code could
  /// run for it (a busy page runs it later: [sat]).
  double? netStart;
  double? netEnd;
  double? netSetup;
  double? netRequestAt;
  double? netFirstByteAt;

  /// The full address, only to find the browser's record; never reported.
  String? url;

  /// The server's own `Server-Timing` (connection, total), when the browser
  /// may read it.
  double? serverConnect;
  double? serverTotal;

  bool get isPoll => cause == 'poll';
  double? get waited => _gap(queuedAt, leftAt);
  double? get roundTrip =>
      _gap(netStart, netEnd) ?? _gap(leftAt, arrivedAt ?? doneAt);

  /// A new connection's DNS, TCP and TLS (0: one was reused).
  double? get setup => netSetup;

  /// From the app sending it to the request going, less a new connection:
  /// a CORS preflight and the browser's queue.
  double? get before => switch ((leftAt, netRequestAt)) {
    (final left?, final went?) => _atLeast0(went - left - (netSetup ?? 0)),
    _ => null,
  };

  /// From the request going to the answer's first byte: the distance both
  /// ways and the server.
  double? get wait => _gap(netRequestAt, netFirstByteAt);

  /// How long the answer waited on the phone for the app to run.
  double? get sat => _gap(netEnd, arrivedAt ?? doneAt);
}

/// The taps that got no usable answer, and those of them that landed later,
/// counted by kind.
class LostTaps {
  final lost = <PlayerTap, int>{};
  final landed = <PlayerTap, int>{};

  void add(Map<PlayerTap, int> to, PlayerTap kind) =>
      to[kind] = (to[kind] ?? 0) + 1;

  void clear() {
    lost.clear();
    landed.clear();
  }
}

/// How often the app broke, by screen, then by where and what
/// (`breakage.dart`): an error in every frame only counts up.
class Broken {
  final byScreen = <String, Map<String, int>>{};

  void add(String screen, BrokeWhere where, BrokeWhat what) =>
      (byScreen[screen] ??= {}).update(
        '${where.name} ${what.name}',
        (n) => n + 1,
        ifAbsent: () => 1,
      );
}

/// A socket message (its kind only) or a change of the socket's state.
class SocketRecord {
  SocketRecord(this.socket, this.what, this.at, {this.state = false});

  /// `lobby` or `game`.
  final String socket;

  /// The event's type (`phase_change`), or the state (`connected`).
  final String what;
  final double at;
  final bool state;
}

/// A screen change, from its cause to its first frame and to its content
/// (the first frame with no `Waiting` on it).
class ScreenRecord {
  ScreenRecord({
    required this.from,
    required this.to,
    required this.at,
    required this.cause,
    required this.causeAt,
  });

  final String from;
  final String to;
  final double at;

  /// `tap` or `socket <type>`: what came within `FieldRecorder.busyFor`
  /// before it (or before the answer it led to); else `none`, counted and
  /// not timed.
  final String cause;
  final double causeAt;
  double? firstFrameAt;
  double? contentAt;
  RecordedFrame? _first;
  RecordedFrame? _content;

  /// Wait only for the first scene and the first scene without a spinner.
  void observe(RecordedFrame mark, {required bool ready}) {
    if (firstFrameAt == null) {
      _first = mark;
      firstFrameAt = mark.at;
    }
    if (ready && contentAt == null) {
      _content = mark;
      contentAt = mark.at;
    }
  }

  /// Once matched, never look up the mark again. An old mark would drift
  /// forward as its actual frame drops out of the recorder's timing window.
  void refine(double? Function(RecordedFrame?) finish) {
    if (finish(_first) case final at?) {
      firstFrameAt = at;
      _first = null;
    }
    if (finish(_content) case final at?) {
      contentAt = at;
      _content = null;
    }
  }

  double? get toFirstFrame => _gap(causeAt, firstFrameAt);
  double? get toContent => _gap(causeAt, contentAt);
}

/// The frames drawn on one screen (`FrameTiming`).
class FrameStats {
  static const _kept = 3000;

  var frames = 0;
  var over16 = 0;
  var over32 = 0;
  var over50 = 0;
  var over100 = 0;
  double worst = 0;
  final builds = <double>[];
  final rasters = <double>[];
  final totals = <double>[];

  /// What is neither build nor raster: from the vsync to the build, and
  /// between the build and the raster.
  final others = <double>[];

  /// Frames drawn at rest (no touch, socket message or screen change in the
  /// second before), and how long the screen was at rest.
  var restFrames = 0;
  double restMs = 0;

  void add(double build, double raster, double total, {required bool rest}) {
    frames++;
    if (total > 16) over16++;
    if (total > 32) over32++;
    if (total > 50) over50++;
    if (total > 100) over100++;
    if (total > worst) worst = total;
    if (rest) restFrames++;
    if (totals.length < _kept) {
      builds.add(build);
      rasters.add(raster);
      totals.add(total);
      others.add(total - build - raster);
    }
  }

  double? get restPerMinute =>
      restMs < 1000 ? null : restFrames / (restMs / 60000);
}

/// The middle value (null for none).
double? median(Iterable<double> values) {
  final sorted = values.toList()..sort();
  if (sorted.isEmpty) return null;
  return sorted[sorted.length ~/ 2];
}

double? _gap(double? from, double? to) =>
    from == null || to == null ? null : to - from;

/// A path with every id, code and query removed: only the fixed words of the
/// server's own routes stay (`/api/onuw/games/·/vote/`), anything else is
/// `·`, whatever it looks like.
String cleanPath(String pathOrUrl) {
  final path = Uri.tryParse(pathOrUrl)?.path ?? '';
  return path
      .split('/')
      .map((s) => s.isEmpty || apiWords.contains(s) ? s : '·')
      .join('/');
}

/// Every fixed word of the server's routes (`backend/config/urls.py` and
/// `backend/apps/*/urls.py`; `field_summary_test.dart` reads them and fails
/// when the two differ, so a new route's word is added here at once).
const apiWords = {
  'action',
  'advance-wave',
  'again',
  'api',
  'asks',
  'auth',
  'current-game',
  'debug-fire-timer',
  'debug-state',
  'diary',
  'end-discussion',
  'games',
  'guest',
  'health',
  'internal',
  'join',
  'knock',
  'leave',
  'lobbies',
  'logout',
  'me',
  'night-results',
  'observe',
  'online',
  'onuw',
  'play-again',
  'players',
  'practice',
  'ready',
  'recent-games',
  'refresh',
  'rename',
  'report',
  'results',
  'reveal-votes',
  'seen',
  'start',
  'stats',
  'summary',
  'sweep-timers',
  'table',
  'take-off',
  'token',
  'use-offer',
  'vote',
};

/// The `Server-Timing` header's `connect` and `total`, in ms.
({double? connect, double? total}) serverTiming(String? header) {
  double? connect;
  double? total;
  for (final part in (header ?? '').split(',')) {
    final bits = part.trim().split(';');
    final dur = bits
        .map((b) => b.trim())
        .where((b) => b.startsWith('dur='))
        .map((b) => double.tryParse(b.substring(4)))
        .firstOrNull;
    switch (bits.first.trim()) {
      case 'connect':
        connect = dur;
      case 'total':
        total = dur;
    }
  }
  return (connect: connect, total: total);
}

double _atLeast0(double ms) => ms < 0 ? 0 : ms;
