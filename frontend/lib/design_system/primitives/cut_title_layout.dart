part of 'cut_title.dart';

// How `CutTitle` stands over what is under it, giving way where the page has
// not the room. Part of cut_title.dart.

/// Lays [children] out as a title over what stands under it: the second
/// child at its own height, the first given the room the page has left
/// over [hold] (the second child's own height when null) and no less than
/// its least, [gap] between them, the title centred.
class _GiveWay extends MultiChildRenderObjectWidget {
  const _GiveWay({
    required this.room,
    required this.keyboard,
    required this.gap,
    required this.hold,
    required super.children,
  });

  final double? room;
  final bool keyboard;
  final double gap;
  final double? hold;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGiveWay(room, gap, hold, keyboard: keyboard);

  @override
  void updateRenderObject(BuildContext context, _RenderGiveWay renderObject) =>
      renderObject
        ..room = room
        ..keyboard = keyboard
        ..gap = gap
        ..hold = hold;
}

class _GiveWayData extends ContainerBoxParentData<RenderBox> {}

class _RenderGiveWay extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _GiveWayData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _GiveWayData>
    implements HeldBox {
  _RenderGiveWay(this._room, this._gap, this._hold, {required bool keyboard})
    : _keyboard = keyboard;

  double? _hold;
  set hold(double? value) {
    if (value == _hold) return;
    _hold = value;
    markNeedsLayout();
  }

  @override
  double growth = 0;

  bool _keyboard;
  set keyboard(bool value) {
    if (value == _keyboard) return;
    _keyboard = value;
    markNeedsLayout();
  }

  /// The title steps aside: the keyboard is up and it has not the room for
  /// its full size.
  bool _aside = false;

  double? _room;
  set room(double? value) {
    if (value == _room) return;
    _room = value;
    markNeedsLayout();
  }

  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _GiveWayData) child.parentData = _GiveWayData();
  }

  RenderBox get _title => firstChild!;
  RenderBox get _below => childAfter(firstChild!)!;

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
    _title.getMinIntrinsicWidth(double.infinity),
    _below.getMinIntrinsicWidth(double.infinity),
  );

  @override
  double computeMaxIntrinsicWidth(double height) => math.max(
    _title.getMaxIntrinsicWidth(double.infinity),
    _below.getMaxIntrinsicWidth(double.infinity),
  );

  @override
  double computeMinIntrinsicHeight(double width) =>
      _title.getMinIntrinsicHeight(width) +
      _gap +
      _below.getMinIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _title.getMaxIntrinsicHeight(width) +
      _gap +
      _below.getMaxIntrinsicHeight(width);

  /// The title's constraints over a [belowHeight] tall part.
  BoxConstraints _titleRoom(BoxConstraints constraints, double belowHeight) {
    final width = constraints.maxWidth;
    final room = math.min(constraints.maxHeight, _room ?? double.infinity);
    final least = _title.getMinIntrinsicHeight(width);
    return BoxConstraints(
      maxWidth: width,
      maxHeight: math.max(least, room - belowHeight - _gap),
    );
  }

  /// The height the title stands over: [_hold], or with the keyboard up
  /// (the form rides on it, the title with it) what [below] takes.
  double _held(double below) =>
      _keyboard ? math.max(below, _hold ?? below) : _hold ?? below;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final below = _below.getDryLayout(
      BoxConstraints.tightFor(width: constraints.maxWidth),
    );
    final held = _held(below.height);
    final top = _title.getDryLayout(_titleRoom(constraints, held));
    return constraints.constrain(
      Size(
        constraints.maxWidth,
        top.height + _gap + math.max(held, below.height),
      ),
    );
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    _below.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    final below = _below.size.height;
    final held = _held(below);
    final room = _titleRoom(constraints, held);
    final title = _title;
    final letters = _lettersIn(title);
    _aside = _keyboard && letters != null && !letters.fitsWhole(room);
    letters?.shown = !_aside;
    title.layout(room, parentUsesSize: true);
    final top = _aside ? 0.0 : title.size.height + _gap;
    (_title.parentData! as _GiveWayData).offset = Offset(
      (width - _title.size.width) / 2,
      0,
    );
    (_below.parentData! as _GiveWayData).offset = Offset(0, top);
    growth = math.max(0, below - held);
    size = constraints.constrain(Size(width, top + math.max(held, below)));
  }

  /// The letters under [title]'s own wrappers (its heading).
  static _RenderCutLetters? _lettersIn(RenderObject? title) => switch (title) {
    _RenderCutLetters() => title,
    RenderProxyBox(:final child) => _lettersIn(child),
    _ => null,
  };

  @override
  bool paintsChild(RenderBox child) => !(_aside && identical(child, _title));

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (!_aside) visitor(_title);
    visitor(_below);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_aside) context.paintChild(_title, offset + _offsetOf(_title));
    context.paintChild(_below, offset + _offsetOf(_below));
  }

  static Offset _offsetOf(RenderBox child) =>
      (child.parentData! as _GiveWayData).offset;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
