import 'dart:math' as math;
import 'dart:ui';

import 'end_board_metrics.dart';
import 'end_tag_pack.dart';

part 'end_board_card_size.dart';

// The packing under `planEndBoard` (docs/specs/frontend/end-board.md, section
// 3, rules 2, 3, 5 and 9): what a card needs, which cards share a row, how
// high each row stands, and how a board of six or fewer closes up. Pure
// arithmetic on numbers and rectangles.

/// The rows: indexes into the cards, left to right.
class Rows {
  const Rows(this.rows);

  final List<List<int>> rows;
}

/// Where a row's room lies across the board: the first row stops at the
/// lantern.
Rect spanOf(int row, double boardWidth) => Rect.fromLTRB(
  EndMetrics.insetX,
  0,
  row == 0
      ? boardWidth - EndMetrics.firstRowFromRight
      : boardWidth - EndMetrics.insetX,
  0,
);

/// [cards] in rows of two. [firstDead] is where the dead begin (they start a
/// row of their own). A card that does not fit its slot takes a row alone; in
/// the first row, beside the lantern, it swaps with a narrower card after it.
Rows packRows(List<SizedCard> cards, double boardWidth, int firstDead) {
  final rows = <List<int>>[];

  bool fits(int i, double room) => cards[i].need + 2 * EndMetrics.clear <= room;

  // Two cards in a row of [span]: can they stand apart enough for what sticks
  // out of them, each at least [clear] from its slot's edge?
  bool pairOk(int a, int b, double span) {
    final half = span / 2;
    if (!fits(a, half) || !fits(b, half)) return false;
    final ca = cards[a], cb = cards[b];
    final gap = (half - ca.width) / 2 + (half - cb.width) / 2;
    // Two strands side by side keep clear of each other.
    if (ca.hasTags && cb.hasTags) {
      final strands = (half - ca.need) / 2 + (half - cb.need) / 2;
      if (strands < EndMetrics.clear) return false;
    }
    final slack =
        math.max(0.0, (half - ca.width) / 2 - EndMetrics.clear) +
        math.max(0.0, (half - cb.width) / 2 - EndMetrics.clear);
    return gap + slack >= _needGap(ca, cb);
  }

  void pack(List<int> from) {
    final q = [...from];
    while (q.isNotEmpty) {
      final r = rows.length;
      final span = spanOf(r, boardWidth).width;
      if (!fits(q[0], span / 2)) {
        if (r == 0) {
          final j = q.indexWhere((i) => fits(i, span / 2), 1);
          if (j > 0) {
            _swap(q, 0, j);
            continue;
          }
        }
        rows.add([q.removeAt(0)]);
        continue;
      }
      if (q.length == 1) {
        rows.add([q.removeAt(0)]);
        break;
      }
      if (!pairOk(q[0], q[1], span)) {
        if (r == 0) {
          final j = q.indexWhere((i) => pairOk(q[0], i, span), 2);
          if (j >= 2) {
            _swap(q, 1, j);
            continue;
          }
        }
        rows.add([q.removeAt(0)]);
        continue;
      }
      rows.add([q.removeAt(0), q.removeAt(0)]);
    }
  }

  pack([for (var i = 0; i < firstDead && i < cards.length; i++) i]);
  pack([for (var i = firstDead; i < cards.length; i++) i]);
  return Rows(rows);
}

double _needGap(SizedCard a, SizedCard b) =>
    a.reachRight + b.reachLeft + a.lean.width + b.lean.width + EndMetrics.clear;

/// A row's cards across the board: the room it stands in ([span]), where each
/// card's left lies and the column (slot) it keeps its strand in.
class RowPlace {
  const RowPlace(this.span, this.lefts, this.columns);

  final Rect span;
  final List<double> lefts;
  final List<Rect> columns;

  /// Each card moved along its slot, to the right (`EndFit.slide`).
  RowPlace slid(List<double> by) => RowPlace(span, [
    for (final (i, left) in lefts.indexed) left + by[i],
  ], columns);
}

RowPlace _centred(List<int> row, List<SizedCard> cards, Rect span) {
  if (row.length == 1) {
    final c = cards[row[0]];
    return RowPlace(span, [span.center.dx - c.width / 2], [span]);
  }
  final half = span.width / 2;
  final colA = Rect.fromLTWH(span.left, 0, half, 0);
  final colB = Rect.fromLTWH(span.left + half, 0, half, 0);
  final a = cards[row[0]], b = cards[row[1]];
  var la = colA.center.dx - a.width / 2;
  var lb = colB.center.dx - b.width / 2;
  final gap = lb - (la + a.width);
  final deficit = _needGap(a, b) - gap;
  if (deficit > 0) {
    final roomA = math.max(0.0, la - (colA.left + EndMetrics.clear));
    final roomB = math.max(0.0, colB.right - EndMetrics.clear - (lb + b.width));
    final sa = math.min(deficit / 2, roomA);
    final sb = math.min(deficit - sa, roomB);
    la -= math.min(roomA, sa + math.max(0.0, deficit - sa - sb));
    lb += sb;
  }
  return RowPlace(span, [la, lb], [colA, colB]);
}

