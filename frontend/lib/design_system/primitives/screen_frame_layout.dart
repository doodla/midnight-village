part of 'screen_frame.dart';

// How `ScreenFrame` lays its body out: the fading scroll, the slot above the rest, and
// the art drawn over or above the body. Part of screen_frame.dart.

/// How a picture sits across the top of a screen, from the mocks. All three
/// grow by the status bar's height, so on a phone with a notch the picture
/// still reaches the top and the body still starts below the bar.
enum TopArtLayout {
  /// A scene (what a screen that names no other has): 330 tall, the body from
  /// 282, fading from 160.
  scene(height: 330, bodyTop: 282, fadeFrom: 160),

  /// A strip (S02 the table): 180 tall, the body from 118, fading from 80.
  banner(height: 180, bodyTop: 118, fadeFrom: 80),

  /// A backdrop behind the whole top of the screen (S04 your card): 520 tall,
  /// the body from 52, fading from 300.
  backdrop(height: 520, bodyTop: 52, fadeFrom: 300),

  /// A scene placed by the page alone (S01 Join and the opening wait): the
  /// whole picture at the page's width, its foot [artFoot] above the body's
  /// foot, so 01's title stands in its grass (the owner's pick, 29 November
  /// 2026), and its top off the page where that leaves no room. It never
  /// moves with the body's height or the keyboard; the body sits at the
  /// page's foot (by its held shape, `HeldBox`, where it has one) and
  /// scrolls over it when it cannot fit.
  fill(height: 330, bodyTop: 230, fadeFrom: 160, artFoot: 295),

  /// A quiet strip behind a title (S06 the night board): 170 tall, the body
  /// from the top margin (where a screen with no picture starts it), the
  /// picture under a veil of the ground so the title is the loudest thing,
  /// fading from 100.
  strip(height: 170, bodyTop: Space.screenTop, fadeFrom: 100, veil: 0.5);

  const TopArtLayout({
    required this.height,
    required this.bodyTop,
    required this.fadeFrom,
    this.veil = 0,
    this.artFoot = 0,
  });

  final double height;
  final double bodyTop;
  final double fadeFrom;

  /// [fill]: how far above the body's foot the picture's foot stands.
  final double artFoot;

  /// How much of the ground lies over the whole picture (0 none), for a
  /// picture that must stay behind what is written on it.
  final double veil;
}

/// A part of a body that scrolls only when it cannot fit.
///
/// A part of a `fitsHeight` body (the vote's rows at ten long names on a small phone at large text), with the
/// same hint as a scrolling body: while there is more below, the ground
/// fades in over its lower edge.
class FadingScroll extends StatelessWidget {
  const FadingScroll({super.key, this.controller, required this.child});

  final ScrollController? controller;
  final Widget child;

  /// How tall the fade over the foot of a [view] this tall is while [below]
  /// of the child lies past the edge: what it covers is out of view.
  static double fadeOver(double below, double view) => math.max(
    0.0,
    math.min(
      below,
      math.min(_ScrollBody.fadeMost, view * _ScrollBody.fadeShare),
    ),
  );

  @override
  Widget build(BuildContext context) => _ScrollBody(
    controller: controller,
    fadeTo: context.ground.ground,
    bottom: 0,
    child: child,
  );
}

/// The body, scrolling when it does not fit. While there is more below, the
/// ground fades in over its lower edge: the board, the list or the text goes
/// on past the button.
class _ScrollBody extends StatefulWidget {
  const _ScrollBody({
    this.controller,
    required this.fadeTo,
    required this.bottom,
    this.fade = fadeMost,
    required this.child,
  });

  /// Null: its own.
  final ScrollController? controller;
  final Color fadeTo;
  final double bottom;

  /// The most of the fade here.
  final double fade;
  final Widget child;

  /// How tall the fade is: tall enough that what runs on under the pinned
  /// actions visibly dissolves well before them (11's night, cold read on
  /// the real screens), never a line cut at the edge. Never taller than
  /// what is still below: a body a few pixels too tall (a held box's lift)
  /// does not grey out its last row (playtest: the Troublemaker chip on 08
  /// read as not in play).
  static const fadeMost = Space.xxl * 2;

  /// The most of the view the fade covers: in a low one the first row stays
  /// clear.
  static const fadeShare = 0.4;

  @override
  State<_ScrollBody> createState() => _ScrollBodyState();
}

class _ScrollBodyState extends State<_ScrollBody> {
  final _scroll = ScrollController();

