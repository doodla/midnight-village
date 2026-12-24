import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../copy/copy.dart';
import '../feel/ambient.dart';
import '../feel/press.dart';
import '../feel/press_paint.dart';
import '../feel/sounds.dart';
import '../layout/space.dart';
import '../skin/end_art.dart';
import '../skin/skin.dart';
import '../teach/learned_store.dart';
import 'art_picture.dart';
import 'deckle.dart';
import 'sound_shapes.dart';
import 'torn_paper.dart';

/// The soundboard (08): an old horn on its nail, in the middle of the place it
/// is given beside the screen's button; a tap opens a strip of cut-paper
/// pictures right above that button, and each sounds on this phone the moment
/// a finger lands on it ([Sounds.strike]), cutting the one before.
///
/// A touch anywhere else closes the strip and still does its own thing: no
/// barrier, no tap lost. No words, no vibration (a neighbour would feel it),
/// nothing sent. Where this phone's sound is off, or cannot be, there is no
/// horn: its place stays empty.
class SoundBoard extends ConsumerStatefulWidget {
  const SoundBoard({super.key, this.yields = false});

  /// Something the player must see has come where the strip lies (the foot's
  /// "Not sent."): an open strip shuts.
  final bool yields;

  /// The strip's inside, and over the button.
  static const _edge = Space.sm;

  @override
  ConsumerState<SoundBoard> createState() => _SoundBoardState();
}

class _SoundBoardState extends ConsumerState<SoundBoard> {
  final _strip = OverlayPortalController();

  /// Until this device has opened a strip, the horn swings once
  /// ([Cue.horn]), when the change that brought its screen is over.
  Timer? _scene;
  var _swings = false;

  @override
  void initState() {
    super.initState();
    Sounds.boarded.addListener(_left);
    if (ref.read(learnedCuesProvider).contains(Cue.horn)) return;
    _scene = Timer(Motion.dawn, () => setState(() => _swings = true));
  }

  @override
  void didUpdateWidget(SoundBoard old) {
    super.didUpdateWidget(old);
    if (!widget.yields || old.yields) return;
    // Not while the tree is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _close();
    });
  }

  /// The talk is over while its screen still stands: the strip lies over
  /// every screen, so it goes at once.
  void _left() {
    if (!Sounds.boarded.value) _close();
  }

  @override
  void dispose() {
    _scene?.cancel();
    Sounds.boarded.removeListener(_left);
    Sounds.leaveBoard();
    super.dispose();
  }

  void _toggle() => _strip.isShowing ? _close() : _open();

  void _open() {
    Sounds.openBoard();
    _scene?.cancel();
    _swings = false;
    unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.horn));
    setState(_strip.show);
  }

  void _close() {
    if (!_strip.isShowing) return;
    Sounds.closeBoard();
    setState(_strip.hide);
  }

  @override
  Widget build(BuildContext context) {
    if (!Sounds.available) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: Sounds.silenced,
      builder: (context, silenced, _) => silenced
          ? const SizedBox.shrink()
          : OverlayPortal.overlayChildLayoutBuilder(
              controller: _strip,
              overlayChildBuilder: _stripOver,
              child: TapRegion(
                groupId: this,
                onTapOutside: (_) => _close(),
                child: SoundHorn(
                  open: _strip.isShowing,
                  swings: _swings,
                  onTap: _toggle,
                ),
              ),
            ),
    );
  }

  /// The strip, over the board's foot: the width of the page between the
  /// gutters, its lower edge just over the button beside the horn.
  Widget _stripOver(BuildContext context, OverlayChildLayoutInfo info) {
    final top = MatrixUtils.transformPoint(
      info.childPaintTransform,
      Offset.zero,
    ).dy;
    return Positioned(
      left: Space.sm,
      right: Space.sm,
      bottom: info.overlaySize.height - top + SoundBoard._edge,
      child: Center(
        heightFactor: 1,
        child: TapRegion(groupId: this, child: const _Strip()),
      ),
    );
  }
}

/// The horn on its nail, as large as its place lets it be.
class SoundHorn extends StatelessWidget {
  const SoundHorn({
    super.key,
    required this.open,
    required this.onTap,
    this.swings = false,
  });

  /// Whether the strip is open.
  final bool open;

  /// Swings once, there and back, from when this is set.
  final bool swings;
  final VoidCallback onTap;

  static final _once = AmbientCue();

  static const _tallest = 72.0;

  /// How far it swings on its nail while the strip is open, away from the
  /// button, in turns.
  static const _raised = -0.03;

