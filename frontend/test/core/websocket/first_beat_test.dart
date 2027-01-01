import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/core/websocket/open_socket.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';
import 'package:midnight_village/core/websocket/reopen_on_network_return.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/game_events.dart';
import '../../helpers/mock_websocket.dart';
import '../../helpers/timer_control.dart';

// The app's own sockets, as it opens them (`socketOpenerProvider`): the
// server's first beat comes as a connection opens, so one that opens and
// hears nothing is dead, whether or not this phone ever heard a beat.

final _beat = GameEvents.lobbyBeat(rev: 1, every: 5.0);

class _Tokens extends Mock implements TokenStorage {}

void main() {
  late List<MockWebSocketChannel> channels;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    ReconnectingWebSocket.forgetTheBeat();
    addTearDown(ReconnectingWebSocket.forgetTheBeat);
    channels = [];
  });

  ReconnectingWebSocket open(TimerControl control) {
    final tokens = _Tokens();
    when(() => tokens.accessToken).thenAnswer((_) async => 'jwt');
    final container = ProviderContainer(
      overrides: [
        networkReturnsProvider.overrideWithValue(const Stream.empty()),
        webSocketChannelsProvider.overrideWithValue(
          (_) => (channels..add(MockWebSocketChannel())).last,
        ),
      ],
    );
    final ws = container.read(socketOpenerProvider)(
      tokens,
      SocketPath.lobby('ABC123'),
      at: () => 'waiting',
    );
    control.flushMicrotasks();
    return ws;
  }

  testWithTimerControl('the phone\'s first socket opens and its line dies '
      'before any beat: noticed, and opened again', (control) {
    final ws = open(control);
    expect(channels, hasLength(1));
    control.advanceBy(const Duration(seconds: 13));
    expect(channels, hasLength(2));
    expect(channels.first.isClosed, isTrue);
    channels.last.addServerEvent(_beat);
    control.advanceBy(const Duration(seconds: 10));
    expect(channels, hasLength(2), reason: 'this one is heard');
    ws.dispose();
  });

  testWithTimerControl('a server that sends no beats at all: opened again '
      'twice, then believed, however quiet', (control) {
    final ws = open(control);
    control.advanceBy(const Duration(seconds: 40));
    expect(channels, hasLength(3));
    control.advanceBy(const Duration(minutes: 10));
    expect(channels, hasLength(3));
    ws.dispose();
  });

  testWithTimerControl('the first beat comes late on a slow line: the socket '
      'is left as it is', (control) {
    final ws = open(control);
    control.advanceBy(const Duration(seconds: 6));
    channels.single.addServerEvent(_beat);
    control.advanceBy(const Duration(seconds: 12));
    expect(channels, hasLength(1));
    ws.dispose();
  });

  testWithTimerControl('a line goes silent between beats: opened again as '
      'the silence is noticed, with no wait on top', (control) {
    final ws = open(control);
    channels.single.addServerEvent(_beat);
    control.advanceBy(const Duration(seconds: 12));
    expect(channels, hasLength(1));
    control.advanceBy(const Duration(milliseconds: 600));
    expect(channels, hasLength(2));
    ws.dispose();
  });

  testWithTimerControl('hidden before the first beat, and back: the silence '
      'is watched again', (control) {
    final ws = open(control);
    ws
      ..pause()
      ..verify();
    control.advanceBy(const Duration(seconds: 13));
    expect(channels, hasLength(2));
    ws.dispose();
  });

  testWithTimerControl('one line death silences the lobby\'s and the game\'s '
      'sockets together, and the next ones too: each is opened again', (
    control,
  ) {
    final both = [open(control), open(control)];
    for (final channel in channels) {
      channel.addServerEvent(_beat);
    }
    control.advanceBy(const Duration(seconds: 13));
    expect(channels, hasLength(4));
    control.advanceBy(const Duration(seconds: 13));
    expect(channels, hasLength(6));
    control.advanceBy(const Duration(seconds: 13));
    expect(channels, hasLength(8));
    for (final ws in both) {
      ws.dispose();
    }
  });

  testWithTimerControl('accepted and closed at once, twice: no silence, so '
      'the next one is still watched', (control) {
    final ws = open(control);
    for (var i = 0; i < 2; i++) {
      channels.last.close();
      control.advanceBy(const Duration(seconds: 2));
    }
    expect(channels, hasLength(3));
    control.advanceBy(const Duration(seconds: 13));
    expect(channels, hasLength(4));
    ws.dispose();
  });

  testWithTimerControl('a server believed to send no beats: the next socket '
      'is left alone, and the network\'s return asks for a beat again, twice '
      'at most', (control) {
    final first = open(control);
    control.advanceBy(const Duration(seconds: 40));
    first.dispose();
    channels.clear();
    final ws = open(control);
    control.advanceBy(const Duration(minutes: 10));
    expect(channels, hasLength(1));
    ws.networkReturned();
    control.advanceBy(const Duration(seconds: 13));
    expect(channels, hasLength(3), reason: 'the new one was silent');
    control.advanceBy(const Duration(minutes: 10));
    expect(channels, hasLength(4), reason: 'believed again');
    ws.dispose();
  });
}
