import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/presentation/stage_seconds.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/live_game_setup.dart';

// The seconds a countdown shows are the server's, whatever the phone's own
// clock says (issue 15). The server stamps every `/me/` answer with its time
// (`Server-Now`, an older server only `Date`); the phone keeps it as an offset
// from its own clock (`ServerClock`), never its own reading. So a phone whose
// clock is minutes ahead, minutes behind or years off shows the same number as
// one that is right. `Countdown` (every countdown on 05, 06, 08 and 09) shows
// exactly `secondsFor(untilServer(deadline))`, which is what is read here.

void main() {
  final me = recordedMe('me_choose_prompt_seer');
  final deadline = DateTime.parse(me['deadline'] as String);

  /// The seconds a countdown shows on a phone whose clock reads [phone],
  /// when the server answered `/me/` at [server].
  Future<int> shown({required DateTime phone, DateTime? server}) async {
    final setup = LiveGameSetup.create(me, clock: () => phone);
    addTearDown(setup.dispose);
    setup.answerMe(me, serverDate: server);
    await setup.load();
    return Countdown.secondsFor(setup.notifier.untilServer(deadline));
  }

  // The server answered with 20 s of the stage left.
  final server = deadline.subtract(const Duration(seconds: 20));

  for (final (name, phone) in [
    ('right', server),
    ('7 minutes ahead', server.add(const Duration(minutes: 7))),
    ('7 minutes behind', server.subtract(const Duration(minutes: 7))),
    (
      'past the deadline by its own reckoning',
      deadline.add(const Duration(hours: 3)),
    ),
    ('years off', DateTime.utc(2030)),
  ]) {
    test(
      'a phone whose clock is $name shows the server\'s 20 seconds',
      () async {
        expect(await shown(phone: phone, server: server), 20);
      },
    );
  }

  test('the server past the deadline shows 0 on a phone that thinks there is '
      'time left', () async {
    final seconds = await shown(
      phone: deadline.subtract(const Duration(minutes: 5)),
      server: deadline.add(const Duration(seconds: 2)),
    );
    expect(seconds, 0);
  });

  test('an answer with no readable time falls back to the phone\'s own clock: '
      'the only case it is used', () async {
    final seconds = await shown(
      phone: deadline.subtract(const Duration(seconds: 12)),
    );
    expect(seconds, 12);
  });

  group('the live host holds Date 15 s', () {
    final night = (ContractSamples.map('ws/game/me_night')['me'] as Map)
        .cast<String, dynamic>();
    final talk = (ContractSamples.map('ws/game/me_talk')['me'] as Map)
        .cast<String, dynamic>();
    const held = Duration(seconds: 15);
    const trip = Duration(milliseconds: 300);

    /// The seconds shown by a phone (its clock 7 minutes ahead) that opens
    /// the app when [left] of [stage] is left; [now] is the answer's
    /// `Server-Now`, given when the request arrived.
    Future<int> opened(
      Map<String, dynamic> stage,
      Duration left, {
      String? Function(DateTime arrived)? now,
    }) async {
      final ends = DateTime.parse(stage['deadline'] as String);
      final server = ends.subtract(left);
      final setup = LiveGameSetup.create(
        stage,
        clock: () => server.add(const Duration(minutes: 7)),
      );
      addTearDown(setup.dispose);
      setup.answerMe(
        stage,
        serverDate: server.subtract(held),
        now: now?.call(server.subtract(trip)),
      );
      await setup.load();
      return Countdown.secondsFor(setup.notifier.untilServer(ends));
    }

    /// The seconds shown then by a phone that was there as [talk] opened.
    Future<int> stayed(Duration left) async {
      final start = DateTime.parse(talk['stage_started_at'] as String);
      final ends = DateTime.parse(talk['deadline'] as String);
      var server = start.subtract(const Duration(seconds: 7));
      final setup = LiveGameSetup.create(night, clock: () => server);
      addTearDown(setup.dispose);
      setup.answerMe(night, serverDate: server.subtract(held));
      await setup.load();
      server = start.add(const Duration(milliseconds: 200));
      setup.ws.addServerEvent(jsonEncode({'type': 'me', 'me': talk}));
      await setup.settle();
      server = ends.subtract(left);
      return Countdown.secondsFor(setup.notifier.untilServer(ends));
    }

    const left = Duration(seconds: 40, milliseconds: 500);

    test('a phone that reloads mid-stage shows the second the phone that '
        'stayed shows', () async {
      expect(await stayed(left), 41);
      expect(await opened(talk, left, now: serverNow), 41);
    });

    test('from an older server, or with a header that cannot be read, it has '
        'the Date alone', () async {
      expect(await opened(talk, left), 56);
      expect(await opened(talk, left, now: (_) => 'soon'), 56);
    });

    test('the first stage, which no pushed view opens, is right from its '
        'first read', () async {
      final look = recordedMe('me_look_stage');
      const left = Duration(seconds: 23, milliseconds: 500);
      expect(await opened(look, left, now: serverNow), 24);
      expect(await opened(look, left), 30, reason: 'the whole stage, by Date');
    });
  });
}