  /// How far that one swing goes, in turns.
  static const _swing = 0.05;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: open,
    label: SpokenCopy.sounds,
    excludeSemantics: true,
    onTap: onTap,
    child: Pressable(
      builder: (context, press, _) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, box) {
            final shape = EndPiece.horn.pixels.aspectRatio;
            final wide = math.min(
              math.min(box.maxWidth, Sizes.finger),
              _tallest * shape,
            );
            // Its strap reaches over the button's row.
            return OverflowBox(
              minWidth: 0,
              minHeight: 0,
              maxHeight: _tallest,
              child: SizedBox(
                width: wide,
                height: wide / shape,
                child: Ambient(
                  id: 'horn',
                  still: 0,
                  period: Motion.beat,
                  curve: Curves.linear,
                  reverse: false,
                  cue: _once,
                  running: swings,
                  builder: (context, at, child) => AnimatedBuilder(
                    animation: at,
                    builder: (context, child) => Transform.rotate(
                      angle:
                          -_swing *
                          (1 - at.value / 2) *
                          math.sin(at.value * 2 * math.pi) *
                          2 *
                          math.pi,
                      alignment: Alignment.topCenter,
                      child: child,
                    ),
                    child: child,
                  ),
                  child: AnimatedRotation(
                    turns: open ? _raised : 0,
                    alignment: Alignment.topCenter,
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : Motion.settle,
                    child: PressSettle(
                      press: press,
                      child: ArtPicture(
                        context.skin.art.end.piece(EndPiece.horn),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

/// The opened strip: a torn piece of navy paper, the pictures in two rows.
class _Strip extends StatelessWidget {
  const _Strip();

  static const _widest = 420.0;
  static const _shape = DeckleBorder(
    seed: 23,
    depth: 4,
    step: 9,
    torn: true,
    grain: true,
  );

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    const sounds = Sounds.board;
    final across = (sounds.length / 2).ceil();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _widest),
      child: DecoratedBox(
        decoration: TornPaper(
          shape: _shape,
          color: skin.night.ground,
          shadows: [
            BoxShadow(
              color: skin.parts.boardShade.withValues(alpha: 0.6),
              blurRadius: 12,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(SoundBoard._edge),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var row = 0; row < sounds.length; row += across)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final sound in sounds.skip(row).take(across))
                      Flexible(child: SoundKey(sound: sound)),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One picture of the soundboard: bone on the strip, and navy on a bone scrap
/// from the touch until its sound has ended.
class SoundKey extends StatelessWidget {
  const SoundKey({super.key, required this.sound});

  final Sfx sound;

  static const _picture = 36.0;
  static const _height = Sizes.finger;
  static const _between = 3.0;

  void _strike([Object? _]) => Sounds.strike(sound);

  @override
  Widget build(BuildContext context) {
    final night = context.skin.night;
    return Semantics(
      button: true,
      label: soundNames[sound.name],
      excludeSemantics: true,
      onTap: _strike,
      child: Pressable(
        builder: (context, press, child) => Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _strike,
          child: PressSettle(press: press, child: child!),
        ),
        child: SizedBox(
          height: _height,
          width: double.infinity,
          child: ValueListenableBuilder(
            valueListenable: Sounds.struck,
            builder: (context, struck, _) {
              final on = struck == sound;
              return CustomPaint(
                painter: _KeyPainter(
                  soundShape(sound.name)!,
                  ink: on ? night.ground : night.text,
                  scrap: on ? night.text : null,
                  seed: sound.name.length * 7 + sound.name.codeUnitAt(0),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _KeyPainter extends CustomPainter {
  const _KeyPainter(
    this.shape, {
    required this.ink,
    required this.scrap,
    required this.seed,
  });

  final Path shape;
  final Color ink;

  /// The paper under the picture; null at rest.
  final Color? scrap;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    if (scrap case final scrap?) {
      final paper = (Offset.zero & size).deflate(SoundKey._between);
      canvas.drawPath(
        DeckleBorder(seed: seed, torn: true).getOuterPath(paper),
        Paint()..color = scrap,
      );
    }
    const scale = SoundKey._picture / soundShapeBox;
    canvas
      ..translate(
        (size.width - SoundKey._picture) / 2,
        (size.height - SoundKey._picture) / 2,
      )
      ..scale(scale)
      ..drawPath(shape, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_KeyPainter old) =>
      old.ink != ink || old.scrap != scrap || old.shape != shape;
}
