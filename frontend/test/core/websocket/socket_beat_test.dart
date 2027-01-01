import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';
import 'package:midnight_village/core/websocket/websocket_channel.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/game_events.dart';
import '../../helpers/mock_websocket.dart';
import '../../helpers/timer_control.dart';

// A socket can look open and be dead (a phone that slept, a network that
// changed under it): it then hears nothing and says nothing. The server's
// heartbeat sends every socket a frame (`beat`) as it opens and on time; once
// this server is known to beat, a socket that hears no frame for about two
// beats and a half is opened again, and opening again reads everything its
// screen depends on.

class _Tokens extends Mock implements TokenStorage {}

typedef _State = WebSocketConnectionState;

void main() {
  late _Tokens tokens;
  late List<MockWebSocketChannel> channels;
  // The wall clock the socket compares on resume: moved by hand, so a test
  // can let time pass with no timer running (a phone asleep).
  late DateTime wall;

  setUp(() {
    ReconnectingWebSocket.forgetTheBeat();
    tokens = _Tokens();
    channels = [];
    wall = DateTime.utc(2026, 11, 28, 20);
    when(() => tokens.accessToken).thenAnswer((_) async => 'jwt');
  });

  ReconnectingWebSocket socket({bool expectsBeat = false}) =>
      ReconnectingWebSocket(
        url: 'ws://localhost:8000/ws/game/123/',
        tokenStorage: tokens,
        expectsBeat: expectsBeat,
        now: () => wall,
        channelFactory: (_) {
          final channel = MockWebSocketChannel();
          channels.add(channel);
          return channel;
        },
      );

  ({ReconnectingWebSocket ws, List<_State> states, List<dynamic> heard}) open(
    TimerControl control, {
    bool expectsBeat = false,
  }) {
    final ws = socket(expectsBeat: expectsBeat);
    final states = <_State>[];
    final heard = <dynamic>[];
    ws.connectionState.listen(states.add);
    ws.stream.listen(heard.add);
    unawaited(ws.connect());
    control.flushMicrotasks();
    return (ws: ws, states: states, heard: heard);
  }

  /// [time] passes on the wall clock and the timers alike (the app awake).
  void awake(TimerControl control, Duration time) {
    wall = wall.add(time);
    control.advanceBy(time);
  }

  testWithTimerControl('an older server that never beats: "connected" is '
      'believed as it is, however quiet the socket', (control) {
    final s = open(control);
    awake(control, const Duration(minutes: 5));
    expect(s.states, [_State.connecting, _State.connected]);
    expect(channels, hasLength(1));
    expect(s.ws.verify(), isFalse);
    s.ws.dispose();
  });

  testWithTimerControl('a beat is passed on (the screens read its token)', (
    control,
  ) {
    final s = open(control);
    channels.single.addServerEvent(GameEvents.beat());
    control.flushMicrotasks();
    expect(s.heard, [GameEvents.beat()]);
    s.ws.dispose();
  });

  testWithTimerControl('a socket that keeps hearing its beats stays up', (
    control,
  ) {
    final s = open(control);
    for (var i = 0; i < 8; i++) {
      channels.single.addServerEvent(GameEvents.beat());
      awake(control, const Duration(seconds: 15));
    }
    expect(s.states, [_State.connecting, _State.connected]);
    s.ws.dispose();
  });

  testWithTimerControl('silent past two beats and a half: dropped and opened '
      'again (and opening again is what reads everything)', (control) {
    final s = open(control);
    channels.single.addServerEvent(GameEvents.beat());
    awake(control, const Duration(seconds: 36));
    expect(s.states.last, _State.connected, reason: 'not yet');
    awake(control, const Duration(seconds: 2));
    expect(s.states.sublist(2, 4), [_State.disconnected, _State.reconnecting]);
    expect(channels.first.isClosed, isTrue, reason: 'the dead one is closed');
    awake(control, const Duration(seconds: 1));
    control.flushMicrotasks();
    expect(channels, hasLength(2));
    expect(s.states.last, _State.connected);
    s.ws.dispose();
  });

  testWithTimerControl('a socket opened after the server was heard beating '
      'must beat too: one that never does is opened again', (control) {
    final first = open(control);
    channels.single.addServerEvent(GameEvents.beat());
    first.ws.dispose();
    final second = open(control);
    awake(control, const Duration(seconds: 38));
    expect(second.states, contains(_State.reconnecting));
    second.ws.dispose();
  });

  testWithTimerControl('two connections in a row with no beat at all (a '
      'rollback, an older instance): the beat is forgotten, so the socket is '
      'believed again rather than dropped every 40 s', (control) {
    final s = open(control);
    channels.single.addServerEvent(GameEvents.beat()); // learned
    s.ws.dispose();
    final later = open(control);
    awake(control, const Duration(seconds: 38)); // beatless: dropped
    awake(control, const Duration(seconds: 2)); // the next connection opens
    control.flushMicrotasks();
    expect(channels, hasLength(3));
    awake(control, const Duration(seconds: 38)); // beatless again: dropped
    awake(control, const Duration(seconds: 2));
    control.flushMicrotasks();
    final opened = channels.length;
    awake(control, const Duration(minutes: 5));
    expect(channels, hasLength(opened), reason: 'no beat expected any more');
    expect(later.states.last, _State.connected);
    later.ws.dispose();
  });

  testWithTimerControl('the app comes back after its phone slept (the wall '
      'clock moved, no timer ran): the socket is reopened at once, with no '
      '"reconnecting" and no backoff', (control) {
    final s = open(control);
    channels.single.addServerEvent(GameEvents.beat());
    s.ws.pause();
    wall = wall.add(const Duration(minutes: 5)); // asleep: timers stood still
    expect(s.ws.verify(), isTrue);
    control.flushMicrotasks();
    expect(s.states.sublist(2), [
      _State.disconnected,
      _State.connecting,
      _State.connected,
    ]);
    expect(channels, hasLength(2));
    expect(channels.first.isClosed, isTrue);
    s.ws.dispose();
  });

  testWithTimerControl('the app comes back to a socket that is hearing its '
      'beats: nothing is done, and the watchdog goes on from the clock', (
    control,
  ) {
    final s = open(control);
    channels.single.addServerEvent(GameEvents.beat());
    awake(control, const Duration(seconds: 10));
    s.ws.pause();
    expect(s.ws.verify(), isFalse);
    expect(s.states, [_State.connecting, _State.connected]);
    awake(control, const Duration(seconds: 28)); // 38 s since the last frame
    expect(s.states, contains(_State.reconnecting), reason: 'still watched');
    s.ws.dispose();
  });

  testWithTimerControl('the app comes back to a connection still opening from '
      'before its phone slept: a new one is opened at once, not after the '
      'dead one gives up', (control) {
    final ws = ReconnectingWebSocket(
      url: 'ws://localhost:8000/ws/game/123/',
      tokenStorage: tokens,
      now: () => wall,
      channelFactory: (_) {
        channels.add(
          MockWebSocketChannel(
            opens: channels.isEmpty ? Completer<void>().future : null,
          ),
        );
        return channels.last;
      },
    );
    final states = <_State>[];
    ws.connectionState.listen(states.add);
    unawaited(ws.connect());
    control.flushMicrotasks();
    ws.pause();
    wall = wall.add(const Duration(minutes: 5)); // asleep: timers stood still

    expect(ws.verify(), isFalse, reason: 'the screen reads for itself');
    control.flushMicrotasks();
    expect(channels, hasLength(2));
    expect(channels.first.isClosed, isTrue);
    expect(states.last, _State.connected);
    control.advanceBy(const Duration(seconds: 11)); // the dead one gives up
    expect(channels, hasLength(2));
    expect(states.last, _State.connected);
    ws.dispose();
  });

  testWithTimerControl('the app comes back to a connection that has only just '
      'started opening: it is left to open', (control) {
    final opens = Completer<void>();
    final ws = ReconnectingWebSocket(
      url: 'ws://localhost:8000/ws/game/123/',
      tokenStorage: tokens,
      now: () => wall,
      channelFactory: (_) =>
          (channels..add(MockWebSocketChannel(opens: opens.future))).last,
    );
    unawaited(ws.connect());
    control.flushMicrotasks();
    ws.pause();
    wall = wall.add(const Duration(milliseconds: 300));
    expect(ws.verify(), isFalse);
    control.flushMicrotasks();
    expect(channels, hasLength(1));
    expect(channels.single.isClosed, isFalse);
    ws.dispose();
  });

  for (final (away, dead) in [(9, false), (11, true), (300, true)]) {
    testWithTimerControl('the app comes back after $away s to a socket that '
        'never heard a beat: ${dead ? 'reopened, and said so' : 'left'}', (
      control,
    ) {
      final s = open(control, expectsBeat: true);
      s.ws.pause();
      wall = wall.add(Duration(seconds: away));
      expect(s.ws.verify(), dead);
      control.advanceBy(const Duration(milliseconds: 1));
      expect(channels, hasLength(dead ? 2 : 1));
      expect(s.states, isNot(contains(_State.reconnecting)));
      s.ws.dispose();
    });
  }

  testWithTimerControl('a server believed to send no beats, and the app comes '
      'back: a beat is expected again, for two silences at most', (control) {
    final s = open(control, expectsBeat: true);
    for (var second = 0; second < 300; second++) {
      awake(control, const Duration(seconds: 1));
    }
    expect(channels, hasLength(3), reason: 'believed');
    s.ws.pause();
    expect(s.ws.verify(), isTrue);
    awake(control, const Duration(seconds: 13));
    expect(channels, hasLength(5));
    awake(control, const Duration(minutes: 5));
    expect(channels, hasLength(6), reason: 'believed again');
    s.ws.dispose();
  });

  testWithTimerControl('while the app is hidden nothing watches the silence', (
    control,
  ) {
    final s = open(control);
    channels.single.addServerEvent(GameEvents.beat());
    s.ws.pause();
    awake(control, const Duration(minutes: 3));
    expect(s.states, [_State.connecting, _State.connected]);
    s.ws.dispose();
  });

  testWithTimerControl('a connection being reopened passes nothing more on '
      '(not even before the new one starts)', (control) {
    final lingering = _Lingering();
    final ws = ReconnectingWebSocket(
      url: 'ws://localhost:8000/ws/game/123/',
      tokenStorage: tokens,
      now: () => wall,
      channelFactory: (_) => channels.isEmpty
          ? (channels..add(lingering)).last
          : (channels..add(MockWebSocketChannel())).last,
    );
    final heard = <dynamic>[];
    ws.stream.listen(heard.add);
    unawaited(ws.connect());
    control.flushMicrotasks();
    lingering.addServerEvent(GameEvents.beat());
    wall = wall.add(const Duration(minutes: 1));
    heard.clear();
    expect(ws.verify(), isTrue); // reopening: the old one is being dropped
    lingering.addServerEvent(GameEvents.beat()); // it still delivers
    control.flushMicrotasks();
    expect(heard, isEmpty);
    ws.dispose();
  });

  group('the network returns, or is another one', () {
    testWithTimerControl('a socket that looks open is opened again at once, '
        'however lately it was heard', (control) {
      final s = open(control);
      channels.single.addServerEvent(GameEvents.beat());
      awake(control, const Duration(seconds: 3));
      s.ws.networkReturned();
      control.flushMicrotasks();
      expect(channels, hasLength(2));
      expect(channels.first.isClosed, isTrue);
      expect(s.states.sublist(2), [
        _State.disconnected,
        _State.connecting,
        _State.connected,
      ]);
      s.ws.dispose();
    });

    testWithTimerControl('one still opening is replaced at once', (control) {
      final ws = ReconnectingWebSocket(
        url: 'ws://localhost:8000/ws/game/123/',
        tokenStorage: tokens,
        now: () => wall,
        channelFactory: (_) {
          final opens = channels.isEmpty ? Completer<void>().future : null;
          return (channels..add(MockWebSocketChannel(opens: opens))).last;
        },
      );
      final states = <_State>[];
      ws.connectionState.listen(states.add);
      unawaited(ws.connect());
      control.flushMicrotasks();
      ws.networkReturned();
      control.flushMicrotasks();
      expect(channels, hasLength(2));
      expect(channels.first.isClosed, isTrue);
      expect(states.last, _State.connected);
      ws.dispose();
    });

    testWithTimerControl('one waiting to be tried again is tried now, and '
        'once', (control) {
      final s = open(control);
      channels.single.close();
      control.flushMicrotasks();
      expect(s.states.last, _State.connected);
      channels.last.close();
      control.flushMicrotasks();
      expect(s.states.last, _State.reconnecting);
      s.ws.networkReturned();
      control.flushMicrotasks();
      expect(s.states.last, _State.connected);
      awake(control, const Duration(seconds: 5));
      expect(channels, hasLength(3));
      s.ws.dispose();
    });

    testWithTimerControl('while the app is hidden: opened again as it comes '
        'back, however short the while', (control) {
      final s = open(control);
      channels.single.addServerEvent(GameEvents.beat());
      s.ws.pause();
      s.ws.networkReturned();
      control.flushMicrotasks();
      expect(channels, hasLength(1), reason: 'nothing is opened while hidden');
      wall = wall.add(const Duration(seconds: 3));
      expect(s.ws.verify(), isTrue);
      control.flushMicrotasks();
      expect(channels, hasLength(2));
      s.ws.dispose();
    });

    testWithTimerControl('while the app is hidden, and a frame still came: '
        'the socket lives, and is left as it is', (control) {
      final s = open(control);
      channels.single.addServerEvent(GameEvents.beat());
      s.ws.pause();
      s.ws.networkReturned();
      channels.single.addServerEvent(GameEvents.beat());
      expect(s.ws.verify(), isFalse);
      expect(channels, hasLength(1));
      s.ws.dispose();
    });

    testWithTimerControl('several times in a moment: the sockets it replaced '
        'before their first beat do not end the watch on the silence', (
      control,
    ) {
      final s = open(control);
      channels.single.addServerEvent(GameEvents.beat());
      for (var i = 0; i < 4; i++) {
        s.ws.networkReturned();
        awake(control, const Duration(milliseconds: 100));
      }
      expect(channels, hasLength(5));
      expect(channels.where((c) => !c.isClosed), hasLength(1));
      awake(control, const Duration(seconds: 45));
      expect(channels.length, greaterThan(5), reason: 'silent: opened again');
      s.ws.dispose();
    });

    testWithTimerControl('while the app is hidden and its socket has only '
        'begun to open: replaced as it comes back', (control) {
      final ws = ReconnectingWebSocket(
        url: 'ws://localhost:8000/ws/game/123/',
        tokenStorage: tokens,
        now: () => wall,
        channelFactory: (_) {
          final opens = channels.isEmpty ? Completer<void>().future : null;
          return (channels..add(MockWebSocketChannel(opens: opens))).last;
        },
      );
      unawaited(ws.connect());
      control.flushMicrotasks();
      ws
        ..pause()
        ..networkReturned()
        ..verify();
      control.flushMicrotasks();
      expect(channels, hasLength(2));
      expect(channels.first.isClosed, isTrue);
      ws.dispose();
    });

    testWithTimerControl('after it is disposed: nothing', (control) {
      final s = open(control);
      s.ws.dispose();
      s.ws.networkReturned();
      control.flushMicrotasks();
      expect(channels, hasLength(1));
    });
  });
}

/// A channel that goes on delivering after it is told to close (the moment
/// between a close and the connection's end).
class _Lingering extends MockWebSocketChannel {
  @override
  Future<void> close([int? code, String? reason]) async {}
}
