import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../copy/copy.dart';
import '../feel/ambient.dart';
import '../feel/leaving.dart';
import '../feel/motion_transform.dart';
import '../feel/press.dart';
import '../feel/press_paint.dart';
import '../feel/sounds.dart';
import '../layout/space.dart';
import '../skin/end_art.dart';
import '../skin/skin.dart';
import '../teach/learned_store.dart';
import 'art_picture.dart';
import 'deckle.dart';
import 'foot_row.dart';
import 'sound_shapes.dart';
import 'torn_paper.dart';

/// The soundboard (08): an old horn on its nail, in the middle of the place it
/// is given beside the screen's button; a tap opens a strip of cut-paper
/// pictures right above that button, and each sounds on this phone the moment
/// a finger lands on it ([Sounds.strike]), cutting the one before.
///
/// A touch anywhere else closes the strip and still does its own thing: no
/// barrier, no tap lost. The settings' cog closes it by its tap, as the sheet
/// opens ([FootTaken]), not by a finger that slides off it: it is one of the
/// strip's own ([touches]). No words, no vibration (a neighbour would feel it),
/// nothing sent. Where this phone's sound is off, or cannot be, there is no
/// horn: its place stays empty.
class SoundBoard extends ConsumerStatefulWidget {
  const SoundBoard({super.key});

  /// The [TapRegion.groupId] of what a touch on leaves the strip open.
  static const Object touches = SoundBoard;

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

  /// Null on a phone that knows it: no layer, no clock.
  bool? _swings;

  @override
  void initState() {
    super.initState();
    Sounds.boarded.addListener(_left);
    _stands(true);
    if (ref.read(learnedCuesProvider).contains(Cue.horn)) return;
    _swings = false;
    _scene = Timer(Motion.dawn, () => setState(() => _swings = true));
  }

  /// Once the tree is built: the settings' switch over this screen redraws.
  void _stands(bool here) =>
      scheduleMicrotask(() => Sounds.boardStands(this, here: here));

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
    _stands(false);
    super.dispose();
  }

  void _toggle() => _strip.isShowing ? _close() : _open();

  /// From the horn's place up to the page's foot. Measured when the strip
  /// opens and once after a frame that may have moved it, never by a layout
  /// that follows the horn: that one runs in every frame while it is open.
  var _over = 0.0;

  void _measure() {
    final page = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final horn = context.findRenderObject()! as RenderBox;
    final over =
        page.size.height - horn.localToGlobal(Offset.zero, ancestor: page).dy;
    if (over != _over) setState(() => _over = over);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The page turned or resized, or its words did.
    MediaQuery.sizeOf(context);
    MediaQuery.textScalerOf(context);
    // The settings opened without a touch (a screen reader's way).
    final taken = FootTaken.of(context);
    if (!_strip.isShowing) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_strip.isShowing) return;
      taken ? _close() : _measure();
    });
  }

  void _open() {
    if (LeavingScope.now(context)) return;
    _measure();
    Sounds.openBoard();
    _scene?.cancel();
    unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.horn));
    setState(_strip.show);
  }

  void _close() {
    if (!_strip.isShowing) return;
    Sounds.closeBoard();
    if (_swings != null) _swings = false;
    setState(_strip.hide);
  }

  @override
  Widget build(BuildContext context) {
    if (!Sounds.available) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: Sounds.silenced,
      builder: (context, silenced, _) => silenced
          ? const SizedBox.shrink()
          : OverlayPortal(
              controller: _strip,
              overlayChildBuilder: _stripOver,
              child: TapRegion(
                groupId: SoundBoard.touches,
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
  Widget _stripOver(BuildContext context) {
    return Positioned(
      // Moved, it is a new strip: an overlay child that only moves keeps its
      // old place for a screen reader.
      key: ValueKey((MediaQuery.sizeOf(context), _over)),
      left: Space.sm,
      right: Space.sm,
      bottom: _over + SoundBoard._edge,
      child: Center(
        heightFactor: 1,
        child: const TapRegion(groupId: SoundBoard.touches, child: _Strip()),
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
    this.swings,
  });

  /// Whether the strip is open.
  final bool open;

  /// Swings once, there and back, from when this turns true; null: never.
  final bool? swings;
  final VoidCallback onTap;

  static final _once = AmbientCue();

  static const _tallest = 72.0;

  /// How far it swings on its nail while the strip is open, away from the
  /// button, in turns.
  static const _raised = -0.03;

  /// How far that one swing goes, in turns.
  static const _swing = 0.035;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: open,
    label: SpokenCopy.sounds,
    excludeSemantics: true,
    onTap: onTap,
    child: Pressable(
      always: true,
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
            final horn = AnimatedRotation(
              turns: open ? _raised : 0,
              alignment: Alignment.topCenter,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : Motion.settle,
              child: PressSettle(
                press: press,
                child: ArtPicture(context.skin.art.end.piece(EndPiece.horn)),
              ),
            );
            // Its strap reaches over the button's row.
            return OverflowBox(
              minWidth: 0,
              minHeight: 0,
              maxHeight: _tallest,
              child: SizedBox(
                width: wide,
                height: wide / shape,
                child: swings == null ? horn : _swinging(horn),
              ),
            );
          },
        ),
      ),
    ),
  );

  static Matrix4 _turn(double t) => Matrix4.rotationZ(
    -_swing * (1 - t / 2) * math.sin(t * 2 * math.pi) * 2 * math.pi,
  );

  Widget _swinging(Widget horn) => Ambient(
    id: 'horn',
    still: 0,
    period: Motion.beat,
    curve: Curves.linear,
    reverse: false,
    cue: _once,
    running: swings!,
    builder: (context, at, child) => MotionTransform(
      animation: at,
      alignment: Alignment.topCenter,
      matrix: _turn,
      child: child!,
    ),
    child: horn,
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

  void _strike() => Sounds.strike(sound);

  @override
  Widget build(BuildContext context) {
    final night = context.skin.night;
    return Semantics(
      button: true,
      label: soundNames[sound.name],
      excludeSemantics: true,
      onTap: _strike,
      child: Pressable(
        // Which it is, for the count of taps (`control_kind.dart`).
        builder: (context, press, child) => MetaData(
          metaData: sound,
          // Every landing strikes, a second finger's on the same picture too
          // (a plain tap follows one finger at a time).
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            gestures: {
              MultiTapGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                    MultiTapGestureRecognizer
                  >(
                    MultiTapGestureRecognizer.new,
                    (fingers) => fingers.onTapDown = (_, _) => _strike(),
                  ),
            },
            child: PressSettle(press: press, child: child!),
          ),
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
