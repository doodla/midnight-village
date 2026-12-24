import 'dart:math' as math;
import 'dart:ui' show Size;

import '../../../design_system/layout/space.dart';
import 'street_plan.dart';

/// Where the names of one row hang: each under its own door, and only one that
/// has no room there hangs lower, on a thread that crosses nobody else's.
/// Pure, so it is tested alone.
class StreetHang {
  const StreetHang(this.drops, this.shifts);

  /// How much lower each name hangs; 0 right under its door.
  final List<double> drops;

  /// How far each hangs to the right, so the row's ends stay on the screen.
  final List<double> shifts;

  /// Hangs [slips], one a house, null where nobody is, in [plan]: of all the
  /// ways, the one where nothing touches, then the lowest, then the one with
  /// the fewest threads.
  factory StreetHang.of(List<Size?> slips, StreetPlan plan) {
    final n = slips.length;
    final ends = plan.endsOf(n);
    double door(int k) => (k + 0.5) * plan.place;
    final shifts = [
      for (var k = 0; k < n; k++)
        if (slips[k] case Size(:final width))
          _within(door(k), width, -ends, n * plan.place + ends) - door(k)
        else
          0.0,
    ];
    if (!plan.twoHeights) return StreetHang(List.filled(n, 0), shifts);

    var best = List.filled(n, 0.0);
    var least = double.infinity;
    for (var ways = 0; ways < 1 << n; ways++) {
      bool low(int k) => ways >> k & 1 == 1;
      final drops = List.filled(n, 0.0);
      var faults = 0.0;
      var deep = 0.0;
      var threads = 0;
      for (var k = 0; k < n; k++) {
        final slip = slips[k];
        if (slip == null) {
          if (low(k)) faults = double.infinity;
          continue;
        }
        final at = door(k) + shifts[k];
        for (var other = 0; other < n; other++) {
          final next = slips[other];
          if (next == null || other == k) continue;
          final gap =
              (at - door(other) - shifts[other]).abs() -
              (slip.width + next.width) / 2;
          if (low(k) == low(other)) {
            faults += math.max(0, Space.xs - gap - _hair);
          } else if (low(k)) {
            // Under it, and the thread beside it.
            if (gap < Space.xs) drops[k] = math.max(drops[k], next.height);
            final side = door(other) + shifts[other];
            final from = math.min(door(k), at), to = math.max(door(k), at);
            final reach = next.width / 2 + Space.xxs;
            if (from < side + reach && to > side - reach) faults += _crossed;
          }
        }
        if (low(k)) {
          threads++;
          // Lower, but under nobody: it had the room.
          if (drops[k] == 0) faults += _crossed;
        }
        deep = math.max(deep, drops[k] + slip.height);
      }
      final cost = faults * 1000 + deep + threads * Space.md;
      if (cost < least) {
        least = cost;
        best = drops;
      }
    }
    return StreetHang(best, shifts);
  }

  static const _hair = 0.01;

  /// A thread over somebody else's name is as bad as names this far into each
  /// other.
  static const _crossed = 10.0;

  static double _within(double at, double width, double from, double to) =>
      width >= to - from
      ? (from + to) / 2
      : at.clamp(from + width / 2, to - width / 2);
}
