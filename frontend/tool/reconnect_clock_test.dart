// Run via flutter test --dart-define=ENV=dev tool/reconnect_clock_test.dart.
// Client-only lower bounds, real VM timers, no network. Start a silent
// connection at the worst point, immediately after a successful frame.
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';
import 'package:midnight_village/core/websocket/websocket_channel.dart';
import 'package:mocktail/mocktail.dart';
import '../test/helpers/mock_websocket.dart';

class _Tokens extends Mock implements TokenStorage {}

void main() {
  for (final silent in [false, true]) {
    test(silent ? 'silence' : 'explicit close', () async {
      final tokens = _Tokens();
      when(() => tokens.accessToken).thenAnswer((_) async => 'jwt');
      final samples = await Future.wait(
        List.generate(100, (i) async {
          late MockWebSocketChannel wire;
          final ws = ReconnectingWebSocket(
            url: 'ws://localhost/ws/game/$i/',
            tokenStorage: tokens,
            channelFactory: (_) =>
                wire = MockWebSocketChannel(acceptsSends: true),
          );
          await ws.connect();
          final down = ws.connectionState.firstWhere(
            (s) => s == WebSocketConnectionState.disconnected,
          );
          final up = ws.connectionState.firstWhere(
            (s) => s == WebSocketConnectionState.connected,
          );
          final watch = Stopwatch()..start();
          if (silent) {
            ws.probeWhenQuiet = true;
          } else {
            unawaited(wire.close());
          }
          await down;
          final loss = watch.elapsedMicroseconds;
          await up;
          final reopened = watch.elapsedMicroseconds;
          ws.dispose();
          return (loss, reopened);
        }),
      );
      for (final metric in ['loss', 'reopened']) {
        final values =
            samples.map((e) => metric == 'loss' ? e.$1 : e.$2).toList()..sort();
        // ignore: avoid_print
        print(
          'silent=$silent $metric microseconds n=100 p50=${values[49]} p95=${values[94]} max=${values.last}',
        );
      }
    });
  }
}
