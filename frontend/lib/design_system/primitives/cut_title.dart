import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../skin/dress.dart';
import '../skin/skin.dart';
import '../skin/paper_parts.dart';
import 'fit_line.dart';
import 'paper_grain.dart';

/// The game's name, cut from paper (01).
///
/// Its letters stand in the scene (01 and the opening wait), with [below]
/// (01's form) standing under it, [gap] apart. One centred block, a line a
/// word. Each letter is its own piece: the ground's paper with the grain, a
/// thin darker cut side under it, and the title's own shadow
/// (`TitleShadow`), turned and nudged a little by a
/// hand whose jitter is fixed (`TitleParts.seed`): every frame and every
/// phone draws the same title, right in its first frame, never animated.
///
/// It keeps its size whatever the phone's text size. Where the page has not
/// the room for both (a short phone, large text, the keyboard), the title
/// gives way: it is set smaller, down to `TitleParts.least`, so [below]
/// keeps its place; it is never cut. A screen reader hears it once, as a
/// heading. On a plain screen it is today's one line of the hero title.
class CutTitle extends StatelessWidget {
  const CutTitle(this.text, {super.key, required this.below, this.gap = 0});

  final String text;
  final Widget below;
  final double gap;

  /// The size the letters of [render] are drawn at, where it draws a cut
  /// title's letters (the screen sweep's rule reads it); else null.
  @visibleForTesting
  static double? letterSizeOf(RenderObject? render) =>
      render is _RenderCutLetters ? render.letterSize : null;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final style = skin.typography.heroTitle;
    if (!context.dress.isPaper) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: gap,
        children: [
          Semantics(header: true, child: FitLine(text, style: style)),
          below,
        ],
      );
    }
    final ground = context.ground;
    return _GiveWay(
      room: BodyRoom.of(context),
      gap: gap,
      children: [
        Semantics(
          header: true,
          label: text,
          child: _CutLetters(
            lines: text.split(RegExp(r'\s+')),
            style: style,
            parts: skin.parts.title,
            face: ground.paper,
            edge: ground.paperEdge,
            ink: ground.shadow,
          ),
        ),
        below,
      ],
    );
  }
}

/// The height a body has under a picture that fills (`TopArtLayout.fill`)
/// before its page must scroll: the phone's height left above the keyboard,
/// less the status bar and the foot. A part that can give way (the cut
/// title) sets itself smaller to keep what stands under it on the page.
class BodyRoom extends InheritedWidget {
  const BodyRoom({super.key, required this.height, required super.child});

  final double height;

  /// The room, or null where no frame says (a test, a preview).
  static double? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BodyRoom>()?.height;

  @override
  bool updateShouldNotify(BodyRoom old) => height != old.height;
}

/// The letters themselves (see [CutTitle]), drawn once into their own layer.
class _CutLetters extends LeafRenderObjectWidget {
  const _CutLetters({
    required this.lines,
    required this.style,
    required this.parts,
    required this.face,
    required this.edge,
    required this.ink,
  });

  final List<String> lines;
  final TextStyle style;
  final TitleParts parts;
  final Color face;
  final Color edge;
  final Color ink;

  @override
  _RenderCutLetters createRenderObject(BuildContext context) =>
      _RenderCutLetters(
        lines: lines,
        style: style,
        parts: parts,
        face: face,
        edge: edge,
        ink: ink,
        direction: Directionality.of(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCutLetters renderObject,
  ) => renderObject.set(
    lines: lines,
    style: style,
    parts: parts,
    face: face,
    edge: edge,
    ink: ink,
    direction: Directionality.of(context),
  );
}

/// A letter laid out once in the role's own style, where it lies in the
/// block at the role's size, and how the hand set it down.
class _Glyph {
  _Glyph(this.painter, this.at, this.turn, this.nudge);

  final TextPainter painter;
  final Offset at;
  final double turn;
  final double nudge;
}

/// The letters at the role's size: every glyph, and the box their ink fills.
class _Block {
  _Block(this.glyphs, this.ink);

  final List<_Glyph> glyphs;
  final Size ink;

