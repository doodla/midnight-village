import 'dart:math' as math;
import 'dart:ui';

/// Something the center cards keep [clear] of, and their paper too.
typedef Taken = (Rect rect, double clear);

/// Where the three center cards hang, each as large as a friend's, and the
/// paper that names them under the middle one. They keep clear of every card
/// and every name. Where the paper has no room of its own there is none.
class BoardTrio {
  const BoardTrio._(this.centers, this.paper);

  /// The lowest place between [high] and [low] that is free: beside one of
  /// [rows] (the middles of the friends' cards, the lowest first) if it can be,
  /// or in the middle of a free stretch with no rows. Null: there is none.
  static BoardTrio? find({
    required double x,
    required Size card,
    required double apart,
    required double finger,
    required Size? paper,
    required double low,
    required double high,
    required Iterable<double> rows,
    required Iterable<Taken> taken,
    required Iterable<Rect> touched,
  }) {
    final half = card.height / 2;
    final under = paper == null ? 0.0 : _gap + paper.height;
    // What the trio takes round its own middle.
    final cards = [
      for (var i = -1; i <= 1; i++)
        Rect.fromCenter(
          center: Offset(x + i * apart, 0),
          width: card.width,
          height: card.height,
        ),
    ];
    final own = [
      ...cards,
      if (paper != null)
        Rect.fromLTWH(
          x - paper.width / 2,
          half + _gap,
          paper.width,
          paper.height,
        ),
    ];
    final fingers = [
      for (final card in cards)
        Rect.fromCenter(
          center: card.center,
          width: math.max(card.width, finger),
          height: math.max(card.height, finger),
        ),
    ];
    // The heights its middle may not stand at.
    final barred = <(double, double)>[];
    void bar(Rect part, Rect other, double clear) {
      if (part.left >= other.right + clear ||
          part.right <= other.left - clear) {
        return;
      }
      barred.add((
        other.top - clear - part.bottom,
        other.bottom + clear - part.top,
      ));
    }

    for (final (other, clear) in taken) {
      for (final part in own) {
        bar(part, other, clear);
      }
    }
    for (final other in touched) {
      for (final part in fingers) {
        bar(part, other, 0);
      }
    }
    final (top, bottom) = (high + half, low - half - under);
    bool free(double y) =>
        y >= top &&
        y <= bottom &&
        !barred.any((not) => y > not.$1 + _hair && y < not.$2 - _hair);

    BoardTrio at(double y) => BoardTrio._([
      for (final card in cards) card.center.translate(0, y),
    ], paper == null ? null : own.last.translate(0, y));
    for (final row in rows) {
      if (free(row)) return at(row);
    }
    final edges = [
      bottom,
      for (final (above, _) in barred)
        if (above < bottom) above,
    ]..sort((a, b) => b.compareTo(a));
    for (final y in edges) {
      if (!free(y)) continue;
      if (rows.isNotEmpty) return at(y);
      final over = [
        top,
        for (final (_, below) in barred)
          if (below <= y + _hair) below,
      ].reduce(math.max);
      return at((y + over) / 2);
    }
    return null;
  }

  static const _gap = 3.0;
  static const _hair = 0.01;

  /// The middle of the cards Left, Middle and Right.
  final List<Offset> centers;

  /// The paper "Center", wholly under them.
  final Rect? paper;
}
