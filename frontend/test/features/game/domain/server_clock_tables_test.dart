import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/features/game/data/game_service.dart';
import 'package:midnight_village/features/game/domain/server_clock.dart';

import '../../../helpers/live_game_setup.dart' show serverNow, stampedWith;

// Seeded tables: one phone stays through a stage of 180 s, the other reloads
// in the middle of it. Each phone's own clock is up to 10 minutes off, the
// live host holds `Date` up to 15 s, a trip takes about 0.1 s each way and the
// server up to 0.15 s to answer.

const _tables = 60;
final _base = DateTime.utc(2026, 12, 24, 20);

DateTime _at(double seconds) => _base.add(_seconds(seconds));
Duration _seconds(double seconds) =>
    Duration(microseconds: (seconds * 1e6).round());

/// How far ahead of the server that times the stages an answer's `Server-Now`
/// is; null: an older server, which sends none.
typedef _Skew = double? Function(Random random);

class _Phone {
  _Phone(this.table, this.wrong) {
    clock = ServerClock(
      () => _at(table.now + wrong),
      () => _seconds(table.now),
    );
  }

  final _Table table;
  final double wrong;
  late final ServerClock clock;

  /// Reads `/me/`, asked now; the time goes on to its answer.
  void read() {
    final arrived = table.now + table.trip();
    final answered = arrived + table.between(.02, .15);
    final skew = table.skew(table.skews);
    final headers = stampedWith(
      date: _at(answered - table.between(0, 15)),
      now: skew == null ? null : serverNow(_at(arrived + skew)),
    );
    table.now = answered + table.trip();
    clock.heard(serverTimeOf(headers), stamp: true);
    if (answered > table.opened) clock.heard(_at(table.opened));
  }

  Duration get left => clock.until(_at(table.deadline));
  int get shown => Countdown.secondsFor(left);

  /// How far this phone's idea of the server's clock is ahead of it.
  double get ahead =>
      clock.now().difference(_at(table.now)).inMicroseconds / 1e6;
}

class _Table {
  _Table(int seed, this.skew) : random = Random(seed), skews = Random(-seed) {
    stayed = _Phone(this, between(-600, 600));
    now = opened - 60;
    stayed.read();
    // The stage's view, pushed as it opens.
    now = opened + between(.03, .25) + trip();
    stayed.clock.heard(_at(opened));
    now = opened + between(3, 140);
    reloaded = _Phone(this, between(-600, 600))..read();
    // The socket is up: everything is read again.
    now += between(.1, .6);
    reloaded.read();
  }

  /// Apart from [skews], so a table is the same whatever its server sends.
  final Random random, skews;
  final _Skew skew;
  late final double opened = 600 + random.nextDouble();
  late final double deadline = opened + 180;
  late final _Phone stayed, reloaded;

  /// The time by the server that times the stages, in seconds.
  double now = 0;

  double between(double low, double high) =>
      low + random.nextDouble() * (high - low);
  double trip() => between(.08, .13);
}

void main() {
  // A floor is short by its trip and the server's work, and by the tenth it
  // was rounded down.
  const most = .1 + .15 + .13;

  double apart(_Table t) => (t.stayed.ahead - t.reloaded.ahead).abs();

  test('the phone that reloaded and the phone that stayed show the same '
      'second, but for the trip', () {
    var differ = 0, looks = 0;
    for (var seed = 1; seed <= _tables; seed++) {
      final t = _Table(seed, (_) => 0);
      for (final phone in [t.stayed, t.reloaded]) {
        expect(phone.ahead, inInclusiveRange(-most, 0), reason: 'seed $seed');
      }
      while (t.now < t.deadline) {
        looks++;
        final by = (t.stayed.shown - t.reloaded.shown).abs();
        expect(by, lessThanOrEqualTo(1), reason: 'seed $seed');
        if (by > 0) differ++;
        t.now += t.between(.2, 3);
      }
    }
    expect(differ / looks, lessThan(.12));
  });

  test('the same tables on an older server part by seconds', () {
    final parted = [
      for (var seed = 1; seed <= _tables; seed++)
        apart(_Table(seed, (_) => null)),
    ]..sort();
    expect(parted[_tables ~/ 2], greaterThan(2));
    expect(parted.last, greaterThan(8));
  });

  test('after 3 s of work a fresh Date knows more, and the header never makes '
      'the clock worse', () {
    final random = Random(1);
    for (var i = 0; i < _tables; i++) {
      final arrived = 600 + random.nextDouble();
      double behind({required bool header}) {
        final clock = ServerClock(() => _at(0), () => Duration.zero);
        final stamps = stampedWith(
          date: _at(arrived + 3),
          now: header ? serverNow(_at(arrived)) : null,
        );
        clock.heard(serverTimeOf(stamps), stamp: true);
        return _at(arrived + 3).difference(clock.now()).inMicroseconds / 1e6;
      }

      expect(behind(header: true), behind(header: false));
      expect(behind(header: true), inInclusiveRange(0, 1));
    }
  });

  for (final (name, skew) in <(String, _Skew)>[
    ('every answer', (_) => .5),
    ('some answers', (random) => random.nextBool() ? .5 : 0),
  ]) {
    test('$name stamped 0.5 s ahead of the server that times the stage: 0 '
        'comes at most 0.5 s early, and the number never goes up', () {
      for (var seed = 1; seed <= _tables; seed++) {
        final t = _Table(seed, skew);
        for (final phone in [t.stayed, t.reloaded]) {
          t.now = max(t.now, t.deadline - 30);
          var before = phone.shown;
          while (t.now < t.deadline + 3) {
            if (t.random.nextInt(8) == 0) phone.read();
            final shown = phone.shown;
            final at = 'seed $seed, ${t.deadline - t.now} s before the end';
            expect(shown, inInclusiveRange(0, before), reason: at);
            expect(phone.ahead, lessThanOrEqualTo(.5), reason: at);
            if (shown == 0) {
              expect(t.now, greaterThanOrEqualTo(t.deadline - .5), reason: at);
            }
            before = shown;
            t.now += t.between(.05, .4);
          }
          expect(before, 0);
          t.now = t.deadline - 30;
        }
      }
    });
  }
}
