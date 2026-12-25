import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'asked_again.dart';

/// Where a [LayeredScene]'s canvas lies in the box it is drawn in: the canvas
/// scaled to cover the box and kept around the scene's focus, exactly as a
/// flat picture is cropped by `ArtPicture`, so a layer sits where the flat
/// picture it was cut from sat.
@immutable
class SceneGeometry {
  const SceneGeometry({
    required this.box,
    required this.scale,
    required this.origin,
  });

  factory SceneGeometry.cover(LayeredScene scene, Size box) {
    final canvas = scene.canvas;
    final scale = box.width / canvas.width > box.height / canvas.height
        ? box.width / canvas.width
        : box.height / canvas.height;
    final shown = Size(canvas.width * scale, canvas.height * scale);
    return SceneGeometry(
      box: box,
      scale: scale,
      origin: scene.focus.alongOffset(
        Offset(box.width - shown.width, box.height - shown.height),
      ),
    );
  }

  /// The box the scene covers, in logical pixels.
  final Size box;

  /// Logical pixels to a canvas pixel.
  final double scale;

  /// Where the canvas's top left lies in the box (negative where it is
  /// cropped).
  final Offset origin;

  /// A point of the canvas, in the box.
  Offset point(Offset canvas) => origin + canvas * scale;

  /// A cut of [size] canvas pixels with its top left at [anchor], in the box.
  Rect rect(Offset anchor, Size size) => Rect.fromLTWH(
    origin.dx + anchor.dx * scale,
    origin.dy + anchor.dy * scale,
    size.width * scale,
    size.height * scale,
  );

  @override
  bool operator ==(Object other) =>
      other is SceneGeometry &&
      other.box == box &&
      other.scale == scale &&
      other.origin == origin;

  @override
  int get hashCode => Object.hash(box, scale, origin);
}

/// One layer of a scene led by a picture drawn elsewhere for a while (the
/// nightfall's moon coming home to 04's village): put above both, it lets a
/// [LayeredArt] that may be [LayeredArt.led] draw its layer named [layer]
/// where the leader is, in its own place among its layers, so what lies in
/// front of that layer stays in front. With no leader drawn, the layer is
/// where it sits.
class SceneLead extends StatefulWidget {
  const SceneLead({super.key, required this.layer, required this.child});

  final String layer;
  final Widget child;

  /// The link a picture leads the [layer] of the scenes below by.
  static LayerLink? linkOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Lead>()?.link;

  static String? _layerOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Lead>()?.layer;

  @override
  State<SceneLead> createState() => _SceneLeadState();
}

class _SceneLeadState extends State<SceneLead> {
  final _link = LayerLink();

  @override
  Widget build(BuildContext context) =>
      _Lead(layer: widget.layer, link: _link, child: widget.child);
}

class _Lead extends InheritedWidget {
  const _Lead({required this.layer, required this.link, required super.child});

  final String layer;
  final LayerLink link;

  @override
  bool updateShouldNotify(_Lead old) => old.layer != layer || old.link != link;
}

/// What the screen draws at a [SceneSlot], laid over the whole box.
typedef SceneSlotBuilder =
    Widget Function(
      BuildContext context,
      SceneGeometry geometry,
      SceneSlot slot,
    );

/// A [LayeredScene] drawn in the box it is given: every cut of paper in its
/// order, each where it sits on the canvas: the flat picture, still. Nothing
/// in it moves by itself: no ticker, so a screen with it settles.
///
/// A layer with a `clipTo` is a shadow cast on the one before it: drawn over
/// it only where that one has paint.
///
/// It is its own repaint boundary: the screen around it repainting (a button
/// press, the hold ring breathing) does not draw the layers again.
class LayeredArt extends StatelessWidget {
  const LayeredArt(
    this.id, {
    super.key,
    this.slots = const {},
    this.from,
    this.led = false,
    this.fades = const {},
  });

  final LayeredSceneId id;

  /// What the screen draws at each [SceneSlot], by name.
  final Map<String, SceneSlotBuilder> slots;

  /// A strip of the picture: the row of the canvas (in its own pixels) the
  /// box starts at, the box showing the picture from there down. Null: the
  /// scene's own focus.
  final double? from;

  /// Whether a [SceneLead] above may lead one of its layers.
  final bool led;

  /// A layer, by its file's name, drawn as opaque as its animation says: it
  /// fades where it stands, never moving.
  final Map<String, Animation<double>> fades;

  /// The focus that puts canvas row [from] at the top of a [box] the scene
  /// covers.
  static Alignment focusFrom(LayeredScene scene, Size box, double from) {
    final canvas = scene.canvas;
    final scale = box.width / canvas.width > box.height / canvas.height
        ? box.width / canvas.width
        : box.height / canvas.height;
    final spare = canvas.height * scale - box.height;
    if (spare <= 0) return Alignment.topCenter;
    final top = (from * scale).clamp(0.0, spare);
    return Alignment(0, 2 * top / spare - 1);
  }

