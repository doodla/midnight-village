import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../skin/dress.dart';
import '../skin/skin.dart';
import '../skin/paper_parts.dart';
import 'fit_line.dart';
import 'hanging_lantern.dart';
import 'paper_grain.dart';

part 'cut_title_layout.dart';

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
/// the room for both (a short phone, large text), the title gives way: it is
/// set smaller, down to `TitleParts.least`, so [below] keeps its place; it is
/// never cut. With the keyboard up and no room for its full size it is not
/// drawn at all (the field and the buttons are what matter then), never
/// shrunk frame by frame as the keyboard rises; it is back when the keyboard
/// goes. A screen reader hears it once, as a heading. On a plain screen it is
/// today's one line of the hero title.
class CutTitle extends StatelessWidget {
  const CutTitle(
    this.text, {
    super.key,
    required this.below,
    this.gap = 0,
    this.hold,
  });

  final String text;
  final Widget below;
  final double gap;

  /// The height the page places the title over (01's form as it first
  /// stands, kept by the opening too); [below] takes what it needs under
  /// the title, and what it takes past [hold] grows downward, never moving
  /// the title. Null: [below]'s own height.
  final double? hold;

  /// The size the letters of [render] are drawn at, where it draws a cut
  /// title's letters (the screen sweep's rule reads it); else null.
  @visibleForTesting
  static double? letterSizeOf(RenderObject? render) =>
      render is _RenderCutLetters && render.shown ? render.letterSize : null;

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
      keyboard: BodyRoom.keyboardOf(context),
      gap: gap,
      hold: hold,
      children: [
        Semantics(
          header: true,
          label: text,
          child: LanternEdge(
            child: _CutLetters(
              lines: text.split(RegExp(r'\s+')),
              style: style,
              parts: skin.parts.title,
              face: ground.paper,
              edge: ground.paperEdge,
              ink: ground.shadow,
            ),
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
/// title) sets itself smaller to keep what stands under it on the page, or,
/// with the [keyboard] up, steps aside.
class BodyRoom extends InheritedWidget {
  const BodyRoom({
    super.key,
    required this.height,
    this.keyboard = false,
    required super.child,
  });

  final double height;
  final bool keyboard;

  /// The room, or null where no frame says (a test, a preview).
  static double? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BodyRoom>()?.height;

  /// Whether the keyboard is up.
  static bool keyboardOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BodyRoom>()?.keyboard ?? false;

  @override
  bool updateShouldNotify(BodyRoom old) =>
      height != old.height || keyboard != old.keyboard;
}

/// A body the page places by a held shape ([CutTitle.hold]): the bottom
/// [growth] of its height is what it took past that shape, laid below the
/// place the page gave it rather than pushing it up.
abstract interface class HeldBox {
  double get growth;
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

  static double _ratioOf(BuildContext context) =>
      MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;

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
        ratio: _ratioOf(context),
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
    ratio: _ratioOf(context),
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
    required double ratio,
  }) : _lines = lines,
       _style = style,
       _parts = parts,
       _face = face,
       _edge = edge,
       _ink = ink,
       _direction = direction,
       _ratio = ratio;

  List<String> _lines;
  TextStyle _style;
  TitleParts _parts;
  Color _face;
  Color _edge;
  Color _ink;
  TextDirection _direction;
  double _ratio;

  void set({
    required List<String> lines,
    required TextStyle style,
    required TitleParts parts,
    required Color face,
    required Color edge,
    required Color ink,
    required TextDirection direction,
    required double ratio,
  }) {
    final shape =
        !listEquals(lines, _lines) ||
        style != _style ||
        parts != _parts ||
        direction != _direction;
    final colour =
        face != _face || edge != _edge || ink != _ink || ratio != _ratio;
    _lines = lines;
    _style = style;
    _parts = parts;
    _face = face;
    _edge = edge;
    _ink = ink;
    _direction = direction;
    _ratio = ratio;
    if (shape) {
      _forget();
      markNeedsLayout();
    } else if (colour) {
      _drop();
      markNeedsPaint();
    }
  }

  _Block? _block;
  double? _letterSize;

  /// The title drawn once, at the screen's pixels: every later frame paints
  /// this one image, never the layers it was made of.
  ui.Image? _image;

  /// The role's own size: the letters are laid out at it and drawn scaled.
  double get _roleSize => _style.fontSize ?? 0;

  /// The letters' full size: the hero title role's, times the skin's scale.
  double get fullSize => _roleSize * _parts.scale;

  /// The size the letters are drawn at now (smaller than [fullSize] where
  /// the title gives way).
  double get letterSize => _letterSize ?? fullSize;

  @override
  bool get isRepaintBoundary => true;

  /// Whether the title is drawn (its parent's, [_RenderGiveWay]).
  bool shown = true;

  bool fitsWhole(BoxConstraints constraints) {
    final full = _boxAt(fullSize);
    return full.width <= constraints.maxWidth &&
        full.height <= constraints.maxHeight;
  }

  @override
  void systemFontsDidChange() {
    super.systemFontsDidChange();
    _forget();
  }

  void _forget() {
    _block?.dispose();
    _block = null;
    _letterSize = null;
    _drop();
  }

  void _drop() {
    _image?.dispose();
    _image = null;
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
    final box = constraints.constrain(_boxAt(size));
    if (_letterSize != size || !hasSize || this.size != box) _drop();
    _letterSize = size;
    this.size = box;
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
    final image = _image ??= _draw(letters);
    context.canvas.drawImageRect(
      image,
      Offset.zero & size * _ratio,
      offset & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  /// The letters at [letters]: the shadow's copies, the cut side, the face
  /// and the grain on it, each a layer, drawn into one image in the same
  /// frame (right from the first, never popping in).
  ui.Image _draw(double letters) {
    final mask = _record(letters);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(_ratio);
    final bounds = Offset.zero & size;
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
          ..translate(o.dx, o.dy)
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
      ..drawPicture(mask)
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
    final picture = recorder.endRecording();
    mask.dispose();
    final image = picture.toImageSync(
      math.max(1, (size.width * _ratio).ceil()),
      math.max(1, (size.height * _ratio).ceil()),
    );
    picture.dispose();
    return image;
  }
}