  /// How much of the body is below the edge, up to the fade's height.
  var _below = 0.0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _measure(ScrollMetricsNotification note) {
    // Only the last of it changes the fade: no rebuild per scrolled pixel.
    final below = FadingScroll.fadeOver(
      note.metrics.extentAfter,
      note.metrics.viewportDimension,
    );
    if (below != _below) setState(() => _below = below);
    return false;
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      NotificationListener<ScrollMetricsNotification>(
        onNotification: _measure,
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (note) => _measure(
            ScrollMetricsNotification(metrics: note.metrics, context: context),
          ),
          child: SingleChildScrollView(
            controller: widget.controller ?? _scroll,
            padding: EdgeInsets.only(bottom: widget.bottom),
            child: widget.child,
          ),
        ),
      ),
      if (_below > 0)
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: math.min(_below, widget.fade),
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [widget.fadeTo.withValues(alpha: 0), widget.fadeTo],
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// A top slot at its own height, then the rest of [viewport] for the
/// body, never less than [minRest]: one screen when they fit; taller, to
/// scroll, when the slot leaves too little (never an overflow).
class _SlotThenRest extends MultiChildRenderObjectWidget {
  const _SlotThenRest({
    required this.viewport,
    required this.minRest,
    required super.children,
  });

  final double viewport;
  final double minRest;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSlotThenRest(viewport: viewport, minRest: minRest);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSlotThenRest renderObject,
  ) => renderObject
    ..viewport = viewport
    ..minRest = minRest;
}

class _SlotThenRestData extends ContainerBoxParentData<RenderBox> {}

class _RenderSlotThenRest extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SlotThenRestData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SlotThenRestData> {
  _RenderSlotThenRest({required double viewport, required double minRest})
    : _viewport = viewport,
      _minRest = minRest;

  double _viewport;
  set viewport(double value) {
    if (value == _viewport) return;
    _viewport = value;
    markNeedsLayout();
  }

  double _minRest;
  set minRest(double value) {
    if (value == _minRest) return;
    _minRest = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SlotThenRestData) {
      child.parentData = _SlotThenRestData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final slot = firstChild!;
    final rest = childAfter(slot)!;
    slot.layout(
      BoxConstraints(minWidth: width, maxWidth: width),
      parentUsesSize: true,
    );
    final restHeight = math.max(_viewport - slot.size.height, _minRest);
    rest.layout(BoxConstraints.tightFor(width: width, height: restHeight));
    (slot.parentData! as _SlotThenRestData).offset = Offset.zero;
    (rest.parentData! as _SlotThenRestData).offset = Offset(
      0,
      slot.size.height,
    );
    size = constraints.constrain(Size(width, slot.size.height + restHeight));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// The foot: the actions in their row, and what stands over and under it.
extension _Foot on ScreenFrame {
  bool get _hasFoot => actions.isNotEmpty || overFoot != null;

  Widget get _actions {
    final over = overFoot;
    if (over != null && actions.isEmpty) return UntilFootTaken(child: over);
    final row = FootRow(
      aside: aside,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: actionGap,
        children: actions,
      ),
    );
    final under = underActions;
    // A column even round the row alone: what comes over it or goes leaves
    // the button as it is, with what it is in the middle of.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: actionGap,
      children: [
        if (over != null) UntilFootTaken(child: over),
        row,
        if (under != null)
          Padding(
            padding: const EdgeInsets.only(left: FootRow.words - FootRow.edge),
            child: UntilFootTaken(child: under),
          ),
      ],
    );
  }
}

/// [TopArtLayout.fill]'s picture, placed by the page alone: the whole scene
/// at [width] (never cropped), its foot [TopArtLayout.artFoot] above [foot],
/// the body's foot on the page without the keyboard; never lower than its
/// top at the page's top. The body's height and the keyboard never move it,
/// so the opening wait and every state of 01 draw it in one place.
class _FillArt extends StatelessWidget {
  const _FillArt({
    required this.art,
    required this.width,
    required this.foot,
    required this.fadeTo,
    required this.above,
    this.on,
  });

  final ArtImage art;
  final double width;
  final double foot;
  final Color fadeTo;
  final double above;
  final (Offset, Widget)? on;

  @override
  Widget build(BuildContext context) {
    const layout = TopArtLayout.fill;
    final shape = width * art.pixels.height / art.pixels.width;
    return Positioned(
      top: math.min(0, foot - above - shape),
      left: 0,
      width: width,
      height: shape,
      child: IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: [
            _TopArt(
              picture: ArtPicture(art),
              fadeTo: fadeTo,
              fadeFrom: 1 - (layout.height - layout.fadeFrom) / shape,
            ),
            if (on case (final spot, final child))
              CustomSingleChildLayout(delegate: _AtSpot(spot), child: child),
          ],
        ),
      ),
    );
  }
}

/// A child under a spot of the picture, inside the page's gutters.
class _AtSpot extends SingleChildLayoutDelegate {
  const _AtSpot(this.spot);

  final Offset spot;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints box) =>
      BoxConstraints(maxWidth: box.maxWidth - 2 * Space.gutter);

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
    (spot.dx * size.width - child.width / 2).clamp(
      Space.gutter,
      size.width - Space.gutter - child.width,
    ),
    spot.dy * size.height,
  );

  @override
  bool shouldRelayout(_AtSpot old) => old.spot != spot;
}