/// Where the lantern's ironwork begins, inside its picture's edge.
double _lanternLeft(double boardWidth) =>
    boardWidth - EndMetrics.lanternLeftFromRight + 8;

/// A lower row in the first row's room, beside the lantern; null where its
/// cards, or their strands, do not fit there.
RowPlace? _besideLantern(
  List<int> row,
  List<SizedCard> cards,
  double boardWidth,
) {
  final span = spanOf(0, boardWidth);
  final at = _centred(row, cards, span);
  for (final (i, left) in at.lefts.indexed) {
    final c = cards[row[i]];
    final room = c.wideStrand ? span : at.columns[i];
    if (c.strand.width + 2 * EndMetrics.clear > room.width ||
        left - c.reachLeft - c.lean.width < EndMetrics.clear ||
        left + c.width + c.reachRight + c.lean.width >
            _lanternLeft(boardWidth)) {
      return null;
    }
    if (i > 0 &&
        left - at.lefts[i - 1] - cards[row[i - 1]].width <
            _needGap(cards[row[i - 1]], c) - 0.01) {
      return null;
    }
  }
  return at;
}

/// Where each row's cards begin (their top, before the jitter), how they stand
/// across, and how tall the whole board's content is.
class RowTops {
  const RowTops(this.tops, this.places, this.heights, this.contentHeight);

  final List<double> tops;
  final List<RowPlace> places;

  /// The tallest card of each row.
  final List<double> heights;
  final double contentHeight;
}

/// Air above a row: each card keeps [EndFit.gap] under whatever stands above
/// it, and what it holds up (its dealt card at the top left, its ribbon at the
/// top right) keeps [EndFit.hangClear] under whatever stands above that, not
/// under the whole row: a ribbon beside an empty corner needs no room. Under
/// a row: room for the longest strand of tags in it. With [EndFit.slide] a
/// card's foot is only as wide as the card (what it holds up and its seal
/// never reach it), and a hanged card slides along its slot, as far as the
/// card beside it and the board's edge let it, while that brings its row up.
/// With [beside] a row that would wait under the lantern stands beside
/// it where it fits.
RowTops rowTopsOf(
  Rows rows,
  List<SizedCard> cards,
  double boardWidth, {
  EndFit fit = EndFit.loose,
  bool beside = false,
}) {
  final tops = <double>[];
  final places = <RowPlace>[];
  final heights = <double>[];
  // What stands on the board so far: its width across and how low it reaches.
  final floors = <(double, double, double)>[
    (0, boardWidth, EndMetrics.insetTop - EndMetrics.gap),
    // The lantern hangs from the top right.
    (
      _lanternLeft(boardWidth),
      boardWidth,
      EndMetrics.lanternTop + EndMetrics.lanternSize.height,
    ),
  ];
  double floorUnder(double from, double to) {
    var low = 0.0;
    for (final (a, b, bottom) in floors) {
      if (a < to + EndMetrics.clear && b > from - EndMetrics.clear) {
        low = math.max(low, bottom);
      }
    }
    return low;
  }

  // How high the row [row] may stand with its cards at [at].
  double topOf(List<int> row, RowPlace at) {
    var top = tops.isEmpty ? 0.0 : tops.last + 1;
    for (var i = 0; i < row.length; i++) {
      final c = cards[row[i]];
      final left = at.lefts[i], right = left + c.width;
      final lean = c.lean;
      top = math.max(
        top,
        floorUnder(left - lean.width, right + lean.width) +
            fit.gap +
            lean.height,
      );
      if (c.dealt) {
        final dw = EndMetrics.dealtWidth(c.pw);
        final up = EndMetrics.dealtOutY * dw * EndMetrics.dealtRatio;
        top = math.max(
          top,
          floorUnder(
                left - EndMetrics.dealtOutX * dw - lean.width,
                left + (1 - EndMetrics.dealtOutX) * dw,
              ) +
              up +
              fit.hangClear +
              lean.height,
        );
      }
      if (c.hanged) {
        final rw = EndMetrics.ribbonWidth(c.pw);
        final up = EndMetrics.ribbonHeight(rw) * (1 - EndMetrics.ribbonInside);
        top = math.max(
          top,
          floorUnder(
                right - EndMetrics.ribbonInside * rw,
                right + (1 - EndMetrics.ribbonInside) * rw + lean.width,
              ) +
              up +
              fit.hangClear +
              lean.height,
        );
      }
    }
    return top;
  }

  // [row] at [at], its hanged cards slid as little as brings it highest.
  (double, RowPlace) standing(List<int> row, RowPlace at) {
    final top = topOf(row, at);
    if (!fit.slide ||
        row.length == 1 && !fit.slideAlone ||
        !row.any((i) => cards[i].hanged)) {
      return (top, at);
    }
    // Each hanged card as far right as it may go: the card beside it keeps
    // its gap, its ribbon stays on the board.
    final most = [
      for (var i = 0; i < row.length; i++)
        if (!cards[row[i]].hanged)
          0.0
        else
          math.max(
            0.0,
            math.min(
              boardWidth -
                  EndMetrics.clear -
                  (at.lefts[i] +
                      cards[row[i]].width +
                      cards[row[i]].reachRight +
                      cards[row[i]].lean.width),
              i + 1 < row.length
                  ? at.lefts[i + 1] -
                        (at.lefts[i] + cards[row[i]].width) -
                        _needGap(cards[row[i]], cards[row[i + 1]])
                  : double.infinity,
            ),
          ),
    ];
    var best = (top, 0.0, at);
    void tryAt(List<double> dx) {
      final moved = at.slid(dx);
      final t = topOf(row, moved);
      final cost = dx.fold(0.0, (a, b) => a + b);
      if (t < best.$1 - 0.01 || (t < best.$1 + 0.01 && cost < best.$2)) {
        best = (t, cost, moved);
      }
    }

    for (var d0 = 0.0; d0 <= most[0] + 1e-9; d0 += 1) {
      if (row.length == 1) {
        tryAt([d0]);
        continue;
      }
      for (var d1 = 0.0; d1 <= most[1] + 1e-9; d1 += 1) {
        tryAt([d0, d1]);
      }
    }
    return (best.$1, best.$3);
  }

  for (var r = 0; r < rows.rows.length; r++) {
    final row = rows.rows[r];
    var (top, at) = standing(row, _centred(row, cards, spanOf(r, boardWidth)));
    if (beside && r > 0) {
      if (_besideLantern(row, cards, boardWidth) case final aside?) {
        final (higher, there) = standing(row, aside);
        if (higher < top - 0.01) (top, at) = (higher, there);
      }
    }
    places.add(at);
    tops.add(top);
    heights.add(row.map((i) => cards[i].height).fold(0.0, math.max));
    // A wide strand hangs from under the row's lowest card.
    final body = row
        .map((i) => cards[i].height + cards[i].lean.height)
        .fold(0.0, math.max);
    for (var i = 0; i < row.length; i++) {
      final c = cards[row[i]];
      final left = at.lefts[i], right = left + c.width;
      floors.add((
        left - (fit.slide ? 0 : c.reachLeft) - c.lean.width,
        right + (fit.slide ? 0 : c.reachRight) + c.lean.width,
        top + c.height + c.lean.height,
      ));
      if (c.hasTags) {
        final column = c.wideStrand ? at.span : at.columns[i];
        floors.add((
          column.left,
          column.right,
          top +
              (c.wideStrand
                  ? body + c.under - c.lean.height
                  : c.height + c.under),
        ));
      }
    }
  }
  final bottom = floors.map((f) => f.$3).fold(0.0, math.max);
  // The last row's cards may sit lower by their jitter.
  return RowTops(
    tops,
    places,
    heights,
    bottom + EndMetrics.jitter + EndMetrics.insetBottom,
  );
}

