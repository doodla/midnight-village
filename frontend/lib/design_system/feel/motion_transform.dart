import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Moves [child] by paint alone. Flutter uses the same matrix for the
/// picture, hit tests and semantics. No new layer is added at rest.
///
/// Use when an animation changes only a transform. Read inherited values
/// in build and capture those values in [matrix]. It can run outside build,
/// and a repeated value (a waiting step of a wave) costs nothing.
class MotionTransform extends SingleChildRenderObjectWidget {
  const MotionTransform({
    super.key,
    required this.animation,
    required this.matrix,
    this.alignment,
    required Widget child,
  }) : super(child: child);

  final Animation<double> animation;
  final Matrix4 Function(double value) matrix;
  final Alignment? alignment;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMotionTransform(animation, matrix, alignment);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderMotionTransform)
      ..alignment = alignment
      ..follow(animation, matrix);
  }
}

class _RenderMotionTransform extends RenderTransform {
  _RenderMotionTransform(this._animation, this._matrix, Alignment? alignment)
    : super(transform: Matrix4.identity(), alignment: alignment);

  Animation<double> _animation;
  Matrix4 Function(double value) _matrix;
  double? _last;

  void follow(Animation<double> animation, Matrix4 Function(double) matrix) {
    if (!identical(_animation, animation)) {
      if (attached) _animation.removeListener(_move);
      _animation = animation;
      if (attached) _animation.addListener(_move);
    }
    if (matrix != _matrix) {
      _matrix = matrix;
      _last = null;
    }
    _move();
  }

  void _move() {
    final value = _animation.value;
    if (value == _last) return;
    _last = value;
    transform = _matrix(value);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _animation.addListener(_move);
    _move();
  }

  @override
  void detach() {
    _animation.removeListener(_move);
    super.detach();
  }
}