  /// Decodes every layer of [id] for a [box] of logical pixels, as they are
  /// drawn in it, so the first frame of a scene finds them. Not awaited.
  static void precache(BuildContext context, LayeredSceneId id, Size box) {
    final art = context.skin.art;
    final scene = art.layeredScene(id);
    final geometry = SceneGeometry.cover(scene, box);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final bundle = DefaultAssetBundle.of(context);
    for (final layer in scene.files) {
      final size = geometry.rect(layer.anchor, layer.size).size;
      final image = art.layer(id, layer);
      precacheImage(
        image.decodedFor(size, ratio),
        context,
        onError: (_, _) => bundle.evict(image.path),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final art = context.skin.art;
    final flat = art.layeredScene(id);
    assert(
      fades.keys.every((name) => flat.files.any((l) => l.file == name)),
      'fades names a layer $id does not have: ${fades.keys}',
    );
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final link = led ? SceneLead.linkOf(context) : null;
    final ledLayer = led ? SceneLead._layerOf(context) : null;
    return RepaintBoundary(
      child: ClipRect(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scene = from == null
                ? flat
                : LayeredScene(
                    folder: flat.folder,
                    canvas: flat.canvas,
                    focus: focusFrom(flat, constraints.biggest, from!),
                    layers: flat.layers,
                  );
            final geometry = SceneGeometry.cover(scene, constraints.biggest);

            Widget placed(SceneLayer layer) {
              final rect = geometry.rect(layer.anchor, layer.size);
              final picture = art.layer(id, layer);
              return Positioned.fromRect(
                rect: rect,
                child: AskedAgain(
                  picture.path,
                  builder: (key, lost) => Image(
                    key: key,
                    image: picture.decodedFor(rect.size, ratio),
                    fit: BoxFit.fill,
                    gaplessPlayback: true,
                    excludeFromSemantics: true,
                    opacity: fades[layer.file],
                    errorBuilder: lost,
                  ),
                ),
              );
            }

            final cast = <String, List<SceneLayer>>{};
            for (final entry in scene.layers) {
              if (entry case SceneLayer(:final clipTo?)) {
                (cast[clipTo] ??= []).add(entry);
              }
            }
            Widget following(SceneLayer layer, Widget drawn) => Positioned.fill(
              child: CompositedTransformFollower(
                link: link!,
                offset: -geometry.rect(layer.anchor, layer.size).topLeft,
                child: Stack(fit: StackFit.expand, children: [drawn]),
              ),
            );

            final children = <Widget>[];
            for (final entry in scene.layers) {
              switch (entry) {
                case SceneLayer(clipTo: != null):
                  break;
                case SceneLayer():
                  final shadows = cast[entry.file];
                  final drawn = shadows == null
                      ? placed(entry)
                      : Positioned.fill(
                          child: _SrcAtopStack(
                            children: [
                              placed(entry),
                              for (final shadow in shadows) placed(shadow),
                            ],
                          ),
                        );
                  children.add(
                    link != null && entry.file == ledLayer
                        ? following(entry, drawn)
                        : drawn,
                  );
                case SceneSlot():
                  final builder = slots[entry.name];
                  if (builder != null) {
                    children.add(
                      Positioned.fill(child: builder(context, geometry, entry)),
                    );
                  }
              }
            }
            return Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: children,
            );
          },
        ),
      ),
    );
  }
}

/// A stack whose first child is painted as it is and the others only over it
/// (`BlendMode.srcATop`, in a layer of their own as large as the first
/// child): a shadow on the moon stays on the moon.
class _SrcAtopStack extends Stack {
  const _SrcAtopStack({required super.children})
    : super(fit: StackFit.expand, clipBehavior: Clip.none);

  @override
  RenderStack createRenderObject(BuildContext context) => _RenderSrcAtop(
    alignment: alignment,
    textDirection: textDirection ?? Directionality.maybeOf(context),
    fit: fit,
    clipBehavior: clipBehavior,
  );
}

class _RenderSrcAtop extends RenderStack {
  _RenderSrcAtop({
    super.alignment,
    super.textDirection,
    super.fit,
    super.clipBehavior,
  });

  @override
  void paintStack(PaintingContext context, Offset offset) {
    final first = firstChild;
    if (first == null) return;
    final canvas = context.canvas;
    final firstData = first.parentData! as StackParentData;
    final bounds = ((firstData.offset + offset) & first.size).inflate(1);
    canvas.saveLayer(bounds, Paint());
    context.paintChild(first, firstData.offset + offset);
    var child = firstData.nextSibling;
    while (child != null) {
      final data = child.parentData! as StackParentData;
      canvas.saveLayer(bounds, Paint()..blendMode = BlendMode.srcATop);
      context.paintChild(child, data.offset + offset);
      canvas.restore();
      child = data.nextSibling;
    }
    canvas.restore();
  }
}
