import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../faces/face_content.dart';
import '../faces/held_face.dart';
import '../layout/space.dart';
import '../primitives/hold_to_reveal.dart';
import 'learned_store.dart';
import 'teach_once.dart';

/// A secret behind a hold that teaches the hold: the press-and-hold ring
/// on its [cover] (`cover(teaching)`) until this device has learned the one
/// `hold` cue, or for 3 s after [replay] fires (a tap on the screen's locked
/// gate). The ring fills while the cover is held ([HoldPress]); the first
/// reveal that counts, on any face, learns it, and the ring is gone from
/// every face.
class TeachingHold extends ConsumerStatefulWidget {
  const TeachingHold({
    super.key,
    required this.cover,
    required this.face,
    required this.target,
    this.replay,
    this.onRevealed,
    this.inPlace = false,
    this.reach = 0,
    this.open = false,
    this.onRevealChanged,
    this.clearOf,
    this.faceKey,
    this.asked = false,
    this.onSlowTap,
  });

  final Widget Function(bool teaching) cover;

  /// Null until the server has said what it is: the cover alone, which
  /// nothing opens.
  final FaceContent? face;

  /// What this is, spoken ("Your card").
  final String target;

  final CueReplay? replay;

  /// Told each time a reveal counts (a gate opens on it).
  final VoidCallback? onRevealed;

  /// The face turns over in the cover's own box ([HoldToReveal.inPlace]).
  final bool inPlace;

  /// How much further down than the cover it comes ([HoldToReveal.reach]).
  final double reach;

  /// The face is up by itself ([HoldToReveal.open]), and says when it hides.
  final bool open;
  final ValueChanged<bool>? onRevealChanged;

  /// What the face stays under ([HoldToReveal.clearOf]).
  final GlobalKey? clearOf;

  /// Where the face is ([HoldToReveal.faceKey]).
  final GlobalKey? faceKey;

  /// [HoldToReveal.asked], [HoldToReveal.onSlowTap].
  final bool asked;
  final bool Function()? onSlowTap;

  @override
  ConsumerState<TeachingHold> createState() => _TeachingHoldState();
}

class _TeachingHoldState extends ConsumerState<TeachingHold> {
  /// The words of a role's card are measured here, once, while it is still
  /// closed: not in the frame the finger opens it in.
  void _warm() {
    final face = widget.face;
    final box = context.findRenderObject();
    if (face == null || box is! RenderBox || !box.hasSize) return;
    if (widget.inPlace) {
      return HeldFace.warm(
        context,
        face,
        Size(box.size.width, box.size.height + widget.reach),
        fill: true,
      );
    }
    final clock = widget.clearOf?.currentContext?.findRenderObject();
    if (clock is! RenderBox || !clock.hasSize) return;
    final screen = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final top = math.max(
      padding.top + HeldFace.topRoom(context, face),
      clock.localToGlobal(Offset(0, clock.size.height)).dy + Space.sm,
    );
    final foot = HeldFace.footOver(
      context,
      face,
      top: top,
      bottom: screen.height - padding.bottom - Space.sm,
    );
    if (foot == null) return;
    HeldFace.warm(
      context,
      face,
      Size(HeldFace.widthFor(screen.width), foot - top),
      fill: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _warm();
    });
    return _hold(context);
  }

  Widget _hold(BuildContext context) => TeachOnce(
    cue: Cue.hold,
    replay: widget.replay,
    builder: (context, teaching) => HoldToReveal(
      target: widget.target,
      face: widget.face,
      inPlace: widget.inPlace,
      reach: widget.reach,
      open: widget.open,
      onRevealChanged: widget.onRevealChanged,
      clearOf: widget.clearOf,
      faceKey: widget.faceKey,
      asked: widget.asked,
      onSlowTap: widget.onSlowTap,
      onRevealed: () {
        ref.read(learnedCuesProvider.notifier).learn(Cue.hold);
        widget.onRevealed?.call();
      },
      cover: widget.cover(teaching),
    ),
  );
}
