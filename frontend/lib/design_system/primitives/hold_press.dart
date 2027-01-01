import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../faces/face_content.dart';
import '../faces/held_face.dart';
import '../layout/space.dart';
import 'hold_to_reveal.dart';

/// Whether the `HoldToReveal` round this cover is being held now: the
/// hold cue's ring fills while it is ([HoldCue]).
class HoldPress extends InheritedWidget {
  const HoldPress({super.key, required this.held, required super.child});

  final bool held;

  /// False outside a `HoldToReveal`.
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HoldPress>()?.held ?? false;

  @override
  bool updateShouldNotify(HoldPress old) => old.held != held;
}

/// Slides a held face that is taller than its room, with the finger that holds
/// it: up for more, down again for its top. A finger with no way left to go
/// slides it from wherever it turns back.
class HoldSlide extends ScrollController {
  var _down = 0.0;

  /// The finger that has just opened the face is where it came down.
  void start() => _down = 0;

  /// The finger is now this far [down] from there.
  void follow(double down) {
    final by = down - _down;
    _down = down;
    if (hasClients) {
      jumpTo((offset - by).clamp(0, position.maxScrollExtent));
    }
  }
}

/// How far down the overlay of [context] the widget at [above] reaches, with
/// its air: a face stays under it. Zero for none.
double footOf(GlobalKey? above, BuildContext context) {
  final box = above?.currentContext?.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return 0;
  final overlay = Overlay.of(context).context.findRenderObject();
  return box.localToGlobal(Offset(0, box.size.height), ancestor: overlay).dy +
      Space.sm;
}

/// Where a face over the screen lies: above the touch point, or below it, clear
/// of the thumb, with more room there; always whole on screen.
class FacePlace {
  const FacePlace._({
    required this.left,
    required this.width,
    required this.room,
    this.top,
    this.foot,
  });

  /// [anchor]: the touch point as a share of the cover's box. [clearOf]: what
  /// the face stays under. [held]: a finger is on the card.
  factory FacePlace.of(
    BuildContext context,
    OverlayChildLayoutInfo info,
    FaceContent face, {
    required Offset anchor,
    required GlobalKey? clearOf,
    required bool held,
  }) {
    final screen = info.overlaySize;
    final padding = MediaQuery.paddingOf(context);
    final width = HeldFace.widthFor(screen.width);
    final touch = MatrixUtils.transformPoint(
      info.childPaintTransform,
      Offset(
        anchor.dx * info.childSize.width,
        anchor.dy * info.childSize.height,
      ),
    );
    final top = math.max(
      padding.top + HeldFace.topRoom(context, face),
      footOf(clearOf, context),
    );
    final bottom = screen.height - padding.bottom - Space.sm;
    final aboveEnds = math.min(touch.dy - HoldToReveal.gap, bottom);
    final belowStarts = math.max(touch.dy + HoldToReveal.thumb, top);
    // A role's card over the night board: one height, in the middle. No finger
    // is on one that opened by itself: short of room it reaches over the card.
    final board = clearOf == null
        ? null
        : HeldFace.footOver(context, face, top: top, bottom: bottom);
    final reaches =
        board ??
        (clearOf == null || held
            ? aboveEnds
            : math.min(
                MatrixUtils.transformPoint(
                  info.childPaintTransform,
                  Offset(0, info.childSize.height - Space.xs),
                ).dy,
                math.max(aboveEnds, top + width * HeldFace.openShape),
              ));
    final roomAbove = reaches - top;
    final roomBelow = bottom - belowStarts;
    final above = board != null || roomAbove >= roomBelow;
    final middle = clearOf == null ? touch.dx : screen.width / 2;
    return FacePlace._(
      left: (middle - width / 2).clamp(
        Space.gutter,
        math.max(Space.gutter, screen.width - Space.gutter - width),
      ),
      width: width,
      room: math.max(0, above ? roomAbove : roomBelow),
      top: above ? null : belowStarts,
      foot: above ? screen.height - reaches : null,
    );
  }

  final double left;
  final double width;

  /// The most height it has.
  final double room;

  /// Its head from the overlay's top, below the touch point; or [foot], its
  /// foot from the overlay's bottom, above it.
  final double? top;
  final double? foot;
}
