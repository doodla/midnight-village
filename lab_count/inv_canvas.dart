// Throwaway: a canvas that writes down what is drawn, and can leave one kind out.
import 'dart:typed_data';
import 'dart:ui';

String invMoment = '';
bool invOn = false;
bool invStacks = false;
final Set<String> invDrop = {};
final invOps = Expando<List<InvOp>>();

class InvOp {
  InvOp(this.kind, this.play, this.box, this.clip, this.masks, this.at, this.what);
  final String kind;
  final void Function(InvCanvas) play;
  final Rect? box; // in the picture's own space; null: a state change
  final Rect? clip;
  final int masks; // path clips it is under
  final String at;
  final String what;
}

PictureRecorder invRecorder() => invOn ? InvRecorder() : PictureRecorder();
Canvas invCanvas(PictureRecorder r) => r is InvRecorder ? r.canvas = InvCanvas(Canvas(r.real)) : Canvas(r);

class InvRecorder implements PictureRecorder {
  final real = PictureRecorder();
  InvCanvas? canvas;
  @override
  bool get isRecording => real.isRecording;
  @override
  Picture endRecording() {
    final p = real.endRecording();
    invOps[p] = canvas?.ops ?? [];
    return p;
  }
}

Rect _map(Float64List m, Rect r) {
  Offset at(double x, double y) {
    final w = m[3] * x + m[7] * y + m[15];
    return Offset((m[0] * x + m[4] * y + m[12]) / w, (m[1] * x + m[5] * y + m[13]) / w);
  }
  final c = [at(r.left, r.top), at(r.right, r.top), at(r.left, r.bottom), at(r.right, r.bottom)];
  var out = Rect.fromPoints(c[0], c[1]);
  for (final o in c) {
    out = Rect.fromLTRB(
      out.left < o.dx ? out.left : o.dx, out.top < o.dy ? out.top : o.dy,
      out.right > o.dx ? out.right : o.dx, out.bottom > o.dy ? out.bottom : o.dy);
  }
  return out;
}

class InvCanvas implements Canvas {
  InvCanvas(this.real);
  final Canvas real;
  final ops = <InvOp>[];
  final _masks = <int>[];
  var _mask = 0;

  static String _at() {
    if (!invStacks) return '';
    final lines = StackTrace.current.toString().split('\n');
    final said = <String>[];
    for (final l in lines) {
      final m = RegExp(r'#\d+\s+(\S.*?) \((?:package:(midnight_village|flutter|material_ui)/)(.*?):(\d+)').firstMatch(l);
      if (m == null || l.contains('inv_canvas')) continue;
      if (m[2] == 'midnight_village') {
        said.add('${m[3]!.split('/').last}:${m[4]} ${m[1]}');
        if (said.length == 2) break;
      } else if (said.isEmpty && m[1]!.contains('paint') && !m[1]!.contains('PaintingContext')) {
        said.add('${m[1]}');
        if (said.length == 2) break;
      }
    }
    return said.join(' < ');
  }

  static String _paint(Paint p, String as) {
    if (p.maskFilter != null) return 'blur';
    if (p.imageFilter != null) return 'imageFilter';
    final s = p.shader;
    if (s is ImageShader) return 'grain';
    if (s is Gradient) return 'gradient';
    if (s != null) return 'shader';
    if (as == 'image') return p.colorFilter != null || (p.blendMode != BlendMode.srcOver && p.blendMode != BlendMode.src) ? 'image+filter' : 'image';
    if (p.style == PaintingStyle.stroke) return 'stroke';
    return as;
  }

  void _do(String kind, Rect? box, void Function(InvCanvas) play, [String what = '']) {
    Rect? at, clip;
    if (box != null) {
      at = _map(real.getTransform(), box);
      clip = real.getDestinationClipBounds();
    }
    ops.add(InvOp(kind, play, at, clip, _mask, _at(), what));
  }

  void _draw(String kind, Rect box, void Function(Canvas) draw, [String what = '']) {
    _do(kind, box, (c) => c._draw(kind, box, draw, what), what);
    if (!invDrop.contains(kind)) draw(real);
  }

  void _state(void Function(InvCanvas) play) => ops.add(InvOp('', play, null, null, 0, '', ''));

