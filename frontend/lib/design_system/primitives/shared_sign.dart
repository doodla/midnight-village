import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'paper_surface.dart';

/// Draws a small sign that stands still and that many places show at once.
abstract class SignPainter extends CustomPainter {
  const SignPainter();

  /// Everything but the size that tells two drawings apart: two painters of
  /// one class with an equal look draw the same.
  Object get look;

  /// How far it draws, its shadow with it, at [size].
  Rect reach(Size size);

  @override
  bool shouldRepaint(SignPainter old) => old.look != look;
}

/// A small still sign, shown from one finished picture by every place that has
/// it: in a browser a sign painted as shapes is built from them again in every
/// picture of whatever moves beside it, once for each player who wears it.
///
/// One picture is held per look, size, pixel ratio and place between two dots
/// of the screen, so standing it shows what the shapes would; on its way it is
/// a little softer, as the papers are. It goes with the last sign that shows
/// it. Its memory is [PaperSurface]'s, and so is the rule
/// of where pictures are kept at all: elsewhere, and where there is no room
/// left, the shapes are drawn. For a sign that does not turn or grow, and looks
/// the same in every picture.
class SharedSign extends CustomPaint {
  const SharedSign({
    super.key,
    required SignPainter super.painter,
    required super.size,
  });

  /// How many pictures are held now.
  @visibleForTesting
  static int get held => _Shared._all.length;

  @override
  RenderCustomPaint createRenderObject(BuildContext context) =>
      _RenderSharedSign(
        painter: painter,
        preferredSize: size,
        ratio: MediaQuery.devicePixelRatioOf(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderCustomPaint renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    (renderObject as _RenderSharedSign).ratio = MediaQuery.devicePixelRatioOf(
      context,
    );
  }
}

/// How far into a dot of the screen a sign begins, in [_parts] of the dot.
typedef _Spot = ({int x, int y});

/// Fine enough that no edge takes another shade: at 256 some did.
const _parts = 65536;

Offset _into(_Spot spot) => Offset(spot.x / _parts, spot.y / _parts);

class _Shared {
  _Shared(this.key, this.surface, this.picture);

  static final _all = <Object, _Shared>{};

  /// The picture of [painter] at [size] beginning at [spot]; null where none
  /// are kept.
  static _Shared? of(
    SignPainter painter,
    Size size,
    double ratio,
    _Spot spot,
    _Shared? had,
  ) {
    final key = (painter.runtimeType, painter.look, size, ratio, spot);
    if (had?.key == key) return had;
    had?.leave();
    var shared = _all[key];
    if (shared == null) {
      // In dots of the screen, not in the layout's units: a place scaled
      // there and back is no longer quite the same place.
      final into = _into(spot);
      final reach = painter.reach(size);
      final surface = PaperSurface.plan(
        Rect.fromLTRB(
          reach.left * ratio,
          reach.top * ratio,
          reach.right * ratio,
          reach.bottom * ratio,
        ).shift(into),
        1,
      );
      if (surface == null) return null;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..translate(into.dx, into.dy)
        ..scale(ratio);
      painter.paint(canvas, size);
      shared = _all[key] = _Shared(key, surface, recorder.endRecording());
    }
    shared._shownBy++;
    return shared;
  }

  final Object key;
  final PaperSurface surface;
  final ui.Picture picture;
  var _shownBy = 0;

  void leave() {
    if (--_shownBy > 0) return;
    _all.remove(key);
    surface.dispose();
    picture.dispose();
  }
}

class _RenderSharedSign extends RenderCustomPaint {
  _RenderSharedSign({
    super.painter,
    required super.preferredSize,
    required double ratio,
  }) : _ratio = ratio;

  double _ratio;
  set ratio(double value) {
    if (value == _ratio) return;
    _ratio = value;
    markNeedsPaint();
  }

  _Shared? _shared;

  /// Where it was last painted for, and whether it was found to rest
  /// somewhere else.
  _Spot? _at;
  var _off = false;

  @override
  void paint(PaintingContext context, Offset offset) {
    final spot = _at = _spot(resting: _off);
    _off = false;
    final painter = this.painter! as SignPainter;
    final shared = spot == null
        ? null
        : _shared = _Shared.of(painter, size, _ratio, spot, _shared);
    if (shared == null) {
      _letGo();
      super.paint(context, offset);
      return;
    }
    _Rest.watch(this);
    final into = _into(spot!);
    final canvas = context.canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..scale(1 / _ratio)
      ..translate(-into.dx, -into.dy);
    if (!shared.surface.draw(canvas, shared.picture)) {
      canvas.drawPicture(shared.picture);
    }
    canvas.restore();
  }

  /// Where it lies on the screen's dots; null where it is turned or its size
  /// is changed on the way there. Not [resting], what moves it is left out:
  /// a screen on its way in comes to rest where its layout puts it, and no
  /// picture is made for a place it only passes.
  _Spot? _spot({required bool resting}) {
    final up = <RenderObject>[this];
    for (var at = parent; at != null; at = at.parent) {
      up.add(at);
    }
    final to = Matrix4.identity();
    final still = resting ? to : Matrix4.identity();
    for (var i = up.length - 1; i > 0; i--) {
      final by = up[i];
      by.applyPaintTransform(up[i - 1], to);
      if (!resting &&
          by is! RenderTransform &&
          by is! RenderFractionalTranslation) {
        by.applyPaintTransform(up[i - 1], still);
      }
    }
    bool none(double by) => by.abs() < 1e-6;
    final m = still.storage;
    final turned = !none(to.storage[1]) || !none(to.storage[4]);
    if (turned ||
        !none(m[0] - _ratio) ||
        !none(m[5] - _ratio) ||
        !none(m[1]) ||
        !none(m[4]) ||
        !none(m[3]) ||
        !none(m[7])) {
      return null;
    }
    return (
      x: (m[12] * _parts).round() % _parts,
      y: (m[13] * _parts).round() % _parts,
    );
  }

  _Spot? _seen;

  /// Paints it again if it has come to rest elsewhere between the dots than it
  /// was painted for (a list scrolled by half a dot).
  void _look({required bool allRests}) {
    final spot = _spot(resting: true);
    if (spot != _at && (allRests || spot == _seen)) {
      _off = true;
      markNeedsPaint();
    }
    _seen = spot;
  }

  void _letGo() {
    _shared?.leave();
    _shared = null;
  }

  @override
  void detach() {
    _Rest.forget(this);
    _letGo();
    super.detach();
    // Put back elsewhere, it takes its picture again.
    markNeedsPaint();
  }
}

/// Looks now and then, and when nothing moves any more, whether the signs on
/// the screen still lie where they were painted for.
abstract final class _Rest {
  static const _every = Duration(milliseconds: 200);
  static final _signs = <_RenderSharedSign>{};
  static var _listens = false;
  static var _looked = Duration.zero;

  static void watch(_RenderSharedSign sign) {
    _signs.add(sign);
    if (_listens) return;
    _listens = true;
    final scheduler = SchedulerBinding.instance;
    scheduler.addPersistentFrameCallback((now) {
      if (_signs.isEmpty) return;
      if (scheduler.hasScheduledFrame && (now - _looked).abs() < _every) return;
      _looked = now;
      scheduler.addPostFrameCallback((_) {
        final allRests = !scheduler.hasScheduledFrame;
        for (final sign in _signs) {
          sign._look(allRests: allRests);
        }
      });
    });
  }

  static void forget(_RenderSharedSign sign) => _signs.remove(sign);
}