/// [children] in a column at the foot of a box at least [minHeight] tall,
/// [top] (the status bar) kept clear above them: a body that needs more
/// room makes the page taller, to scroll, never starts under the bar. A
/// body placed by a held shape ([HeldBox], 01's title) stands where that
/// shape would: what it grows past it pushes the lines under it down.
class _AtFoot extends MultiChildRenderObjectWidget {
  const _AtFoot({
    required this.minHeight,
    required this.top,
    this.rest,
    this.bodyMost = double.infinity,
    required super.children,
  });

  final double minHeight;
  final double top;

  /// The page's height with the keyboard down, when the keyboard comes up over
  /// what follows the body: all stands as at rest, but the body's end never
  /// lies lower than [bodyMost].
  final double? rest;
  final double bodyMost;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderAtFoot(minHeight, top, rest, bodyMost);

  @override
  void updateRenderObject(BuildContext context, _RenderAtFoot renderObject) =>
      renderObject
        ..minHeight = minHeight
        ..top = top
        ..rest = rest
        ..bodyMost = bodyMost;
}

class _AtFootData extends ContainerBoxParentData<RenderBox> {}

class _RenderAtFoot extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _AtFootData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _AtFootData> {
  _RenderAtFoot(this._minHeight, this._top, this._rest, this._bodyMost);

  double? _rest;
  set rest(double? value) {
    if (value == _rest) return;
    _rest = value;
    markNeedsLayout();
  }

  double _bodyMost;
  set bodyMost(double value) {
    if (value == _bodyMost) return;
    _bodyMost = value;
    markNeedsLayout();
  }

  double _minHeight;
  set minHeight(double value) {
    if (value == _minHeight) return;
    _minHeight = value;
    markNeedsLayout();
  }

  double _top;
  set top(double value) {
    if (value == _top) return;
    _top = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _AtFootData) child.parentData = _AtFootData();
  }

  /// What [child] grew past its held shape: the first [HeldBox] down its
  /// line of single children.
  static double _growthOf(RenderObject? child) => switch (child) {
    final HeldBox held => held.growth,
    RenderObjectWithChildMixin<RenderBox>(:final child) => _growthOf(child),
    _ => 0,
  };

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    var total = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      child.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      total += child.size.height;
    }
    final growth = _growthOf(firstChild);
    final inner = math.max(0.0, (_rest ?? _minHeight) - _top);
    var y = _top + math.max(0.0, inner - (total - growth));
    if (_rest != null) {
      final body = (firstChild?.size.height ?? 0) - growth;
      y = math.max(_top, math.min(y, _bodyMost - body));
    }
    for (var child = firstChild; child != null; child = childAfter(child)) {
      (child.parentData! as _AtFootData).offset = Offset(0, y);
      y += child.size.height;
    }
    size = constraints.constrain(Size(width, math.max(_minHeight, y)));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// The top picture, its lower part fading into the ground.
class _TopArt extends StatelessWidget {
  const _TopArt({
    required this.picture,
    required this.fadeTo,
    required this.fadeFrom,
    this.veil = 0,
  });

  final Widget picture;
  final Color fadeTo;

  /// The share of [fadeTo] laid over the whole picture.
  final double veil;

  /// Where the fade starts, as a fraction of the height.
  final double fadeFrom;

  @override
  Widget build(BuildContext context) {
    // Dressed up, the ground under the picture is the mood (a lit pool, a
    // vignette), never one flat colour: the picture's own paper thins away
    // into it, so no seam shows where the picture ends and the form lies on
    // its foreground. Its own layer, painted once.
    if (context.dress.isPaper && veil == 0) {
      return RepaintBoundary(
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [fadeFrom.clamp(0, 1), 1],
            colors: [fadeTo, fadeTo.withValues(alpha: 0)],
          ).createShader(rect),
          child: picture,
        ),
      );
    }
    return _plain();
  }

  Widget _plain() => Stack(
    fit: StackFit.expand,
    children: [
      picture,
      if (veil > 0) ColoredBox(color: fadeTo.withValues(alpha: veil)),
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [fadeFrom.clamp(0, 1), 1],
            colors: [fadeTo.withValues(alpha: 0), fadeTo],
          ),
        ),
      ),
    ],
  );
}

/// The screen's ground colour, [ink] of it, in its own paint.
class GroundPaint extends CustomPainter {
  GroundPaint(this.color, this.ink) : super(repaint: ink);

  final Color color;
  final Animation<double> ink;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Offset.zero & size,
    Paint()..color = color.withValues(alpha: color.a * ink.value),
  );

  @override
  bool shouldRepaint(GroundPaint old) => old.color != color || old.ink != ink;
}
