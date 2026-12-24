part of 'held_face.dart';

/// Lays the portrait (first child) over the words (second), [gap]
/// apart when there are any. The portrait is as tall as [height] leaves
/// ([fill]) or [natural], whichever is less (otherwise), and never less than
/// [least]: when the words leave it less, [onCramped] is told (the words step
/// down), and the whole is taller than [height] (the caller sets it smaller).
/// A portrait that comes in [steps] is as tall as the largest that fits.
class _PortraitOverWords extends MultiChildRenderObjectWidget {
  const _PortraitOverWords({
    required this.height,
    required this.fill,
    required this.least,
    required this.natural,
    required this.steps,
    required this.gap,
    required this.onCramped,
    required super.children,
  });

  final double height;
  final bool fill;

  /// The least height the portrait keeps, and the most it needs.
  final double least;
  final double natural;

  /// The portrait's heights, the tallest first; null: any height.
  final List<double>? steps;

  /// Between the portrait and the words.
  final double gap;
  final VoidCallback? onCramped;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPortraitOverWords(
        height: height,
        fill: fill,
        least: least,
        natural: natural,
        steps: steps,
        gap: gap,
        onCramped: onCramped,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPortraitOverWords renderObject,
  ) => renderObject
    ..height = height
    ..fill = fill
    ..least = least
    ..natural = natural
    ..steps = steps
    ..gap = gap
    ..onCramped = onCramped;
}

class _Slot extends ContainerBoxParentData<RenderBox> {}

class _RenderPortraitOverWords extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _Slot>,
        RenderBoxContainerDefaultsMixin<RenderBox, _Slot> {
  _RenderPortraitOverWords({
    required double height,
    required bool fill,
    required double least,
    required double natural,
    required List<double>? steps,
    required double gap,
    this.onCramped,
  }) : _height = height,
       _fill = fill,
       _least = least,
       _natural = natural,
       _steps = steps,
       _gap = gap;

  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  List<double>? _steps;
  set steps(List<double>? value) {
    if (listEquals(value, _steps)) return;
    _steps = value;
    markNeedsLayout();
  }

  double _natural;
  set natural(double value) {
    if (value == _natural) return;
    _natural = value;
    markNeedsLayout();
  }

  double _least;
  set least(double value) {
    if (value == _least) return;
    _least = value;
    markNeedsLayout();
  }

  double _height;
  set height(double value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  bool _fill;
  set fill(bool value) {
    if (value == _fill) return;
    _fill = value;
    markNeedsLayout();
  }

  VoidCallback? onCramped;

  RenderBox get _portrait => firstChild!;
  RenderBox get _words => childAfter(_portrait)!;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _Slot) child.parentData = _Slot();
  }

  /// The portrait's height over words [words] tall, and whether that is the
  /// least it keeps (the words cramp it).
  (double, bool) _portraitFor(double words) {
    final room = _height - words - _gapOver(words);
    final wanted = _fill && _height.isFinite ? room : math.min(_natural, room);
    if (wanted < _least) return (_least, true);
    final step = _steps?.firstWhere(
      (step) => step <= wanted,
      orElse: () => _least,
    );
    return (step ?? wanted, false);
  }

  double _gapOver(double words) => words > 0 ? _gap : 0;

  double _heightFor(double words) =>
      _portraitFor(words).$1 + _gapOver(words) + words;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final width = constraints.maxWidth;
    final words = _words
        .getDryLayout(BoxConstraints.tightFor(width: width))
        .height;
    return constraints.constrain(Size(width, _heightFor(words)));
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    _words.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    final (portrait, cramped) = _portraitFor(_words.size.height);
    if (cramped) onCramped?.call();
    _portrait.layout(BoxConstraints.tight(Size(width, portrait)));
    (_portrait.parentData! as _Slot).offset = Offset.zero;
    final words = portrait + _gapOver(_words.size.height);
    (_words.parentData! as _Slot).offset = Offset(0, words);
    size = constraints.constrain(Size(width, words + _words.size.height));
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _words.getMaxIntrinsicWidth(double.infinity);

  @override
  double computeMinIntrinsicHeight(double width) =>
      _heightFor(_words.getMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _heightFor(_words.getMaxIntrinsicHeight(width));

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
