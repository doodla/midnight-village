// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/press_paint.dart';
import 'package:midnight_village/design_system/primitives/paper_surface.dart';
import 'package:midnight_village/design_system/primitives/torn_paper.dart';

/// Some shapes of a picture, all drawn by one box.
class Shapes {
  Shapes(this.owner, this.size);

  /// The widgets it stands in, the nearest first.
  final String owner;
  final Size size;
  var count = 0;

  /// A torn paper that lies still and was refused a picture of its own (true),
  /// one on its way (false), or null where it is no torn paper.
  bool? refused;

  /// The pixels kept for other papers when this one was drawn.
  final keptThen = PaperSurface.pixels;

  /// Why there was no room to keep this torn paper at [ratio]; null if room
  /// was not what it lacked: it moved, or has a soft shadow, which is always
  /// drawn.
  String? noRoom(double ratio) {
    if (refused != true) return null;
    String mib(num pixels) => (pixels * 4 / (1 << 20)).toStringAsFixed(1);
    final own = size.width * size.height * ratio * ratio;
    final limit = mib(PaperSurface.limit);
    if (own > PaperSurface.limit) {
      return '${mib(own)} MiB is more than the whole limit, $limit';
    }
    return keptThen + own > PaperSurface.limit
        ? 'no room for ${mib(own)} MiB: ${mib(keptThen)} of $limit kept'
        : null;
  }
}

/// The tests' binding, which can count the shapes (paths) of a picture. In a
/// browser each of them is drawn again in every picture, whether or not
/// anything in its layer changed.
class DrawnShapes extends AutomatedTestWidgetsFlutterBinding {
  static DrawnShapes ensureInitialized() => _it ??= DrawnShapes();

  static DrawnShapes? _it;

  static final _recorded = Expando<List<Shapes>>();

  var _counting = false;
  _Counting? _paper;

  /// Counts in every layer drawn from now on, until [stop].
  void start() {
    _counting = true;
    TornPaper.watch = (canvas) => _paper = _Counting(canvas);
    // A paper's own drawing is the last one made after it was watched: its
    // grain's may come between.
    ui.Picture.onCreate = (picture) => _recorded[picture] = _paper?.shapes;
  }

  void stop() {
    _counting = false;
    _paper = null;
    TornPaper.watch = null;
    ui.Picture.onCreate = null;
  }

  /// The shapes of the picture on the screen now, in every layer that shows.
  List<Shapes> onScreen() {
    final found = <Shapes>[];
    void walk(Layer? layer) {
      if (layer case PictureLayer(:final picture?)) {
        found.addAll(_recorded[picture] ?? const []);
      } else if (layer is ContainerLayer &&
          !(layer is OpacityLayer && layer.alpha == 0)) {
        for (
          var child = layer.firstChild;
          child != null;
          child = child.nextSibling
        ) {
          walk(child);
        }
      }
    }

    walk(renderViews.first.debugLayer);
    return found;
  }

  @override
  ui.PictureRecorder createPictureRecorder() {
    final recorder = super.createPictureRecorder();
    return _counting ? _Recorder(recorder) : recorder;
  }

  @override
  Canvas createCanvas(ui.PictureRecorder recorder) => recorder is _Recorder
      ? recorder.canvas = _Counting(super.createCanvas(recorder.real))
      : super.createCanvas(recorder);
}

/// Draws on [real]; [count] tells how many shapes so far.
({Canvas canvas, int Function() count}) countingCanvas(Canvas real) {
  final canvas = _Counting(real);
  return (
    canvas: canvas,
    count: () => canvas.shapes.fold(0, (sum, part) => sum + part.count),
  );
}

class _Recorder implements ui.PictureRecorder {
  _Recorder(this.real);

  final ui.PictureRecorder real;
  _Counting? canvas;

  @override
  bool get isRecording => real.isRecording;

  @override
  ui.Picture endRecording() {
    final picture = real.endRecording();
    DrawnShapes._recorded[picture] = canvas?.shapes;
    return picture;
  }
}

/// Draws on [real], and writes down who draws how many paths.
class _Counting implements Canvas {
  _Counting(this.real);

  final Canvas real;
  final shapes = <Shapes>[];
  RenderObject? _by;

  Shapes _now() {
    final by = RenderObject.debugActivePaint;
    if (shapes.isEmpty || by != _by) {
      shapes.add(Shapes(_named(by), by is RenderBox ? by.size : Size.zero));
      if (by is RenderDecoratedBox && by.decoration is TornPaper ||
          by is RenderPressDecoration && !by.drawsPressed) {
        shapes.last.refused = false;
      }
    }
    _by = by;
    return shapes.last;
  }

  static String _named(RenderObject? by) {
    if (by?.debugCreator case DebugCreator(:final element)) {
      final names = <String>[];
      bool add(Element e) {
        final name = '${e.widget.runtimeType}';
        if (!_plain.contains(name) && !name.contains('<')) names.add(name);
        return names.length < 4;
      }

      if (add(element)) element.visitAncestorElements(add);
      return names.join(' < ');
    }
    return '$by';
  }

  static const _plain = {
    'DecoratedBox', 'CustomPaint', 'Padding', 'Center', 'Align', 'SizedBox', //
    'Stack', 'Positioned', 'Column', 'Row', 'Builder', 'LayoutBuilder',
    'Semantics', 'KeyedSubtree', 'ConstrainedBox', 'Container', 'Transform',
    'RepaintBoundary', 'AnimatedBuilder', 'IgnorePointer', 'Expanded',
    'Flexible', 'ExcludeSemantics', 'Listener', 'ListenableBuilder',
    '_PressBox', 'PressDecoration', 'AnimatedContainer', 'TiltedPaper',
    'FadeTransition', 'AnimatedOpacity', 'Opacity', 'PressSink', 'Pressable',
    'GestureDetector', 'RawGestureDetector', 'MotionTransform', 'MouseRegion',
    'PaperPiece', 'PaperMarkCorner', 'ButtonMark', 'PressLayer', 'ButtonLabel',
  };

