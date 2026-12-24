import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'end_board_metrics.dart';

// How a strand's tags stand under a card (docs/specs/frontend/end-board.md,
// section 2, "Vote tags"): a tag on a line of its own, or short names sharing
// one. Pure arithmetic on the tags' widths.

/// Where each tag of a strand hangs: its line and its column, in the order
/// its voters are read out.
@immutable
class TagPack {
  const TagPack._(this.places, this.lefts, this.lines, this.width, this.widest);

  /// Up to [across] tags hang one under the other. More share lines when
  /// that takes fewer of them: columns as wide as the widest name; else, by
  /// what each name really measures, the longest on lines of their own under
  /// the rest. Tags that share a line never pass [room], in [mostColumns]
  /// columns at most.
  factory TagPack.of(
    List<double> widths, {
    required double room,
    required int across,
    int mostColumns = EndMetrics.mostTagColumns,
  }) {
    final n = widths.length;
    final widest = widths.fold(0.0, math.max);
    TagPack columnsOf(int most) {
      final each = math.max(1, (n / most).ceil());
      final columns = math.max(1, (n / each).ceil());
      return TagPack._(
        [for (var t = 0; t < n; t++) (line: t % each, column: t ~/ each)],
        [for (var c = 0; c < columns; c++) c * (widest + EndMetrics.tagGap)],
        n == 0 ? 0 : each,
        columns * widest + (columns - 1) * EndMetrics.tagGap,
        widest,
      );
    }

    if (n <= across) return columnsOf(1);
    var best = columnsOf(1);
    for (var k = math.min(mostColumns, n); k > 1; k--) {
      final even = columnsOf(k);
      if (even.width <= room) {
        best = even;
        break;
      }
    }
    final longestFirst = [for (var t = 0; t < n; t++) t]
      ..sort((a, b) {
        final by = widths[b].compareTo(widths[a]);
        return by != 0 ? by : a.compareTo(b);
      });
    for (var alone = 0; alone <= n - 2; alone++) {
      final sharing = longestFirst.sublist(alone);
      for (var k = 2; k <= math.min(mostColumns, sharing.length); k++) {
        final each = (sharing.length / k).ceil();
        final lines = each + alone;
        if (lines >= best.lines) continue;
        final lefts = <double>[];
        var end = 0.0;
        for (var c = 0; c * each < sharing.length; c++) {
          lefts.add(c == 0 ? 0 : end + EndMetrics.tagGap);
          end = lefts.last + widths[sharing[c * each]];
        }
        if (end > room) continue;
        final places = List.filled(n, (line: 0, column: 0));
        for (final (i, t) in sharing.indexed) {
          places[t] = (line: i % each, column: i ~/ each);
        }
        for (final (i, t) in longestFirst.take(alone).indexed) {
          places[t] = (line: each + i, column: 0);
        }
        best = TagPack._(places, lefts, lines, math.max(end, widest), widest);
      }
    }
    return best;
  }

  final List<({int line, int column})> places;

  /// Where each column begins, from the strand's left.
  final List<double> lefts;
  final int lines;

  /// How wide the strand is, and its longest tag.
  final double width;
  final double widest;

  int get columns => lefts.length;
}
