import 'dart:math' as math;
import 'dart:ui';

import '../layout/space.dart';
import 'role_steps.dart';
import 'step_places.dart';

/// The picture beside the portrait on a role's card, in rows: each piece of
/// it at its size, no row wider than the room it has.
abstract final class StepRows {
  static const _gap = Space.xs;

  /// Where [pieces] go in [room], from zero, and their height. An arrow and an
  /// "or" stay with what follows them, and a swap between two cards with both,
  /// where they are no wider than [most], the most room any picture gets. A
  /// first arrow starts at the portrait, [back] to the left. Null where
  /// something is wider than [room], unless the cards are [squeezed]: a card
  /// then has what the arrow before it leaves, its name whole but smaller.
  static (List<PlacedPiece>, double)? place(
    List<(StepPiece, Size)> pieces, {
    required double room,
    required double most,
    required double back,
    required bool squeezed,
    required bool Function(StepPiece) aside,
  }) {
    final rows = <List<(StepPiece, Size)>>[];
    var used = double.infinity;
    for (var group in _groups(pieces, squeezed ? room : most)) {
      final starts = rows.isEmpty && _arrow(group.first.$1);
      var wide = _wide(group) - (starts ? back : 0);
      if (wide > room) {
        if (!squeezed) return null;
        group = _narrower(group, wide - room);
        wide = room;
      }
      if (used + _gap + wide > room) {
        rows.add(group);
        used = wide;
      } else {
        rows.last.addAll(group);
        used += _gap + wide;
      }
    }
    final placed = <PlacedPiece>[];
    var top = 0.0;
    for (final (i, row) in rows.indexed) {
      final tall = row.fold(0.0, (most, one) => math.max(most, one.$2.height));
      var left = i == 0 && _arrow(row.first.$1) ? -back : 0.0;
      for (final (piece, size) in row) {
        placed.add(
          PlacedPiece(
            Offset(left, top + (tall - size.height) ~/ 2) & size,
            piece,
            aside: aside(piece),
          ),
        );
        left += size.width + _gap;
      }
      top += tall + _gap;
    }
    return (placed, rows.isEmpty ? 0 : top - _gap);
  }

  static List<List<(StepPiece, Size)>> _groups(
    List<(StepPiece, Size)> pieces,
    double most,
  ) {
    final groups = <List<(StepPiece, Size)>>[];
    var open = false;
    for (final one in pieces) {
      open ? groups.last.add(one) : groups.add([one]);
      open = _arrow(one.$1) || _or(one.$1);
    }
    for (var i = groups.length - 1; i > 0; i--) {
      final both = [...groups[i - 1], ...groups[i]];
      if (groups[i].first.$1 is SwapPiece && _wide(both) <= most) {
        groups.replaceRange(i - 1, i + 1, [both]);
      }
    }
    return groups;
  }

  static List<(StepPiece, Size)> _narrower(
    List<(StepPiece, Size)> group,
    double by,
  ) {
    final each = by / group.where((one) => one.$1 is CardPiece).length;
    return [
      for (final (piece, size) in group)
        (
          piece,
          piece is CardPiece ? Size(size.width - each, size.height) : size,
        ),
    ];
  }

  static double _wide(List<(StepPiece, Size)> group) =>
      group.fold(0.0, (sum, one) => sum + one.$2.width) +
      _gap * (group.length - 1);

  static bool _arrow(StepPiece piece) =>
      piece is LookPiece || piece is SwapPiece;

  static bool _or(StepPiece piece) => piece is WordPiece;
}
