import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/config/env.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';

import '../../../helpers/tap_table.dart';

/// Taps on a server that is slow on both roads, and on a phone hidden while
/// one is out, in fake time: the line is opened again only when it is dead.
void main() {
  if (!Env.gameSocketActions) return;

  setUp(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    addTearDown(binding.reset);
    ReconnectingWebSocket.forgetTheBeat();
  });

  for (final tap in [lookReady, talkReady, nightChoice, resultsSeen]) {
    for (final (ms, copies) in [(1300, 0), (1500, 0), (2500, 1)]) {
      test('${tap.name}: answers in $ms ms keep the line', () {
        playTap(tap, (table) {
          table
            ..slow(ms)
            ..tap();
          expect(table.untilAnswered(), ms);
          table.wait(10000);
          expect(table.wires, hasLength(1));
          expect(table.posts, copies);
          expect(table.landings, hasLength(1 + copies));
        });
      });
    }

    test('${tap.name}: answers in 3500 ms open one new line at most', () {
      playTap(tap, (table) {
        table
          ..slow(3500)
          ..tap();
        expect(table.untilAnswered(), lessThanOrEqualTo(5500));
        table.wait(10000);
        expect(table.wires, hasLength(2));
        expect(table.posts, 1);
      });
    });

    test('${tap.name}: an answer over HTTP ends the ping that is out', () {
      playTap(tap, (table) {
        table
          ..lag = 20000
          ..httpLag = 500
          ..tap();
        expect(table.untilAnswered(), 2500);
        table.wait(5000);
        expect(table.wires.single.pings, 1);
      });
    });

    for (final (hides, returns) in [(2100, 2500), (500, 2500)]) {
      test('${tap.name}: hidden at $hides ms, back at $returns ms: the line '
          'is checked at once', () {
        playTap(tap, (table) {
          table
            ..drop(LineDrop.silent)
            ..tap()
            ..wait(hides)
            ..hide()
            ..wait(returns - hides)
            ..comeBack()
            ..wait(500)
            ..lineBack()
            ..wait(400 + greeting)
            ..landedNow(by: 'socket');
        });
      });
    }
  }

  test('a Ready replaced unanswered leaves its check running', () {
    playTap(talkReady, (table) {
      table
        ..drop(LineDrop.silent)
        ..tap();
      unawaited(table.phone.notifier.setReady(false));
      table.wait(2899);
      expect(table.wires.single.pings, 1);
      table.wait(1);
      expect(table.wires, hasLength(2));
    });
  });

  test('an answered tap is not checked when the app comes back', () {
    playTap(talkReady, (table) {
      table
        ..slow(2200)
        ..tap()
        ..wait(2100)
        ..hide()
        ..wait(1000)
        ..comeBack()
        ..wait(5000);
      expect(table.wires.single.pings, 1);
    });
  });
}
