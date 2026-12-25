import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/contract/server_json.dart';
import '../../helpers/forgotten_phone.dart';
import '../../helpers/mock_http_client.dart';
import '../../helpers/mock_websocket.dart';
import '../../helpers/sleeping_table.dart';
import '../../helpers/timer_control.dart';

/// A server that takes a line and closes it again at once, for a phone with
/// no seat (4004): it opened, and is no better than one that did not.

class _Tokens extends Mock implements TokenStorage {
  @override
  Future<String?> get accessToken async => null;
}

const _second = Duration(seconds: 1);

/// The seconds between one dialling and the next, each line [living] for as
/// long as it says before the server closes it.
List<int> _waits(
  TimerControl control, {
  required int lines,
  required void Function(int line, MockWebSocketChannel channel) living,
}) {
  var time = DateTime(2026);
  final at = <DateTime>[];
  final socket = ReconnectingWebSocket(
    url: 'ws://localhost:8000/ws/lobby/$sleepyCode/',
    tokenStorage: _Tokens(),
    now: () => time,
    channelFactory: (_) {
      final channel = MockWebSocketChannel();
      living(at.length, channel);
      at.add(time);
      return channel;
    },
  );
  unawaited(socket.connect());
  control.flushMicrotasks();
  while (at.length < lines) {
    time = time.add(const Duration(milliseconds: 100));
    control.advanceBy(const Duration(milliseconds: 100));
  }
  socket.dispose();
  return [
    for (var i = 1; i < at.length; i++)
      at[i].difference(at[i - 1]).inMilliseconds ~/ 1000,
  ];
}

void _closes(MockWebSocketChannel channel, Duration after, [int? code]) =>
    Timer(after, () => unawaited(channel.close(code)));

void main() {
  const atOnce = Duration(milliseconds: 50);

  testWithTimerControl('closed at once, again and again: it waits longer, as '
      'for lines that do not open', (control) {
    final waits = _waits(
      control,
      lines: 6,
      living: (_, channel) => _closes(channel, atOnce, 4004),
    );
    expect(waits, [1, 2, 2, 2, 2]);
  });

  testWithTimerControl('a line that has stood for a while and drops is '
      'dialled again after a second', (control) {
    final waits = _waits(
      control,
      lines: 5,
      living: (line, channel) =>
          _closes(channel, line == 2 ? _second * 5 : atOnce),
    );
    expect(waits, [1, 2, 5 + 1, 2]);
  });

  testWithTimerControl('so is one that has brought a message', (control) {
    final waits = _waits(
      control,
      lines: 5,
      living: (line, channel) {
        if (line == 2) {
          Timer(
            atOnce,
            () => channel.addServerEvent({'type': 'beat', 'every': 4}),
          );
        }
        _closes(channel, atOnce * 2);
      },
    );
    expect(waits, [1, 2, 1, 2]);
  });

  /// The lines of a phone at the waiting table whose server closes each with
  /// 4004, in the minute that begins with the first.
  Future<List<String>> aMinute(
    WidgetTester tester, {
    required void Function(ForgottenPhone phone) reads,
  }) async {
    final phone = ForgottenPhone(tester, player: 1)..answerTable();
    await phone.start();
    expect(phone.lines, hasLength(1));
    reads(phone);
    phone.closesWith = (_) => 4004;
    unawaited(phone.lines.single.channel.close(4004));
    await phone.pass(const Duration(minutes: 1));
    final names = [for (final line in phone.lines.skip(1)) line.name];
    await phone.close();
    return names;
  }

  testWidgets('no seat, and the reads say so: no line is dialled for it', (
    tester,
  ) async {
    final lines = await aMinute(
      tester,
      reads: (phone) => phone.http
        ..answer('GET', '/me/table/', serverMyTable())
        ..answer('GET', '/lobbies/$sleepyCode/', {
          'detail': 'Not found.',
        }, status: 404),
    );
    expect(lines.length, lessThan(3), reason: '$lines');
  });

  testWidgets('no seat, and the reads do not say so', (tester) async {
    final lines = await aMinute(tester, reads: (_) {});
    expect(lines.length, inInclusiveRange(25, 31), reason: '$lines');
  });
}
