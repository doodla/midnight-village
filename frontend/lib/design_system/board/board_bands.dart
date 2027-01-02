import 'dart:math' as math;
import 'dart:ui';

import 'board_shape.dart';
import 'board_title_place.dart';

/// How the painting of [shape] lies on a screen: as wide as it, and from top to
/// bottom in bands, each with a stretch of its own. So a short phone gives the
/// cloth what it needs: first of the cobbles, which go on under the screen's
/// edge, then of the roof. A title that has grown lifts the sky over the houses,
/// so its paper leaves their tops free.
class BoardBands {
  factory BoardBands(Size size, {required BoardTitlePlace title}) {
    final shape = BoardShape.nearest(size);
    final by = size.height / shape.size.height;
    final short = !BoardShape.tallOn(size);

    final tips = title.scale > 1 || title.inset > 0
        ? shape.hills
        : shape.roofline - _tips;
    final room = ((size.height - _least) / _over).clamp(0.0, 1.0);
    final most = _mostLift + room * title.inset * _underNotch;
    final lift = (title.foot + 1 - tips * by).clamp(0.0, most);
    final roof = (shape.top - shape.sky) * by * (short ? _roof : 1);
    final foot = shape.foot * by;
    final cobbles = short ? (foot - _leastFoot).clamp(0.0, _cobbles) : 0.0;

    final sky = shape.sky * by + lift;
    final bottom = shape.bottom * by + cobbles;
    return BoardBands._(size, shape, [
      (0, 0),
      (shape.hills, shape.hills * by + lift),
      (shape.sky, sky),
      (shape.top, sky + roof),
      (shape.bottom, bottom),
      (shape.bottom + (size.height - bottom) / by, size.height),
    ], foot - cobbles);
  }

  const BoardBands._(this.size, this.shape, this.edges, this.foot);

  /// How far the houses in the middle reach over [BoardShape.roofline].
  static const _tips = 8.0;

  /// The most the sky is lifted: more would cost the lowest phones their cards.
  static const _mostLift = 10.0;

  /// How much more a tall phone lifts it, of what it keeps for itself at the
  /// top: that pushes the title down on the houses. A phone [_least] high has no
  /// room for that, one [_over] higher has all of it.
  static const _underNotch = 0.8;
  static const _least = 640.0;
  static const _over = 80.0;

  /// What is left of a short phone's roof.
  static const _roof = 0.64;

  /// The most a short phone's cobbles give, and what is left at least: a
  /// finger's room.
  static const _cobbles = 12.0;
  static const _leastFoot = 48.0;

  final Size size;
  final BoardShape shape;

  /// The bands' edges from top to bottom: in the painting, and on the screen.
  final List<(double, double)> edges;

  /// The height of the ground at the screen's foot.
  final double foot;

  /// How far the sky over the houses is lifted.
  double get lift =>
      edges[1].$2 - shape.hills * size.height / shape.size.height;

  /// Where the painting's [y] lies on the screen.
  double down(double y) {
    var (from, to) = (edges[0], edges[1]);
    for (var i = 1; i < edges.length && edges[i - 1].$1 <= y; i++) {
      (from, to) = (edges[i - 1], edges[i]);
    }
    return lerpDouble(from.$2, to.$2, (y - from.$1) / (to.$1 - from.$1))!;
  }

  /// The lamp's picture on its painted bracket.
  Rect get lamp {
    final across = size.width / shape.size.width;
    return Rect.fromLTRB(
      shape.lamp.left * across,
      down(shape.lamp.top),
      shape.lamp.right * across,
      down(shape.lamp.bottom),
    );
  }

  /// The lamp itself in its picture, without the clear rim: no card hangs on it.
  Rect get lampBody {
    final lamp = this.lamp;
    return Rect.fromLTRB(
      lamp.left + lamp.width * 0.16,
      lamp.top,
      lamp.left + lamp.width * 0.83,
      lamp.top + lamp.height * 0.87,
    );
  }

  /// The pieces of a picture of the painting's first [height] points, [image]
  /// large: from where in it to where on the screen.
  Iterable<(Rect, Rect)> pieces(double height, Size image) sync* {
    final (across, by) = (image.width, image.height / height);
    for (var i = 1; i < edges.length; i++) {
      final (from, top) = edges[i - 1];
      if (from >= height) return;
      final to = math.min(edges[i].$1, height);
      yield (
        Rect.fromLTRB(0, from * by, across, to * by),
        Rect.fromLTRB(0, top, size.width, down(to)),
      );
    }
  }

  @override
  bool operator ==(Object other) =>
      other is BoardBands &&
      other.size == size &&
      other.shape == shape &&
      other.edges[1] == edges[1];

  @override
  int get hashCode => Object.hash(size, shape, edges[1]);
}