  @override
  void drawPath(Path path, Paint paint) {
    _now().count++;
    real.drawPath(path, paint);
  }

  @override
  void drawPicture(ui.Picture picture) {
    if (TornPaper.kept.contains(picture)) {
      _now()
        ..count += (DrawnShapes._recorded[picture] ?? const []).fold(
          0,
          (sum, part) => sum + part.count,
        )
        ..refused = true;
      _by = null;
    }
    real.drawPicture(picture);
  }

  @override
  void save() => real.save();
  @override
  void saveLayer(Rect? bounds, Paint paint) => real.saveLayer(bounds, paint);
  @override
  void restore() => real.restore();
  @override
  void restoreToCount(int count) => real.restoreToCount(count);
  @override
  int getSaveCount() => real.getSaveCount();
  @override
  void translate(double dx, double dy) => real.translate(dx, dy);
  @override
  void scale(double sx, [double? sy]) => real.scale(sx, sy);
  @override
  void rotate(double radians) => real.rotate(radians);
  @override
  void skew(double sx, double sy) => real.skew(sx, sy);
  @override
  void transform(Float64List matrix4) => real.transform(matrix4);
  @override
  Float64List getTransform() => real.getTransform();
  @override
  void clipRect(
    Rect rect, {
    ui.ClipOp clipOp = ui.ClipOp.intersect,
    bool doAntiAlias = true,
  }) => real.clipRect(rect, clipOp: clipOp, doAntiAlias: doAntiAlias);
  @override
  void clipRRect(RRect rrect, {bool doAntiAlias = true}) =>
      real.clipRRect(rrect, doAntiAlias: doAntiAlias);
  @override
  void clipRSuperellipse(RSuperellipse shape, {bool doAntiAlias = true}) =>
      real.clipRSuperellipse(shape, doAntiAlias: doAntiAlias);
  @override
  void clipPath(Path path, {bool doAntiAlias = true}) =>
      real.clipPath(path, doAntiAlias: doAntiAlias);
  @override
  Rect getLocalClipBounds() => real.getLocalClipBounds();
  @override
  Rect getDestinationClipBounds() => real.getDestinationClipBounds();
  @override
  void drawColor(Color color, BlendMode mode) => real.drawColor(color, mode);
  @override
  void drawLine(Offset p1, Offset p2, Paint paint) =>
      real.drawLine(p1, p2, paint);
  @override
  void drawPaint(Paint paint) => real.drawPaint(paint);
  @override
  void drawRect(Rect rect, Paint paint) => real.drawRect(rect, paint);
  @override
  void drawRRect(RRect rrect, Paint paint) => real.drawRRect(rrect, paint);
  @override
  void drawDRRect(RRect outer, RRect inner, Paint paint) =>
      real.drawDRRect(outer, inner, paint);
  @override
  void drawRSuperellipse(RSuperellipse shape, Paint paint) =>
      real.drawRSuperellipse(shape, paint);
  @override
  void drawOval(Rect rect, Paint paint) => real.drawOval(rect, paint);
  @override
  void drawCircle(Offset c, double radius, Paint paint) =>
      real.drawCircle(c, radius, paint);
  @override
  void drawArc(
    Rect rect,
    double start,
    double sweep,
    bool wedge,
    Paint paint,
  ) => real.drawArc(rect, start, sweep, wedge, paint);
  @override
  void drawImage(ui.Image image, Offset offset, Paint paint) =>
      real.drawImage(image, offset, paint);
  @override
  void drawImageRect(ui.Image image, Rect src, Rect dst, Paint paint) =>
      real.drawImageRect(image, src, dst, paint);
  @override
  void drawImageNine(ui.Image image, Rect center, Rect dst, Paint paint) =>
      real.drawImageNine(image, center, dst, paint);
  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) =>
      real.drawParagraph(paragraph, offset);
  @override
  void drawPoints(ui.PointMode mode, List<Offset> points, Paint paint) =>
      real.drawPoints(mode, points, paint);
  @override
  void drawRawPoints(ui.PointMode mode, Float32List points, Paint paint) =>
      real.drawRawPoints(mode, points, paint);
  @override
  void drawVertices(ui.Vertices vertices, BlendMode mode, Paint paint) =>
      real.drawVertices(vertices, mode, paint);
  @override
  void drawAtlas(
    ui.Image atlas,
    List<ui.RSTransform> transforms,
    List<Rect> rects,
    List<Color>? colors,
    BlendMode? mode,
    Rect? cullRect,
    Paint paint,
  ) => real.drawAtlas(atlas, transforms, rects, colors, mode, cullRect, paint);
  @override
  void drawRawAtlas(
    ui.Image atlas,
    Float32List transforms,
    Float32List rects,
    Int32List? colors,
    BlendMode? mode,
    Rect? cullRect,
    Paint paint,
  ) => real.drawRawAtlas(
    atlas,
    transforms,
    rects,
    colors,
    mode,
    cullRect,
    paint,
  );
  @override
  void drawShadow(Path path, Color color, double elevation, bool occluder) =>
      real.drawShadow(path, color, elevation, occluder);
}
