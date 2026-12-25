import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/press_paint.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';

import 'drawn_straight.dart';

// The amber rule (docs/specs/frontend/first-time-play.md, copy rule 10): one
// amber fill per screen, and it is the primary button; nothing else is amber
// (art aside), but for the one sheet under a picked name that is the button's
// own paper ([VoteSlip.under]), and only beside that button. Seen by what is painted, not by what paints it: the screen is
// painted once more onto a canvas that looks at every call, and any paint in
// a skin's amber over a visible area (a fill, a stroke, a shadow, a run of
// text, a box's gradient) that is not a ready primary button's (or one's that
// stays down once pressed) is a line.
// Pictures are art and are left out; so is a shader that is not a box's
// gradient (its colours cannot be read). Held by the screen sweep on every
// catalogue state ([amberProblems], sweep_run.dart) and by the fit sweep on
// every page of the component sheet (fit_sweep_test.dart).

/// Every skin's amber, on every ground.
final Set<Color> skinAmbers = {
  for (final id in SkinId.values)
    for (final kind in GroundKind.values) id.skin.ground(kind).accent,
};

int _rgb(Color c) => c.toARGB32() & 0xFFFFFF;

/// One amber paint: what painted it and how.
typedef AmberPaint = ({RenderObject by, String how});

/// Every amber paint on the screen as it is drawn now, in painting order.
List<AmberPaint> amberPainted(Set<Color> amber) {
  final ambers = {for (final c in amber) _rgb(c)};
  bool isAmber(Color c) => c.a > 0 && ambers.contains(_rgb(c));
  final found = <AmberPaint>[];
  late final _LookingContext context;
  final canvas = _LookingCanvas(
    onPaint: (paint, area) {
      if (paint.shader != null) {
        // A shader's colours cannot be read; a gradient's, before it is one.
        if (_gradientsOf(context.current).any((g) => g.colors.any(isAmber))) {
          found.add((by: context.current, how: 'a gradient'));
        }
        return;
      }
      if (!isAmber(paint.color)) return;
      final stroke = paint.style == PaintingStyle.stroke;
      // Nothing is seen of a fill with no area, or a line with no length.
      if (area != null &&
          (stroke
              ? area.width <= 0 && area.height <= 0
              : area.width <= 0 || area.height <= 0)) {
        return;
      }
      final how = paint.maskFilter != null
          ? 'a shadow'
          : stroke
          ? 'a stroke'
          : 'a fill';
      found.add((by: context.current, how: how));
    },
    onShadow: (color) {
      if (isAmber(color)) found.add((by: context.current, how: 'a shadow'));
    },
    onText: () {
      final text = switch (context.current) {
        final RenderParagraph p => p.text,
        final RenderEditable e => e.text,
        _ => null,
      };
      text?.visitChildren((span) {
        final color = span.style?.color;
        if (color != null && isAmber(color)) {
          found.add((by: context.current, how: 'text "${span.toPlainText()}"'));
        }
        return true;
      });
    },
  );
  context = _LookingContext(canvas);
  drawnStraight(() {
    for (final view in TestWidgetsFlutterBinding.instance.renderViews) {
      final root = view.child;
      if (root != null) context.paintChild(root, Offset.zero);
    }
  });
  return found;
}

Iterable<Gradient> _gradientsOf(RenderObject o) {
  final press = _element(o)?.findAncestorWidgetOfExactType<PressDecoration>();
  final painted = switch (o) {
    RenderDecoratedBox(:final decoration) => [decoration],
    // A press box blends its two papers: the pressed one under a finger.
    RenderPressDecoration(:final drawsPressed) when press != null => [
      press.rest,
      if (drawsPressed) press.down,
    ],
    _ => const <Decoration>[],
  };
  return painted.map(_gradient).nonNulls;
}

Gradient? _gradient(Decoration decoration) => switch (decoration) {
  BoxDecoration(:final gradient) => gradient,
  ShapeDecoration(:final gradient) => gradient,
  _ => null,
};

/// The widget that made [o], or null.
Element? _element(RenderObject o) => switch (o.debugCreator) {
  final DebugCreator c => c.element,
  _ => null,
};

/// Whether [button] is on amber paper: ready, or pressed and staying down (a
/// quiet, locked or waiting one is never amber).
bool _isPlaque(PrimaryButton button) =>
    button.phase == ButtonPhase.ready || button.stays;

