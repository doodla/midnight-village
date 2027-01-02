import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// An opacity layer of the picture just drawn. On the web it is a surface as
/// large as what cuts it ([within], in the phone's own pixels), whatever is
/// drawn in it.
class FadeSurface {
  FadeSurface(this.layer, this.within, this.screen, this.owner, this.cut);

  final OpacityLayer layer;
  final Rect within;
  final Rect screen;

  /// The widgets it stands in, the nearest first.
  final String owner;

  /// The clip right round it, in its parent's coordinates; null for none.
  final Rect? cut;

  /// A surface of half the screen or more.
  bool get isFull =>
      within.width * within.height >= screen.width * screen.height / 2;
}

/// Every opacity layer of the picture just drawn that is neither whole nor
/// gone.
List<FadeSurface> fadeSurfaces(WidgetTester tester) {
  final view = tester.binding.renderViews.first;
  final screen = Offset.zero & view.flutterView.physicalSize;
  final found = <FadeSurface>[];
  void walk(Layer layer, Matrix4 at, Rect within, Object? by, Rect? cut) {
    if (layer is! ContainerLayer) return;
    final owner = layer.debugCreator ?? by;
    if (layer case OpacityLayer(:final alpha?) when alpha > 0 && alpha < 255) {
      found.add(FadeSurface(layer, within, screen, _named(owner), cut));
    }
    final clip = layer.describeClipBounds();
    final inside = clip == null
        ? within
        : within.intersect(MatrixUtils.transformRect(at, clip));
    for (var child = layer.firstChild; child != null;) {
      final there = at.clone();
      layer.applyTransform(child, there);
      walk(child, there, inside, owner, clip);
      child = child.nextSibling;
    }
  }

  walk(view.debugLayer!, Matrix4.identity(), screen, null, null);
  return found;
}

String _named(Object? owner) {
  if (owner is! DebugCreator) return '$owner';
  final names = <String>['${owner.element.widget.runtimeType}'];
  owner.element.visitAncestorElements((up) {
    names.add('${up.widget.runtimeType}');
    return names.length < 7;
  });
  return names.join(' < ');
}

/// What [fade] draws, whole and not cut, [far] round its clip.
ui.Image uncut(FadeSurface fade, {double far = 60}) {
  final layer = fade.layer;
  final alpha = layer.alpha;
  layer.alpha = 255;
  final image = layer.toImageSync(fade.cut!.shift(-layer.offset).inflate(far));
  layer.alpha = alpha;
  return image;
}

/// How far what is drawn in [image] reaches past its clip, which stands [far]
/// inside its edges (0: all of it is inside).
Future<int> reachPast(ui.Image image, {int far = 60}) async {
  final bytes = (await image.toByteData())!;
  final (width, height) = (image.width, image.height);
  var most = 0;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final out = [
        far - x,
        far - y,
        x - (width - 1 - far),
        y - (height - 1 - far),
      ].reduce((a, b) => a > b ? a : b);
      if (out > most && bytes.getUint8((y * width + x) * 4 + 3) > 0) most = out;
    }
  }
  return most;
}