  void dispose() {
    for (final g in glyphs) {
      g.painter.dispose();
    }
  }
}

class _RenderCutLetters extends RenderBox
    with RelayoutWhenSystemFontsChangeMixin {
  _RenderCutLetters({
    required List<String> lines,
    required TextStyle style,
    required TitleParts parts,
    required Color face,
    required Color edge,
    required Color ink,
    required TextDirection direction,
  }) : _lines = lines,
       _style = style,
       _parts = parts,
       _face = face,
       _edge = edge,
       _ink = ink,
       _direction = direction;

  List<String> _lines;
  TextStyle _style;
  TitleParts _parts;
  Color _face;
  Color _edge;
  Color _ink;
  TextDirection _direction;

  void set({
    required List<String> lines,
    required TextStyle style,
    required TitleParts parts,
    required Color face,
    required Color edge,
    required Color ink,
    required TextDirection direction,
  }) {
    final shape =
        !listEquals(lines, _lines) ||
        style != _style ||
        parts != _parts ||
        direction != _direction;
    final colour = face != _face || edge != _edge || ink != _ink;
    _lines = lines;
    _style = style;
    _parts = parts;
    _face = face;
    _edge = edge;
    _ink = ink;
    _direction = direction;
    if (shape) {
      _forget();
      markNeedsLayout();
    } else if (colour) {
      markNeedsPaint();
    }
  }

  _Block? _block;
  double? _letterSize;
  ui.Picture? _mask;

  /// The role's own size: the letters are laid out at it and drawn scaled.
  double get _roleSize => _style.fontSize ?? 0;

  /// The letters' full size: the hero title role's, times the skin's scale.
  double get fullSize => _roleSize * _parts.scale;

  /// The size the letters are drawn at now (smaller than [fullSize] where
  /// the title gives way).
  double get letterSize => _letterSize ?? fullSize;

  @override
  bool get isRepaintBoundary => true;

  @override
  void systemFontsDidChange() {
    super.systemFontsDidChange();
    _forget();
  }

  void _forget() {
    _block?.dispose();
    _block = null;
    _letterSize = null;
    _mask?.dispose();
    _mask = null;
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  /// The room round the letters for their turn, nudge, cut side and shadow
  /// at [size]: nothing is drawn outside the box.
  EdgeInsets _pad(double size) {
    final share = size / fullSize;
    final reach = _parts.shadow.reach(share);
    final hand = _parts.nudge + size * math.sin(_parts.turn);
    final side = math.max(reach.dx, 0.0) + hand + size * _overhang;
    return EdgeInsets.fromLTRB(
      side,
      hand + size * _overhang,
      side,
      reach.dy + _parts.edge * share + hand + size * _overhang,
    );
  }

  /// How far a glyph's ink may reach past its line box, of its size.
  static const _overhang = 0.06;

  _Block get _letters => _block ??= _lay();

  /// Every letter in the role's style, its line centred on the block's axis,
  /// the lines [TitleParts.lead] apart.
  _Block _lay() {
    final size = _roleSize;
    final style = _style.copyWith(
      letterSpacing: _parts.track * size,
      color: const Color(0xFF000000),
    );
    final track = _parts.track * size;
    final lines = [
      for (final line in _lines)
        TextPainter(
          text: TextSpan(text: line, style: style),
          textDirection: _direction,
          textScaler: TextScaler.noScaling,
        )..layout(),
    ];
    final widest = lines.fold(0.0, (w, p) => math.max(w, p.width - track));
    final hand = _parts.jitter(_lines.fold<int>(0, (n, l) => n + l.length));
    final glyphs = <_Glyph>[];
    var n = 0;
    for (final (i, painter) in lines.indexed) {
      final line = _lines[i];
      final top = i * _parts.lead * size;
      final left = (widest - (painter.width - track)) / 2;
      for (var j = 0; j < line.length; j++) {
        final boxes = painter.getBoxesForSelection(
          TextSelection(baseOffset: j, extentOffset: j + 1),
        );
        final x = boxes.isEmpty ? 0.0 : boxes.first.left;
        final letter = TextPainter(
          text: TextSpan(
            text: line[j],
            style: style.copyWith(letterSpacing: 0),
          ),
          textDirection: _direction,
          textScaler: TextScaler.noScaling,
        )..layout();
        final (turn, nudge) = hand[n++];
        glyphs.add(_Glyph(letter, Offset(left + x, top), turn, nudge));
      }
    }
    final last = lines.isEmpty ? 0.0 : lines.last.height;
    final height = (lines.length - 1) * _parts.lead * size + last;
    for (final p in lines) {
      p.dispose();
    }
    return _Block(glyphs, Size(widest, math.max(0, height)));
  }

  /// The box the letters fill at [size], padding and all.
  Size _boxAt(double size) {
    final pad = _pad(size);
    final ink = _letters.ink * (size / _roleSize);
    return Size(
      pad.left + ink.width + pad.right,
      pad.top + ink.height + pad.bottom,
    );
  }

  /// The size the letters are set at in [constraints]: their full size, or
  /// smaller (never under [TitleParts.least] of it) where it does not fit.
  double _sizeIn(BoxConstraints constraints) {
    final full = _boxAt(fullSize);
    var share = math.min(
      1.0,
      math.min(
        constraints.maxWidth / full.width,
        constraints.maxHeight / full.height,
      ),
    );
    if (share < 1) share *= _safety;
    return fullSize * math.max(share, _parts.least);
  }

  static const _safety = 0.99;

  @override
  double computeMinIntrinsicHeight(double width) =>
      _boxAt(fullSize * _parts.least).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _boxAt(_sizeIn(BoxConstraints(maxWidth: width))).height;

  @override
  double computeMinIntrinsicWidth(double height) =>
      _boxAt(fullSize * _parts.least).width;

  @override
  double computeMaxIntrinsicWidth(double height) => _boxAt(fullSize).width;

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(_boxAt(_sizeIn(constraints)));

  @override
  void performLayout() {
    final size = _sizeIn(constraints);
    if (_letterSize != size) {
      _letterSize = size;
      _mask?.dispose();
      _mask = null;
    }
    this.size = constraints.constrain(_boxAt(size));
  }

  /// Every letter in black at [size], turned and nudged: the shape every
  /// layer is drawn from.
  ui.Picture _record(double size) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final pad = _pad(size);
    final scale = size / _roleSize;
    final share = size / fullSize;
    canvas
      ..translate(pad.left, pad.top)
      ..scale(scale);
    for (final g in _letters.glyphs) {
      final centre = g.at + Offset(g.painter.width / 2, g.painter.height / 2);
      canvas
        ..save()
        ..translate(centre.dx, centre.dy + g.nudge * share / scale)
        ..rotate(g.turn)
        ..translate(-centre.dx, -centre.dy);
      g.painter.paint(canvas, g.at);
      canvas.restore();
    }
    return recorder.endRecording();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final letters = _letterSize;
    if (letters == null) return;
    final mask = _mask ??= _record(letters);
    final canvas = context.canvas;
    final bounds = offset & size;
    final share = letters / fullSize;
    final cut = _parts.edge * share;

    void layer(Color colour, List<Offset> at) {
      canvas.saveLayer(
        bounds,
        Paint()..colorFilter = ColorFilter.mode(colour, BlendMode.srcIn),
      );
      for (final o in at) {
        canvas
          ..save()
          ..translate(offset.dx + o.dx, offset.dy + o.dy)
          ..drawPicture(mask)
          ..restore();
      }
      canvas.restore();
    }

    for (final (at, alpha) in _parts.shadow.copies(share)) {
      layer(_ink.withValues(alpha: _ink.a * alpha), [at + Offset(0, cut)]);
    }
    final steps = math.max(1, (cut * 2).ceil());
    layer(_edge, [for (var k = 1; k <= steps; k++) Offset(0, cut * k / steps)]);
    layer(_face, const [Offset.zero]);
    // The grain, on the letters' faces only.
    canvas
      ..saveLayer(bounds, Paint())
      ..save()
      ..translate(offset.dx, offset.dy)
      ..drawPicture(mask)
      ..restore()
      ..drawRect(
        bounds,
        Paint()
          ..blendMode = BlendMode.srcIn
          ..color = Color.fromRGBO(0, 0, 0, PaperGrain.opacity)
          ..shader = ImageShader(
            PaperGrain.tileImage,
            TileMode.repeated,
            TileMode.repeated,
            Matrix4.diagonal3Values(
              1 / PaperGrain.density,
              1 / PaperGrain.density,
              1,
            ).storage,
          ),
      )
      ..restore();
  }
}

/// Lays [children] out as a title over what stands under it: the second
/// child at its own height, the first given the room the page has left
/// ([room]) and no less than its least, [gap] between them, the title
/// centred.
class _GiveWay extends MultiChildRenderObjectWidget {
  const _GiveWay({
    required this.room,
    required this.gap,
    required super.children,
  });

  final double? room;
  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGiveWay(room, gap);

  @override
  void updateRenderObject(BuildContext context, _RenderGiveWay renderObject) =>
      renderObject
        ..room = room
        ..gap = gap;
}

class _GiveWayData extends ContainerBoxParentData<RenderBox> {}

class _RenderGiveWay extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _GiveWayData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _GiveWayData> {
  _RenderGiveWay(this._room, this._gap);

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

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final below = _below.getDryLayout(
      BoxConstraints.tightFor(width: constraints.maxWidth),
    );
    final top = _title.getDryLayout(_titleRoom(constraints, below.height));
    return constraints.constrain(
      Size(constraints.maxWidth, top.height + _gap + below.height),
    );
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    _below.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    _title.layout(
      _titleRoom(constraints, _below.size.height),
      parentUsesSize: true,
    );
    final top = _title.size.height + _gap;
    (_title.parentData! as _GiveWayData).offset = Offset(
      (width - _title.size.width) / 2,
      0,
    );
    (_below.parentData! as _GiveWayData).offset = Offset(0, top);
    size = constraints.constrain(Size(width, top + _below.size.height));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