/// Whether [element] is inside the amber plaque ([_isPlaque]).
bool inAmberPlaque(Element element) {
  var inside = false;
  element.visitAncestorElements((ancestor) {
    if (ancestor.widget case final PrimaryButton b) {
      inside = _isPlaque(b);
      return false;
    }
    return true;
  });
  return inside;
}

/// Whether [element] is the sheet under a picked slip of the vote.
bool _underPick(Element element) {
  var under = false;
  element.visitAncestorElements((ancestor) {
    if (ancestor.widget.key == VoteSlip.under) under = true;
    final widget = ancestor.widget;
    if (widget is! VoteSlip) return true;
    under = under && widget.picked && !widget.sealed;
    return false;
  });
  return under;
}

/// The labels of the amber primary buttons in the front route: each is an
/// amber plaque, in either dress.
List<String> amberPlaques() => [
  for (final e in find.byType(PrimaryButton).evaluate())
    if (e.widget case final PrimaryButton b
        when _isPlaque(b) && (ModalRoute.of(e)?.isCurrent ?? true))
      b.label,
];

/// What breaks the amber rule on the screen as drawn, one line each: at most
/// one amber plaque, and no amber painted but a ready primary button's. A
/// page under a sheet shows through its scrim, so its paint is looked at too
/// (its plaque is counted with its own page). [onePlaque] false: a page that
/// is not one screen (a sheet of parts) may show several buttons.
List<String> amberProblemsOf({bool onePlaque = true}) {
  final plaques = amberPlaques();
  final lines = <String>{};
  for (final (:by, :how) in amberPainted(skinAmbers)) {
    final element = _element(by);
    if (element != null && inAmberPlaque(element)) continue;
    if (element != null && plaques.isNotEmpty && _underPick(element)) continue;
    final who = element?.widget.runtimeType ?? by.runtimeType;
    lines.add(
      how == 'a fill'
          ? 'an amber fill that is not the primary button ($who). Fix: amber '
                'is the main action\'s alone'
          : 'amber in $how ($who). Fix: amber is the main action\'s fill alone',
    );
  }
  return [
    if (onePlaque && plaques.length > 1)
      '${plaques.length} amber plaques (${plaques.join(', ')}): one per '
          'screen. Fix: the others are SecondaryButton or quiet',
    ...lines,
  ];
}

/// The screen sweep's rule (sweep_run.dart).
List<String> amberProblems(WidgetTester tester, Size screen) =>
    amberProblemsOf();

/// Paints the tree onto a [_LookingCanvas], keeping which render object is
/// painting. It hands every render object back the layer it had, so the
/// screen is as it was.
class _LookingContext extends TestRecordingPaintingContext {
  _LookingContext(_LookingCanvas super.canvas);

  final _painting = <RenderObject>[];

  RenderObject get current => _painting.last;

  @override
  void paintChild(RenderObject child, Offset offset) {
    _painting.add(child);
    try {
      child.paint(this, offset);
    } finally {
      _painting.removeLast();
    }
  }

  @override
  ClipRectLayer? pushClipRect(
    bool needsCompositing,
    Offset offset,
    Rect clipRect,
    PaintingContextCallback painter, {
    Clip clipBehavior = Clip.hardEdge,
    ClipRectLayer? oldLayer,
  }) {
    super.pushClipRect(
      needsCompositing,
      offset,
      clipRect,
      painter,
      clipBehavior: clipBehavior,
    );
    return oldLayer;
  }

  @override
  ClipRRectLayer? pushClipRRect(
    bool needsCompositing,
    Offset offset,
    Rect bounds,
    RRect clipRRect,
    PaintingContextCallback painter, {
    Clip clipBehavior = Clip.antiAlias,
    ClipRRectLayer? oldLayer,
  }) {
    super.pushClipRRect(
      needsCompositing,
      offset,
      bounds,
      clipRRect,
      painter,
      clipBehavior: clipBehavior,
    );
    return oldLayer;
  }

  @override
  ClipRSuperellipseLayer? pushClipRSuperellipse(
    bool needsCompositing,
    Offset offset,
    Rect bounds,
    RSuperellipse clipRSuperellipse,
    PaintingContextCallback painter, {
    Clip clipBehavior = Clip.antiAlias,
    ClipRSuperellipseLayer? oldLayer,
  }) {
    super.pushClipRSuperellipse(
      needsCompositing,
      offset,
      bounds,
      clipRSuperellipse,
      painter,
      clipBehavior: clipBehavior,
    );
    return oldLayer;
  }

