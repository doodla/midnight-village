part of 'held_face.dart';

/// Lays the portrait (first child) over the words (second), [HeldFace.gap]
/// apart. The portrait is as tall as [height] leaves ([fill]) or its
/// natural shape, whichever is less (otherwise), and never less than
/// [HeldFace.minPortraitShare] of the width: when the words leave it less,
/// [onCramped] is told (the words step down), and the whole is taller than
/// [height] (the caller sets it smaller).
class _PortraitOverWords extends MultiChildRenderObjectWidget {
  const _PortraitOverWords({
    required this.height,
    required this.fill,
    required this.least,
    required this.leastHeight,
    required this.onCramped,
    required super.children,
  });

  final double height;
  final bool fill;

  /// The least share of the width the portrait keeps.
  final double least;

  /// The least height the portrait keeps, whatever the width (a team's
  /// cards, as words).
  final double leastHeight;
  final VoidCallback? onCramped;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPortraitOverWords(
        height: height,
        fill: fill,
        least: least,
        leastHeight: leastHeight,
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
    ..leastHeight = leastHeight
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
    required double leastHeight,
    this.onCramped,
  }) : _height = height,
       _fill = fill,
       _least = least,
       _leastHeight = leastHeight;

  double _leastHeight;
  set leastHeight(double value) {
    if (value == _leastHeight) return;
    _leastHeight = value;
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

  /// The portrait's height for [width] under words [words] tall, and
  /// whether that is the least it keeps (the words cramp it).
  (double, bool) _portraitFor(double width, double words) {
    final least = math.max(width * _least, _leastHeight);
    final room = _height - words - HeldFace.gap;
    final wanted = _fill && _height.isFinite
        ? room
        : math.min(width * HeldFace.portraitShape, room);
    return wanted < least ? (least, true) : (wanted, false);
  }

  double _heightFor(double width, double words) =>
      _portraitFor(width, words).$1 + HeldFace.gap + words;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final width = constraints.maxWidth;
    final words = _words
        .getDryLayout(BoxConstraints.tightFor(width: width))
        .height;
    return constraints.constrain(Size(width, _heightFor(width, words)));
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    _words.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    final (portrait, cramped) = _portraitFor(width, _words.size.height);
    if (cramped) onCramped?.call();
    _portrait.layout(BoxConstraints.tight(Size(width, portrait)));
    (_portrait.parentData! as _Slot).offset = Offset.zero;
    (_words.parentData! as _Slot).offset = Offset(0, portrait + HeldFace.gap);
    size = constraints.constrain(
      Size(width, portrait + HeldFace.gap + _words.size.height),
    );
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _words.getMaxIntrinsicWidth(double.infinity);

  @override
  double computeMinIntrinsicHeight(double width) =>
      _heightFor(width, _words.getMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _heightFor(width, _words.getMaxIntrinsicHeight(width));

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
