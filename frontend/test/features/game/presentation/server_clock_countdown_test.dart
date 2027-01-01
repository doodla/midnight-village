import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/live_game_setup.dart';
import '../../../helpers/shell_setup.dart' show ShellSetup;

// The seconds a countdown shows are the server's, whatever the phone's own
// clock says (issue 15). The server stamps every `/me/` answer with its time
// (`Server-Now`, an older server only `Date`); the phone keeps it as an offset
// from its own clock (`ServerClock`), never its own reading. So a phone whose
// clock is minutes ahead, minutes behind or years off shows the same number as
// one that is right. `Countdown` (every countdown on 05, 06, 08 and 09) counts
// `secondsFor(untilServer(deadline))`, which most tests here read. A clock on
// screen never counts back up, so a number once too low stays, and one that is
// not known is not drawn: the last group reads the number drawn.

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
    return Countdown.secondsFor(setup.notifier.untilServer(deadline)!);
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
      return Countdown.secondsFor(setup.notifier.untilServer(ends)!);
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
      return Countdown.secondsFor(setup.notifier.untilServer(ends)!);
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

  group('the number on screen, 20 s before the end of a stage of 120 s', () {
    final vote = recordedMe('me_voting_unpicked');
    final ends = DateTime.parse(vote['deadline'] as String);
    final server = ends.subtract(const Duration(seconds: 20));
    final night = recordedMe('me_choose_prompt_seer');

    /// The seconds the banner draws; null: no number.
    int? drawn(WidgetTester tester) {
      final texts = tester.widgetList<Text>(
        find.descendant(
          of: find.byType(ClockBanner),
          matching: find.byType(Text),
        ),
      );
      for (final text in texts) {
        final said = text.data ?? text.textSpan!.toPlainText();
        final time = RegExp(r'^(?:(\d+):)?(\d+)(?: s)?$').firstMatch(said);
        if (time == null) continue;
        return int.parse(time.group(1) ?? '0') * 60 + int.parse(time.group(2)!);
      }
      return null;
    }

    /// The app opened on a phone whose clock is [ahead] of the server's, its
    /// first `/me/` held; [now] is that answer's `Server-Now`, [at] what it
    /// says.
    Future<ShellSetup> open(
      WidgetTester tester,
      Duration ahead, {
      String? now,
      Map<String, dynamic>? at,
    }) async {
      final s = await ShellSetup.pump(
        tester,
        at ?? vote,
        clock: server.add(ahead),
        holdMe: true,
        before: (s) => s.answerMe(at ?? vote, now: now),
      );
      await s.settle(tester);
      return s;
    }

    Future<void> view(WidgetTester tester, ShellSetup s) async {
      s.ws.addServerEvent(jsonEncode({'type': 'me', 'me': vote}));
      await s.settle(tester);
    }

    Future<void> read(WidgetTester tester, ShellSetup s) async {
      s.meReplies!.release();
      await s.settle(tester);
    }

    for (final (name, ahead, byItsOwn) in [
      ('right', Duration.zero, 20),
      ('5 s ahead', const Duration(seconds: 5), 15),
      ('7 minutes ahead', const Duration(minutes: 7), 0),
      ('5 s behind', const Duration(seconds: -5), 25),
      ('7 minutes behind', const Duration(minutes: -7), 120),
    ]) {
      testWidgets('a phone whose clock is $name, the socket\'s view first: '
          'no number until the read, then 20', (tester) async {
        final s = await open(tester, ahead, now: serverNow(server));
        await view(tester, s);
        expect(drawn(tester), isNull);
        await read(tester, s);
        expect(drawn(tester), 20);
        await s.close(tester);
      });

      testWidgets('a phone whose clock is $name, the read first: 20, and the '
          'view changes nothing', (tester) async {
        final s = await open(tester, ahead, now: serverNow(server));
        await read(tester, s);
        expect(drawn(tester), 20);
        await view(tester, s);
        expect(drawn(tester), 20);
        await s.close(tester);
      });

      testWidgets('a phone whose clock is $name, an answer with no time on '
          'it: its own clock counts from that answer on', (tester) async {
        final s = await open(tester, ahead);
        await view(tester, s);
        expect(drawn(tester), isNull);
        await read(tester, s);
        expect(drawn(tester), byItsOwn);
        await s.close(tester);
      });

      testWidgets('a phone whose clock is $name, a first read that fails: no '
          'number until one answers, then 20', (tester) async {
        final s = await open(tester, ahead, now: serverNow(server));
        await view(tester, s);
        s.meReplies!.lose();
        await s.settle(tester);
        expect(drawn(tester), isNull);
        await read(tester, s);
        expect(drawn(tester), 20);
        await s.close(tester);
      });
    }

    testWidgets('the banner without the number is the untimed stage\'s: no '
        'candle, and nothing moves as they come', (tester) async {
      List<Rect> places() => [
        for (final of in [
          find.byType(ClockBanner),
          find.text(VoteCopy.headline),
          find.byKey(const ValueKey(ClockCandlePart.slot)),
        ])
          tester.getRect(of),
      ];
      final s = await open(tester, Duration.zero, now: serverNow(server));
      await view(tester, s);
      // The wait's own banner has faded out.
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(ClockCandle), findsNothing);
      final without = places();
      await read(tester, s);
      expect(drawn(tester), 20);
      expect(find.byType(ClockCandle), findsOneWidget);
      expect(places(), without);
      await s.close(tester);
    });

    testWidgets('a screen reader is told no time until it is known', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final time = find.bySemanticsLabel(RegExp(r'\d:\d\d|\d s\b'));
      final s = await open(tester, Duration.zero, now: serverNow(server));
      await view(tester, s);
      expect(time, findsNothing);
      await read(tester, s);
      expect(time, findsOneWidget);
      expect(find.bySemanticsLabel(ClockBanner.format(20)), findsOneWidget);
      semantics.dispose();
      await s.close(tester);
    });

    testWidgets('a phone that had an answer shows the number of a view pushed '
        'as its stage opens at once', (tester) async {
      final opens = DateTime.parse(vote['stage_started_at'] as String);
      final s = await open(
        tester,
        opens.difference(server),
        now: serverNow(opens),
        at: night,
      );
      await read(tester, s);
      await view(tester, s);
      expect(drawn(tester), 120);
      await s.close(tester);
    });
  });

  test('the read after the deadline is timed again when an answer that changes '
      'nothing else moves the clock', () async {
    final vote = recordedMe('me_voting_unpicked');
    final ends = DateTime.parse(vote['deadline'] as String);
    final path = '/onuw/games/${me['game_id']}/me/';
    final setup = LiveGameSetup.create(me, clock: () => ends);
    addTearDown(setup.dispose);
    setup.answerMe(me, now: serverNow(ends));
    final reads = setup.http.hold(method: 'GET', path: path);
    unawaited(setup.load());
    await setup.settle();
    setup.ws.addServerEvent(jsonEncode({'type': 'me', 'me': vote}));
    await setup.settle();
    reads.releaseAll();
    setup.http.stopHolding(method: 'GET', path: path);
    setup.answerMe(vote, now: serverNow(ends));
    await setup.settle();
    final before = setup.meFetches;
    await setup.wait(const Duration(milliseconds: 60));
    expect(setup.meFetches, greaterThan(before));
  });
}