  @override
  ClipPathLayer? pushClipPath(
    bool needsCompositing,
    Offset offset,
    Rect bounds,
    Path clipPath,
    PaintingContextCallback painter, {
    Clip clipBehavior = Clip.antiAlias,
    ClipPathLayer? oldLayer,
  }) {
    super.pushClipPath(
      needsCompositing,
      offset,
      bounds,
      clipPath,
      painter,
      clipBehavior: clipBehavior,
    );
    return oldLayer;
  }

  @override
  TransformLayer? pushTransform(
    bool needsCompositing,
    Offset offset,
    Matrix4 transform,
    PaintingContextCallback painter, {
    TransformLayer? oldLayer,
  }) {
    super.pushTransform(needsCompositing, offset, transform, painter);
    return oldLayer;
  }

  @override
  ColorFilterLayer pushColorFilter(
    Offset offset,
    ColorFilter colorFilter,
    PaintingContextCallback painter, {
    ColorFilterLayer? oldLayer,
  }) {
    painter(this, offset);
    return oldLayer ?? ColorFilterLayer(colorFilter: colorFilter);
  }

  /// Nothing under a clear layer is seen.
  @override
  OpacityLayer pushOpacity(
    Offset offset,
    int alpha,
    PaintingContextCallback painter, {
    OpacityLayer? oldLayer,
  }) {
    if (alpha > 0) painter(this, offset);
    return oldLayer ?? OpacityLayer(alpha: alpha);
  }
}

/// A canvas that draws nothing and looks at each call as it is made (a
/// [Paint] is reused and changed between calls).
class _LookingCanvas implements Canvas {
  _LookingCanvas({
    required this.onPaint,
    required this.onShadow,
    required this.onText,
  });

  final void Function(Paint paint, Rect? area) onPaint;
  final void Function(Color color) onShadow;
  final void Function() onText;
  int _saves = 1;

  @override
  int getSaveCount() => _saves;

  @override
  void save() => _saves++;

  @override
  void saveLayer(Rect? bounds, Paint paint) => _saves++;

  @override
  void restore() => _saves--;

  @override
  void restoreToCount(int count) => _saves = count;

  @override
  Float64List getTransform() => Matrix4.identity().storage;

  @override
  Rect getLocalClipBounds() => Rect.largest;

  @override
  Rect getDestinationClipBounds() => Rect.largest;

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) => onText();

  @override
  void drawShadow(
    Path path,
    Color color,
    double elevation,
    bool transparentOccluder,
  ) => onShadow(color);

  @override
  void drawImage(ui.Image image, Offset offset, Paint paint) {}

  @override
  void drawImageRect(ui.Image image, Rect src, Rect dst, Paint paint) {}

  @override
  void drawImageNine(ui.Image image, Rect center, Rect dst, Paint paint) {}

  @override
  void drawAtlas(
    ui.Image atlas,
    List<RSTransform> transforms,
    List<Rect> rects,
    List<Color>? colors,
    BlendMode? blendMode,
    Rect? cullRect,
    Paint paint,
  ) {}

  @override
  void drawRawAtlas(
    ui.Image atlas,
    Float32List rstTransforms,
    Float32List rects,
    Int32List? colors,
    BlendMode? blendMode,
    Rect? cullRect,
    Paint paint,
  ) {}

  @override
  void drawPicture(ui.Picture picture) {}

  /// Every other draw: its paint, and the area it covers where it has one.
  @override
  dynamic noSuchMethod(Invocation invocation) {
    final args = invocation.positionalArguments;
    final paint = args.whereType<Paint>().firstOrNull;
    if (paint == null) return null;
    final area = switch (args.first) {
      final Rect r => r,
      final RRect r => r.outerRect,
      final RSuperellipse r => r.outerRect,
      final Path p => p.getBounds(),
      final Offset c when args.length > 1 && args[1] is double =>
        Rect.fromCircle(center: c, radius: args[1] as double),
      final Offset a when args.length > 1 && args[1] is Offset =>
        Rect.fromPoints(a, args[1] as Offset),
      _ => null,
    };
    onPaint(paint, area);
    return null;
  }
}
