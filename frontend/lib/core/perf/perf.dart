import 'package:dio/dio.dart';

import 'breakage.dart';

/// The field recorder: where a tap's time goes on a real phone (quiet on
/// the live app, `lib/design_system/perf/field_start.dart`).
///
/// One mechanism, called from the few places time is spent: the HTTP
/// client's way out (`core/api/in_this_task.dart`), the door every player
/// request goes through (`core/requests/player_request.dart`), the socket
/// (`core/websocket/reconnecting_websocket.dart`), the one place that says
/// which screen is shown (`HomeGate`) and the one wait (`Waiting`). The
/// pointer and the frames it reads itself, from the bindings. They all call
/// [Perf.recorder]; while it is off (always, unless switched on) that is
/// [PerfOff]: a constant with no state, whose hooks take only what the caller
/// already holds and return null, so a tap costs nothing more.
///
/// A recorder can never change what the app does: one that is on is reached
/// only through [GuardedRecorder], which catches anything it throws, in its
/// hooks and in the marks they hand back (a request's answer is passed on
/// as it came, whatever the recorder did with it).
abstract final class Perf {
  static PerfRecorder _recorder = const PerfOff();

  /// The recorder in use: off unless switched on at start
  /// (`startPerfField`).
  static PerfRecorder get recorder => _recorder;

  static set recorder(PerfRecorder recorder) => _recorder = switch (recorder) {
    PerfOff() || GuardedRecorder() => recorder,
    _ => GuardedRecorder(recorder),
  };
}

/// The taps whose loss is counted ([PerfRecorder.tapLost]): the kind only,
/// never what was picked. The server's `vocabulary.LOST_TAPS`.
enum PlayerTap { choose, vote, ready, ack }

/// Counts only. A fallback means the first HTTP send after a socket attempt.
enum VoteRoute { socket, accepted, fallback, http }

/// What the app tells the recorder. Nothing here may carry a player's name,
/// a role, a card or a vote: the hooks take kinds, paths and times only.
abstract interface class PerfRecorder {
  bool get on;

  /// A request is queued (the client was called): its mark, or null.
  HttpMark? httpQueued();

  /// A player request ([playerRequest]) starts: its mark, or null.
  RequestMark? playerRequestStarted();

  /// A tap got no usable answer (none in time, or the server failed) and is
  /// called lost ("Not sent."; an ack says nothing): once per tap, not per
  /// try (`CountedTap`).
  void tapLost(PlayerTap kind);

  void voteRoute(VoteRoute route, {required bool lock});

  /// The server has a tap that was lost, by itself or by "Try again": once.
  void tapLanded(PlayerTap kind);

  /// Something in the app broke (`breakage.dart`): where it was heard and what
  /// kind of error it is, from the closed lists there. Never its words.
  void broke(BrokeWhere where, BrokeWhat what);

  /// A message arrived on the socket at [url] (never recorded: only its
  /// kind, lobby or game).
  void socketMessage(String url, Object? message);

  /// The socket at [url] changed state (opening, open, closed, retrying).
  void socketState(String url, Enum state);

  /// The screen now shown: an `AppScreen` or one of `HomeGate`'s names.
  void screen(Object place);

  /// A `Waiting` came on screen, or went.
  void waitingShown();
  void waitingGone();

  /// A change of screen started moving in [who] (its declared name), or
  /// settled there (null): the gaps between the pictures drawn meanwhile are
  /// also counted under its name. Each switcher is its own [who].
  void moving(Object who, String? change);
}

/// One HTTP request on its way.
abstract interface class HttpMark {
  /// Handed to the browser (the adapter, or a test's stand-in server).
  void left(RequestOptions? options);

  /// The answer's head arrived from the browser.
  void arrived(int status, Map<String, List<String>> headers);

  /// [sent] is the request's future; its end is when the app has it.
  Future<T> watch<T>(Future<T> sent);
}

/// One player request: its end is when the app has applied the answer.
abstract interface class RequestMark {
  void applied();
}

/// Off: nothing is recorded, nothing is held, nothing is listened to.
final class PerfOff implements PerfRecorder {
  const PerfOff();

  @override
  bool get on => false;

  @override
  HttpMark? httpQueued() => null;

  @override
  RequestMark? playerRequestStarted() => null;

  @override
  void tapLost(PlayerTap kind) {}

  @override
  void voteRoute(VoteRoute route, {required bool lock}) {}

  @override
  void tapLanded(PlayerTap kind) {}

  @override
  void broke(BrokeWhere where, BrokeWhat what) {}

  @override
  void socketMessage(String url, Object? message) {}

  @override
  void socketState(String url, Enum state) {}

  @override
  void screen(Object place) {}

  @override
  void waitingShown() {}

  @override
  void waitingGone() {}

  @override
  void moving(Object who, String? change) {}
}

/// Runs [hook]; if it throws, nothing happens (the recorder measures, it
/// never decides).
T? quietly<T>(T Function() hook) {
  try {
    return hook();
  } catch (_) {
    return null;
  }
}

/// A recorder that is on, reached so that nothing it throws reaches the
/// app: every hook, and every mark a hook hands back.
final class GuardedRecorder implements PerfRecorder {
  GuardedRecorder(this.inner);

  final PerfRecorder inner;

  @override
  bool get on => quietly(() => inner.on) ?? false;

  @override
  HttpMark? httpQueued() => switch (quietly(inner.httpQueued)) {
    final HttpMark mark => _GuardedHttpMark(mark),
    null => null,
  };

  @override
  RequestMark? playerRequestStarted() =>
      switch (quietly(inner.playerRequestStarted)) {
        final RequestMark mark => _GuardedRequestMark(mark),
        null => null,
      };

  @override
  void voteRoute(VoteRoute route, {required bool lock}) =>
      quietly(() => inner.voteRoute(route, lock: lock));

  @override
  void tapLost(PlayerTap kind) => quietly(() => inner.tapLost(kind));

  @override
  void tapLanded(PlayerTap kind) => quietly(() => inner.tapLanded(kind));

  @override
  void broke(BrokeWhere where, BrokeWhat what) =>
      quietly(() => inner.broke(where, what));

  @override
  void socketMessage(String url, Object? message) =>
      quietly(() => inner.socketMessage(url, message));

  @override
  void socketState(String url, Enum state) =>
      quietly(() => inner.socketState(url, state));

  @override
  void screen(Object place) => quietly(() => inner.screen(place));

  @override
  void waitingShown() => quietly(inner.waitingShown);

  @override
  void waitingGone() => quietly(inner.waitingGone);

  @override
  void moving(Object who, String? change) =>
      quietly(() => inner.moving(who, change));
}

final class _GuardedHttpMark implements HttpMark {
  _GuardedHttpMark(this.inner);

  final HttpMark inner;

  @override
  void left(RequestOptions? options) => quietly(() => inner.left(options));

  @override
  void arrived(int status, Map<String, List<String>> headers) =>
      quietly(() => inner.arrived(status, headers));

  /// The app gets [sent] itself, its own answer or failure. The recorder
  /// watches it beside the app (its listener comes first, so it still sees
  /// the answer before the app uses it), and whatever that watching throws,
  /// now or when the answer comes, is dropped.
  @override
  Future<T> watch<T>(Future<T> sent) {
    quietly(() => inner.watch(sent).then<void>((_) {}, onError: (_) {}));
    return sent;
  }
}

final class _GuardedRequestMark implements RequestMark {
  _GuardedRequestMark(this.inner);

  final RequestMark inner;

  @override
  void applied() => quietly(inner.applied);
}
