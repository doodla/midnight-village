import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/features/lobby/presentation/street_hang.dart';
import 'package:midnight_village/features/lobby/presentation/street_plan.dart';

/// [houses] in a room of 312 where the widest word takes [word].
StreetPlan _plan(int houses, double word, {double room = 312}) => StreetPlan.of(
  houses: houses,
  room: room,
  widestWord: word,
  nameSize: 16,
  padding: 14,
  margin: Space.gutter - Space.xxs,
);

void main() {
  test('only the name that has no room under its door hangs lower', () {
    final plan = _plan(10, 90);
    expect(plan.twoHeights, isTrue);
    expect(plan.across, 5);
    final slips = [
      for (final width in [40.0, 40.0, 104.0, 40.0, 40.0]) Size(width, 24),
    ];
    final hang = StreetHang.of(slips, plan);
    expect(hang.drops, [0, 0, 24, 0, 0]);
    expect(hang.shifts, everyElement(0));
  });

  test('short names all hang under their doors, a seat waited for hangs '
      'nothing', () {
    final hang = StreetHang.of([
      const Size(40, 24),
      null,
      const Size(50, 46),
    ], _plan(5, 90));
    expect(hang.drops, [0, 0, 0]);
  });

  test('whatever the names: no two touch, none leaves the screen, and hardly '
      'ever a thread over a name', () {
    final random = math.Random(24);
    var crossed = 0;
    var rows = 0;
    for (var i = 0; i < 4000; i++) {
      final houses = 3 + random.nextInt(8);
      final room = [312.0, 342.0, 363.0, 382.0][random.nextInt(4)];
      final plan = _plan(houses, 40 + random.nextInt(110) + 0.0, room: room);
      if (!plan.twoHeights) continue;
      for (final (from, to) in plan.rowsOf(houses)) {
        rows++;
        final slips = [
          for (var k = from; k < to; k++)
            Size(
              32 + random.nextDouble() * (plan.slip - 32),
              random.nextBool() ? 24 : 46,
            ),
        ];
        final hang = StreetHang.of(slips, plan);
        double door(int k) => (k + 0.5) * plan.place;
        double at(int k) => door(k) + hang.shifts[k];
        final ends = plan.endsOf(slips.length);
        for (final (k, slip) in slips.indexed) {
          expect(at(k) - slip.width / 2, greaterThanOrEqualTo(-ends - 0.01));
          expect(
            at(k) + slip.width / 2,
            lessThanOrEqualTo(slips.length * plan.place + ends + 0.01),
          );
          for (var o = 0; o < slips.length; o++) {
            if (o == k) continue;
            final beside =
                (at(k) - at(o)).abs() - (slip.width + slips[o].width) / 2;
            final above =
                hang.drops[o] + slips[o].height <= hang.drops[k] ||
                hang.drops[k] + slip.height <= hang.drops[o];
            expect(beside > -0.05 || above, isTrue, reason: '$slips $hang');
            final under = hang.drops[k] > 0 && hang.drops[o] < hang.drops[k];
            if (!under) continue;
            final reach = slips[o].width / 2;
            if (math.min(door(k), at(k)) < at(o) + reach &&
                math.max(door(k), at(k)) > at(o) - reach) {
              crossed++;
            }
          }
        }
      }
    }
    expect(rows, greaterThan(1000));
    expect(crossed, lessThan(rows * 0.005));
  });
}
