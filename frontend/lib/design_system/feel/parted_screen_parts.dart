part of 'parted_screen.dart';

/// The two screens of one change, each told the other: a part that
/// reshapes finds its twin here.
class PartPair {
  final _screens = <RenderPartedScreen>{};

  /// The other screen's one part named [name] and its place in [screen],
  /// laid out; null when it has none, or more than one, or it is the
  /// arriving screen's and was laid out after its start.
  Rect? twin(RenderPartedScreen screen, Object name) {
    for (final other in _screens) {
      if (other == screen || !other.attached || !other.hasSize) continue;
      if (!other._leaving && !other._onTime.contains(name)) return null;
      final marks = [
        for (final mark in other._roll.marks)
          if (mark.name == name && mark.attached && mark.hasSize) mark,
      ];
      if (marks.length != 1 || !_laidOut(marks.single) || !_laidOut(screen)) {
        return null;
      }
      return MatrixUtils.transformRect(
        marks.single.getTransformTo(screen),
        Offset.zero & marks.single.size,
      );
    }
    return null;
  }

  /// Whether every box from [box] up has its size, so a transform across
  /// the two screens can be read in the middle of a layout.
  static bool _laidOut(RenderObject box) {
    for (RenderObject? at = box; at != null; at = at.parent) {
      if (at is RenderBox && !at.hasSize) return false;
    }
    return true;
  }
}

/// How a part, or the ground, looks at a moment of its change.
class PartLook {
  const PartLook({this.height = 1, this.alpha = 1, this.moving = false});

  static const up = PartLook();
  static const gone = PartLook(height: 0, alpha: 0);

  /// Its height as a share of its own, toward its bottom edge: 0 flat, 1
  /// standing (standing up passes 1 a little).
  final double height;
  final double alpha;
  final bool moving;

  /// How much a control in it can be read and used: standing still, all.
  double get ink => alpha * (1 - (height - 1).abs()).clamp(0, 1);

  /// How far it is turned back on its hinge from upright, in radians, for
  /// it to stand [height] of its own: flat at a right angle, and leaning
  /// toward the eye a little while it stands past upright.
  double get tilt =>
      height <= 1 ? math.acos(height.clamp(0, 1)) : -(height - 1) * math.pi / 2;
}

class _Part {
  const _Part(
    this.mark,
    this.transform,
    this.rect,
    this.alpha,
    this.depth,
    this.look,
    this.twin,
  );

  final RenderPartMark mark;
  final Matrix4 transform;
  final Rect rect;
  final double alpha;

  /// How many parts it sits in: drawn over them.
  final int depth;
  final PartLook look;

  /// Where it goes as it folds (its twin's place) and how far it is there.
  final (Rect, double)? twin;

  /// Stands where it rests, as drawn in the screen: every part so, the
  /// screen is painted as it is.
  bool get rests => look.height == 1 && look.alpha == 1 && (twin?.$2 ?? 0) == 0;

  /// On its way: by its look, or between its twin's outline and its own.
  bool get moves => look.moving || (twin != null && twin!.$2 % 1 != 0);
}

class _Parts {
  const _Parts(
    this.parts,
    this.ground,
    this.since,
    this.next, {
    required this.all,
  });

  final List<_Part> parts;
  final PartLook ground;

  /// When this was, and when the next of them begins to move, on the
  /// change's clock.
  final double since;
  final double next;

  /// Every mark on the screen was found: moved on its own, or left on the
  /// paper it is on ([PhaseChange.onPaper]).
  final bool all;

  bool looksAs(_Parts? other) {
    if (other == null || parts.length != other.parts.length) return false;
    for (var i = 0; i < parts.length; i++) {
      final (x, y) = (parts[i], other.parts[i]);
      if (x.mark != y.mark ||
          x.rect != y.rect ||
          x.alpha != y.alpha ||
          x.twin != y.twin ||
          x.look.height != y.look.height ||
          x.look.alpha != y.look.alpha) {
        return false;
      }
    }
    return true;
  }

  /// Nothing of it has moved on by [t].
  bool stillAt(double t) =>
      t >= since &&
      t < next &&
      !ground.moving &&
      !parts.any((part) => part.moves);
}

/// One part's face, moved to where it is (toward its twin's place) and
/// turned back on its bottom edge, in the layers [layers] keeps for it.
/// False: nothing of it shows.
bool _paintPart(
  PaintingContext context,
  Offset offset,
  _Part part,
  Map<RenderPartMark, (LayerHandle<TransformLayer>, LayerHandle<OpacityLayer>)>
  layers,
) {
  final look = part.look;
  final alpha = look.alpha * part.alpha;
  final face = part.mark.child;
  if (!RenderPartedScreen._placed(part.mark) ||
      alpha <= 0 ||
      look.height < 1e-3 ||
      face == null) {
    return false;
  }
  final size = part.mark.size;
  final transform = Matrix4.translationValues(offset.dx, offset.dy, 0);
  if (part.twin case (final place, final k)) {
    final to = Rect.lerp(part.rect, place, k)!;
    transform
      ..translateByDouble(to.left, to.top, 0, 1)
      ..scaleByDouble(
        to.width / part.rect.width,
        to.height / part.rect.height,
        1,
        1,
      )
      ..translateByDouble(-part.rect.left, -part.rect.top, 0, 1);
  }
  final turn = Matrix4.identity()
    ..setEntry(3, 2, 1 / Sizes.eye)
    ..rotateX(-look.tilt);
  transform
    ..multiply(part.transform)
    ..translateByDouble(size.width / 2, size.height, 0, 1)
    ..multiply(turn)
    ..translateByDouble(-size.width / 2, -size.height, 0, 1);
  final (moved, faded) = layers.putIfAbsent(
    part.mark,
    () => (LayerHandle<TransformLayer>(), LayerHandle<OpacityLayer>()),
  );
  moved.layer = context.pushTransform(true, Offset.zero, transform, (
    context,
    offset,
  ) {
    if (alpha >= 1) {
      faded.layer = null;
      context.paintChild(face, offset);
    } else {
      faded.layer = context.pushOpacity(
        offset,
        (alpha * 255).round(),
        (context, offset) => context.paintChild(face, offset),
        oldLayer: faded.layer,
      );
    }
  }, oldLayer: moved.layer);
  return true;
}
