import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';
import 'package:midnight_village/features/game/domain/end_tag_pack.dart';

// How a strand's tags share lines (`TagPack`).

TagPack pack(List<double> widths, {double room = 287, int across = 1}) =>
    TagPack.of(widths, room: room, across: across);

List<(int, int)> placesOf(TagPack p) => [
  for (final (:line, :column) in p.places) (line, column),
];

void main() {
  test('up to `across` tags hang one under the other', () {
    final p = pack([80, 80, 80], across: 3);
    expect((p.lines, p.columns, p.width), (3, 1, 80.0));
  });

  test('names that fit even columns hang in them, in the voters\' order', () {
    final p = pack([80, 90, 80, 85]);
    expect((p.lines, p.columns), (2, 2));
    expect(placesOf(p), [(0, 0), (1, 0), (0, 1), (1, 1)]);
  });

  test('a long name shares its line with a short one', () {
    final p = pack([80, 200, 78, 190]);
    expect(p.lines, 2);
    expect(p.width, 200 + EndMetrics.tagGap + 80);
    expect(placesOf(p), [(0, 1), (0, 0), (1, 1), (1, 0)]);
  });

  test('a name too long to share hangs alone, under the ones that do', () {
    final p = pack([80, 280, 90]);
    expect(p.lines, 2);
    expect(placesOf(p), [(0, 1), (1, 0), (0, 0)]);
  });

  test('nothing fits beside anything: one under the other', () {
    final p = pack([200, 210, 220, 230]);
    expect((p.lines, p.columns), (4, 1));
  });

  test('whatever the names, no two tags touch and none leaves the room', () {
    const names = [70.0, 95.0, 118.0, 140.0, 163.0, 205.0, 240.0, 287.0];
    for (var n = 0; n <= 9; n++) {
      for (var seed = 0; seed < 60; seed++) {
        final widths = [
          for (var t = 0; t < n; t++)
            names[(seed * 7 + t * (seed + 3)) % names.length],
        ];
        for (final room in [131.0, 287.0, 339.0]) {
          final fitting = [for (final w in widths) w < room ? w : room];
          final p = pack(fitting, room: room);
          final spans = <int, List<(double, double)>>{};
          for (final (t, (:line, :column)) in p.places.indexed) {
            final left = p.lefts[column], right = left + fitting[t];
            expect(right, lessThanOrEqualTo(room + 1e-9));
            expect(right, lessThanOrEqualTo(p.width + 1e-9));
            for (final (a, b) in spans[line] ?? const <(double, double)>[]) {
              expect(
                left >= b + EndMetrics.tagGap - 1e-9 ||
                    a >= right + EndMetrics.tagGap - 1e-9,
                isTrue,
                reason: '$fitting in $room',
              );
            }
            (spans[line] ??= []).add((left, right));
          }
          expect(spans.keys.toSet(), {for (var l = 0; l < p.lines; l++) l});
        }
      }
    }
  });
}
