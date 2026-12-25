import 'dart:math' as math;
import 'dart:ui';

import '../../../design_system/board/board_places.dart';
import 'end_bold_numbers.dart';

/// The rope of one hanged friend: round their card, and straight up from it.
class BoldRope {
  const BoldRope({
    required this.friend,
    required this.ring,
    required this.tilt,
    required this.strip,
    required this.thick,
  });

  final int friend;

  /// The middle of the rope round the card, before its [tilt].
  final Rect ring;
  final double tilt;

  /// The rope from the beam down to the card, as wide as it is [thick]. It
  /// hangs behind every card and name.
  final Rect strip;
  final double thick;

  /// Where this rope begins in its picture.
  double get from => friend * BoldEnd.ropeNext;
}

List<BoldRope> boldRopes(BoardPlaces places, Set<int> hanged) {
  final friends = places.friends;
  final thick = friends.length < BoldEnd.ropeThinFrom
      ? BoldEnd.rope
      : BoldEnd.ropeThin;
  final beam =
      places.top - (places.big ? BoldEnd.ropeAboveBig : BoldEnd.ropeAbove);
  return [
    for (final i in hanged.toList()..sort())
      () {
        final card = places.cardAt(i);
        final ring = Rect.fromCenter(
          center: card.center,
          width: card.width + 2 * (thick * BoldEnd.ropeOut - 1),
          height: card.height + 2 * (thick * BoldEnd.ropeOver - 1),
        );
        // Behind a card that still hangs free above it the rope goes up in the
        // middle, else at the side toward the board's middle.
        final free =
            [
              for (var j = 0; j < friends.length; j++)
                if (!hanged.contains(j)) places.cardAt(j),
              for (var j = 0; j < places.centers.length; j++)
                places.centerAt(j),
            ].any(
              (other) =>
                  other.bottom <= card.top + card.height / 2 &&
                  other.left < card.center.dx &&
                  other.right > card.center.dx,
            );
        final left = card.center.dx <= places.size.width / 2;
        final x = free ? card.center.dx : (left ? ring.right : ring.left);
        final foot = free
            ? ring.top
            : card.center.dy - card.height / 2 * BoldEnd.ropeSide;
        return BoldRope(
          friend: i,
          ring: ring,
          tilt: BoardPlaces.tilt(i),
          strip: Rect.fromLTRB(
            x - thick / 2,
            math.min(beam, foot),
            x + thick / 2,
            foot,
          ),
          thick: thick,
        );
      }(),
  ];
}

/// The coiled rope on its nail where nobody hanged; null where the center cards
/// leave it no room.
Rect? boldHank(BoardPlaces places, Size picture) {
  final high = places.centerAt(1).top - places.nail.dy - BoldEnd.hankUnder;
  if (high < BoldEnd.hankLeast) return null;
  final width = high * picture.aspectRatio * BoldEnd.hankWide;
  return Rect.fromLTWH(
    places.nail.dx - width / 2,
    places.nail.dy - BoldEnd.hankOver,
    width,
    high,
  );
}
