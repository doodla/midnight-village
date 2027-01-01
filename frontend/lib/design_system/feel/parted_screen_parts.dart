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

/// A path up to the screen, split at each clip so that the part's
/// outline can be tested in the clip's own coordinates.
class _Path {
  const _Path(this.transform, this.alpha, this.depth, this.holder, this.clip);

  final Matrix4 transform;
  final double alpha;
  final int depth;
  final RenderPartMark? holder;
  final (Rect, _Path)? clip;
}

/// Each child-to-parent step is read once, however many parts share it.
class _Paths {
  _Paths(this.screen) {
    _paths[screen] = _Path(Matrix4.identity(), 1, 0, null, null);
  }

  final RenderPartedScreen screen;
  final _paths = <RenderObject, _Path?>{};

  _Path? _path(RenderObject child) =>
      _paths.putIfAbsent(child, () => _step(child));

  _Path? _step(RenderObject child) {
    final parent = child.parent;
    if (parent == null) return null;
    final above = _path(parent);
    if (above == null) return null;
    var alpha = above.alpha;
    var depth = above.depth;
    var holder = above.holder;
    switch (parent) {
      case RenderPartMark() when screen._roll.holds(parent):
        depth++;
        holder = parent;
      case RenderShaderMask():
      case RenderOffstage(offstage: true):
        return null;
      case RenderIndexedStack(:final index):
        var i = 0;
        for (
          var at = parent.firstChild;
          at != child;
          at = parent.childAfter(at!)
        ) {
          i++;
        }
        if (i != index) return null;
      case RenderOpacity(:final opacity):
        alpha *= opacity;
      case RenderAnimatedOpacity(:final opacity):
        alpha *= opacity.value;
    }
    final clip = parent.describeApproximatePaintClip(child);
    final transform = clip == null
        ? above.transform.clone()
        : Matrix4.identity();
    parent.applyPaintTransform(child, transform);
    return _Path(
      transform,
      alpha,
      depth,
      holder,
      clip == null ? above.clip : (clip.inflate(0.5), above),
    );
  }

  /// The transform, ink, nesting depth and innermost holder of a part
  /// drawn on its own. A clipped or masked part stays on its paper.
  (Matrix4, double, int, RenderPartMark?)? place(RenderPartMark mark) {
    final path = _path(mark);
    if (path == null) return null;
    final transform = path.clip == null
        ? path.transform
        : path.transform.clone();
    var clip = path.clip;
    while (clip != null) {
      final (room, above) = clip;
      final rect = MatrixUtils.transformRect(
        transform,
        Offset.zero & mark.size,
      );
      if (!room.contains(rect.topLeft) || !room.contains(rect.bottomRight)) {
        return null;
      }
      transform.leftMultiply(above.transform);
      clip = above.clip;
    }
    return (transform, path.alpha, path.depth, path.holder);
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
}

class _Parts {
  const _Parts(this.parts, this.ground);

  final List<_Part> parts;
  final PartLook ground;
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
