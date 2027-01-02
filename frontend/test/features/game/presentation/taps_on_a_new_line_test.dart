import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/config/env.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';

import '../../../helpers/game_events.dart';
import '../../../helpers/tap_table.dart';

/// A phone whose line drops for five seconds as its player taps, in fake
/// time: when the server has the tap, and over which connection.
void main() {
  if (!Env.gameSocketActions) return;

  setUp(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    addTearDown(binding.reset);
    ReconnectingWebSocket.forgetTheBeat();
  });

  for (final tap in tapCases) {
    group('${tap.name}:', () {
      for (final drop in LineDrop.values) {
        test('${drop.name} line, HTTP hanging: lands on the new offer', () {
          playTap(tap, (table) {
            table
              ..drop(drop)
              ..tap()
              ..wait(5000)
              ..lineBack()
              ..wait(greeting)
              ..landedNow(by: 'socket')
              ..wait(30000)
              ..landedOnce();
          });
        });
      }

      test('only the socket is dead: HTTP has it within the check', () {
        playTap(tap, (table) {
          table
            ..drop(LineDrop.silent, http: false)
            ..tap()
            ..wait(tap.overHttp - 1);
          expect(table.landings, isEmpty);
          table
            ..wait(1)
            ..landedNow(by: 'http');
          expect(table.posts, 1);
        });
      });
    });
  }

  for (final tap in [lookReady, talkReady, nightChoice, resultsSeen]) {
    test('${tap.name}: a slow living line is sent it once', () {
      playTap(tap, (table) {
        table
          ..lag = 1200
          ..tap()
          ..wait(8000);
        expect(table.wires, hasLength(1));
        expect(table.wires.single.pings, 0);
        expect(table.posts, 0);
        table.landedOnce();
      });
    });

    test('${tap.name}: an answered tap brings no ping', () {
      playTap(tap, (table) {
        table
          ..tap()
          ..wait(8000);
        expect(table.wires.single.sentMessages, hasLength(1));
      });
    });

    test('${tap.name}: what friends do cannot hide a dead sender', () {
      playTap(tap, (table) {
        table
          ..drop(LineDrop.silent)
          ..tap();
        final wire = table.wires.single;
        for (var i = 0; i < 14; i++) {
          table.wait(200);
          wire.addServerEvent(
            GameEvents.playerPresence(playerId: 29, connected: i.isOdd),
          );
        }
        table.wait(99);
        expect(wire.isClosed, isFalse);
        table.wait(1);
        expect(wire.isClosed, isTrue);
      });
    });
  }

  test('a server that answers pings but not the tap gets one HTTP copy', () {
    playTap(talkReady, (table) {
      table
        ..mute = true
        ..tap()
        ..wait(1999);
      expect(table.posts, 0);
      table.wait(8000);
      expect(table.posts, 1);
      expect(table.wires, hasLength(1));
    });
  });

  for (final (tap, lines, sent) in [(talkReady, 2, 2), (voteLock, 4, 3)]) {
    test('${tap.name}: a server slower than the check is not dialled on', () {
      playTap(tap, (table) {
        table
          ..lag = 3000
          ..httpHangs()
          ..tap()
          ..wait(30000);
        expect(table.wires, hasLength(lines));
        expect(table.landings, hasLength(sent));
      });
    });
  }

  test('a server without the offer is sent HTTP only, and no pings', () {
    playTap(talkReady, offers: false, (table) {
      table
        ..drop(LineDrop.told)
        ..tap()
        ..wait(5000)
        ..lineBack()
        ..wait(30000)
        ..landedOnce();
      expect(table.landings.single.$2, 'http');
      for (final wire in table.wires) {
        expect(wire.sentMessages, isEmpty);
      }
    });
  });

  test('hiding the app cancels the check', () {
    playTap(talkReady, (table) {
      table
        ..drop(LineDrop.silent)
        ..tap()
        ..wait(2500);
      table
        ..hide()
        ..wait(4000);
      expect(table.wires, hasLength(1));
      expect(table.wires.single.pings, 1);
    });
  });

  test('a former player sends nothing on the new line', () {
    playTap(talkReady, (table) {
      table
        ..drop(LineDrop.silent)
        ..tap()
        ..wait(1000)
        ..phone.signIn(999)
        ..wait(4000)
        ..lineBack()
        ..wait(30000);
      expect(table.landings, isEmpty);
    });
  });

  test('a queued Ready goes on the new line in the place of its elder', () {
    playTap(talkReady, (table) {
      table
        ..drop(LineDrop.silent)
        ..tap();
      unawaited(table.phone.notifier.setReady(false));
      table
        ..wait(5000)
        ..lineBack()
        ..wait(greeting)
        ..landedNow(by: 'socket');
      expect(table.taken.single['ready'], isFalse);
    });
  });

  test('a lock goes on the new line in the place of a pick', () {
    playTap(voteLock, (table) {
      table.drop(LineDrop.silent);
      unawaited(table.phone.notifier.pickVote(30));
      table
        ..wait(100)
        ..tap()
        ..wait(5000)
        ..lineBack()
        ..wait(greeting)
        ..landedNow(by: 'socket');
      expect(table.taken.single['lock'], isTrue);
      expect(table.taken.single['target_player_id'], 29);
    });
  });

  test('a tap sent again keeps its body and its time', () {
    playTap(voteLock, (table) {
      table
        ..drop(LineDrop.silent)
        ..tap()
        ..wait(5000)
        ..lineBack()
        ..wait(greeting);
      final sent = [
        for (final wire in table.wires)
          for (final frame in wire.sentMessages.cast<String>())
            if (frame.contains('"action"')) frame,
      ];
      expect(sent, hasLength(2));
      expect(sent.first, sent.last);
    });
  });

  test(
    'a late HTTP answer after the new line has answered changes nothing',
    () {
      playTap(nightChoice, (table) {
        table
          ..drop(LineDrop.silent)
          ..tap()
          ..wait(5000)
          ..lineBack()
          ..wait(greeting);
        expect(table.phone.game.me.nightResultCount, 1);
        final outbox = table.phone.game.outbox;
        table.answerHeldTaps();
        expect(table.phone.game.me.nightResultCount, 1);
        expect(table.phone.game.outbox, same(outbox));
      });
    },
  );
}