  @override
  void save() { _masks.add(_mask); _state((c) => c.save()); real.save(); }
  @override
  void saveLayer(Rect? bounds, Paint paint) {
    final p = Paint.from(paint);
    _do('saveLayer', bounds ?? real.getLocalClipBounds(), (c) => c.saveLayer(bounds, p),
        p.colorFilter != null ? 'colorFilter' : p.imageFilter != null ? 'imageFilter' : p.blendMode.name);
    _masks.add(_mask);
    invDrop.contains('saveLayer') ? real.save() : real.saveLayer(bounds, paint);
  }
  @override
  void restore() { if (_masks.isNotEmpty) _mask = _masks.removeLast(); _state((c) => c.restore()); real.restore(); }
  @override
  void restoreToCount(int count) {
    while (real.getSaveCount() > count && real.getSaveCount() > 1) { restore(); }
  }
  @override
  int getSaveCount() => real.getSaveCount();
  @override
  void translate(double dx, double dy) { _state((c) => c.translate(dx, dy)); real.translate(dx, dy); }
  @override
  void scale(double sx, [double? sy]) { _state((c) => c.scale(sx, sy)); real.scale(sx, sy); }
  @override
  void rotate(double r) { _state((c) => c.rotate(r)); real.rotate(r); }
  @override
  void skew(double sx, double sy) { _state((c) => c.skew(sx, sy)); real.skew(sx, sy); }
  @override
  void transform(Float64List m) { final k = Float64List.fromList(m); _state((c) => c.transform(k)); real.transform(m); }
  @override
  Float64List getTransform() => real.getTransform();
  @override
  Rect getLocalClipBounds() => real.getLocalClipBounds();
  @override
  Rect getDestinationClipBounds() => real.getDestinationClipBounds();
  @override
  void clipRect(Rect rect, {ClipOp clipOp = ClipOp.intersect, bool doAntiAlias = true}) {
    _state((c) => c.clipRect(rect, clipOp: clipOp, doAntiAlias: doAntiAlias));
    real.clipRect(rect, clipOp: clipOp, doAntiAlias: doAntiAlias);
  }
  @override
  void clipRRect(RRect r, {bool doAntiAlias = true}) {
    _do('clipRRect', r.outerRect, (c) => c.clipRRect(r, doAntiAlias: doAntiAlias));
    real.clipRRect(r, doAntiAlias: doAntiAlias);
  }
  @override
  void clipRSuperellipse(RSuperellipse r, {bool doAntiAlias = true}) {
    _do('clipRRect', r.outerRect, (c) => c.clipRSuperellipse(r, doAntiAlias: doAntiAlias));
    real.clipRSuperellipse(r, doAntiAlias: doAntiAlias);
  }
  @override
  void clipPath(Path path, {bool doAntiAlias = true}) {
    _do('clipPath', path.getBounds(), (c) => c.clipPath(path, doAntiAlias: doAntiAlias));
    _mask++;
    invDrop.contains('clipPath') ? real.clipRect(path.getBounds(), doAntiAlias: false) : real.clipPath(path, doAntiAlias: doAntiAlias);
  }
  @override
  void drawColor(Color color, BlendMode b) => _draw('shape', real.getLocalClipBounds(), (c) => c.drawColor(color, b), 'color');
  @override
  void drawLine(Offset a, Offset b, Paint p0) { final p = Paint.from(p0); _draw(_paint(p, 'stroke'), Rect.fromPoints(a, b).inflate(p.strokeWidth / 2), (c) => c.drawLine(a, b, p), 'line'); }
  @override
  void drawPaint(Paint p0) { final p = Paint.from(p0); _draw(_paint(p, 'shape'), real.getLocalClipBounds(), (c) => c.drawPaint(p), 'paint'); }
  @override
  void drawRect(Rect r, Paint p0) { final p = Paint.from(p0); _draw(_paint(p, 'shape'), r, (c) => c.drawRect(r, p), 'rect'); }
  @override
  void drawRRect(RRect r, Paint p0) { final p = Paint.from(p0); _draw(_paint(p, 'shape'), r.outerRect, (c) => c.drawRRect(r, p), 'rrect'); }
  @override
  void drawDRRect(RRect o, RRect i, Paint p0) { final p = Paint.from(p0); _draw(_paint(p, 'shape'), o.outerRect, (c) => c.drawDRRect(o, i, p), 'drrect'); }
  @override
  void drawRSuperellipse(RSuperellipse r, Paint p0) { final p = Paint.from(p0); _draw(_paint(p, 'shape'), r.outerRect, (c) => c.drawRSuperellipse(r, p), 'rse'); }
  @override
  void drawOval(Rect r, Paint p0) { final p = Paint.from(p0); _draw(_paint(p, 'shape'), r, (c) => c.drawOval(r, p), 'oval'); }
  @override
  void drawCircle(Offset o, double r, Paint p0) { final p = Paint.from(p0); _draw(_paint(p, 'shape'), Rect.fromCircle(center: o, radius: r), (c) => c.drawCircle(o, r, p), 'circle'); }
  @override
  void drawArc(Rect r, double s, double w, bool u, Paint p0) { final p = Paint.from(p0); _draw(_paint(p, 'path'), r, (c) => c.drawArc(r, s, w, u, p), 'arc'); }
  @override
  void drawPath(Path path, Paint p0) { final p = Paint.from(p0); final k = Path.from(path); _draw(_paint(p, 'path'), k.getBounds(), (c) => c.drawPath(k, p), 'path'); }
  @override
  void drawImage(Image i, Offset o, Paint p0) { final p = Paint.from(p0); _draw(_paint(p, 'image'), o & Size(i.width * 1.0, i.height * 1.0), (c) => c.drawImage(i, o, p), '${i.width}x${i.height}'); }
  @override
  void drawImageRect(Image i, Rect s, Rect d, Paint p0) { final p = Paint.from(p0); _draw(_paint(p, 'image'), d, (c) => c.drawImageRect(i, s, d, p), '${i.width}x${i.height}'); }
  @override
  void drawImageNine(Image i, Rect s, Rect d, Paint p0) { final p = Paint.from(p0); _draw(_paint(p, 'image'), d, (c) => c.drawImageNine(i, s, d, p), 'nine'); }
  @override
  void drawPicture(Picture picture) {
    final inner = invOps[picture];
    if (inner == null) { _draw('picture', real.getLocalClipBounds(), (c) => c.drawPicture(picture), 'picture'); return; }
    save();
    if (invDrop.isEmpty) {
      real.drawPicture(picture);
      // the ops' boxes again, in this canvas's space
      final m = real.getTransform();
      final clip = real.getDestinationClipBounds();
      for (final o in inner) {
        final c = o.clip == null ? null : _map(m, o.clip!);
        ops.add(InvOp(o.kind, o.play, o.box == null ? null : _map(m, o.box!), c == null ? null : c.overlaps(clip) ? c.intersect(clip) : Rect.zero, o.masks + _mask, o.at, '${o.what} kept'));
      }
    } else {
      for (final o in inner) { o.play(this); }
    }
    restore();
  }
  @override
  void drawParagraph(Paragraph g, Offset o) => _draw('text', o & Size(g.longestLine, g.height), (c) => c.drawParagraph(g, o));
  @override
  void drawPoints(PointMode m, List<Offset> l, Paint p0) { final p = Paint.from(p0); final k = [...l]; _draw('stroke', real.getLocalClipBounds(), (c) => c.drawPoints(m, k, p), 'points'); }
  @override
  void drawRawPoints(PointMode m, Float32List l, Paint p0) { final p = Paint.from(p0); _draw('stroke', real.getLocalClipBounds(), (c) => c.drawRawPoints(m, l, p), 'points'); }
  @override
  void drawVertices(Vertices v, BlendMode b, Paint p0) { final p = Paint.from(p0); _draw('path', real.getLocalClipBounds(), (c) => c.drawVertices(v, b, p), 'vertices'); }
  @override
  void drawAtlas(Image a, List<RSTransform> t, List<Rect> r, List<Color>? k, BlendMode? b, Rect? q, Paint p0) { final p = Paint.from(p0); _draw('image', real.getLocalClipBounds(), (c) => c.drawAtlas(a, t, r, k, b, q, p), 'atlas'); }
  @override
  void drawRawAtlas(Image a, Float32List t, Float32List r, Int32List? k, BlendMode? b, Rect? q, Paint p0) { final p = Paint.from(p0); _draw('image', real.getLocalClipBounds(), (c) => c.drawRawAtlas(a, t, r, k, b, q, p), 'atlas'); }
  @override
  void drawShadow(Path path, Color color, double e, bool t) => _draw('blur', path.getBounds().inflate(e * 2), (c) => c.drawShadow(path, color, e, t), 'shadow');
}