/// When the board scrolls and opens at its top, the bottom edge must cut a
/// card (not fall between two rows), so it says "more below" without words:
/// the first row that is not whole above [seen] is moved down until the edge
/// cuts it, the rows above it spread apart as much between them. Moves [tops]
/// and returns how much taller the board became.
double cutByTheEdge(
  List<double> tops,
  Rows rows,
  List<SizedCard> cards,
  double seen,
) {
  double card(int r) =>
      rows.rows[r].map((i) => cards[i].height).fold(0.0, math.max);
  double extent(int r) => rows.rows[r]
      .map((i) => cards[i].height + cards[i].under)
      .fold(0.0, math.max);
  bool cuts(double top, double height) =>
      top < seen - EndMetrics.clear - 2 && top + height > seen + 4;
  // A card of the row, or a tag of its strands, lies across the edge.
  bool straddles(int r) {
    for (final i in rows.rows[r]) {
      final c = cards[i];
      if (cuts(tops[r], c.height)) return true;
      for (var t = 0; t < c.strand.lines; t++) {
        final top =
            tops[r] +
            c.height +
            c.lean.height +
            EndMetrics.tagFirst +
            (c.tagHeight + EndMetrics.tagGap) * t;
        if (cuts(top, c.tagHeight)) return true;
      }
    }
    return false;
  }

  for (var r = 0; r < tops.length; r++) {
    if (tops[r] + extent(r) <= seen - EndMetrics.clear) continue;
    if (straddles(r)) return 0;
    // Row r is not cut: either it begins under the edge (the row before is the
    // one to cut) or the edge falls between its card and its tags.
    final k = tops[r] + EndMetrics.clear >= seen && r > 0 ? r - 1 : r;
    final extra = seen - EndMetrics.cutShows * card(k) - tops[k];
    if (extra <= 0) return 0;
    // Shared between the gaps above row k (above the first row when that is
    // the one cut), so no gap stands open as a band once the board scrolls.
    for (var i = 0; i < tops.length; i++) {
      tops[i] += k == 0 ? extra : extra * math.min(i, k) / k;
    }
    return extra;
  }
  return 0;
}

void _swap(List<int> q, int i, int j) {
  final t = q[i];
  q[i] = q[j];
  q[j] = t;
}
