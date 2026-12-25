import 'dart:async';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/sleep/table_sleep_provider.dart';
import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/ambient.dart';
import '../../../../design_system/layout/main_place.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/button_keys.dart';
import '../../../../design_system/primitives/fit_line.dart';
import '../../../../design_system/primitives/paper_pin.dart';
import '../../../../design_system/primitives/paper_piece.dart';
import '../../../../design_system/primitives/primary_button_kinds.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/skin/dress.dart';
import '../../../../design_system/skin/dress_style.dart';
import '../../../../design_system/skin/ground.dart';
import '../../../../design_system/skin/ground_scope.dart';
import '../../../../design_system/skin/skin.dart';

/// [child], the whole shell, and over it while the table sleeps
/// ([tableAsleepProvider]) one paper, "Tap to wake", on the main button's
/// place ([MainPlace]; at the foot where the screen has none). The page
/// under it is dim, stands still, and is not there for a screen reader or the
/// keyboard.
///
/// A tap anywhere wakes the table (`tableSleepProvider` hears every finger as
/// it lands) and presses nothing underneath, where what is shown may be hours
/// old; nor does the second half of a double tap. The paper is gone with the
/// finger's landing, whatever the network says: it comes back when the wake
/// fails.
class AsleepCover extends ConsumerStatefulWidget {
  const AsleepCover({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AsleepCover> createState() => _AsleepCoverState();
}

class _AsleepCoverState extends ConsumerState<AsleepCover> {
  final _places = MainPlaces();

  /// Where the main button lies, once a frame has [_looked].
  Rect? _at;
  var _looked = false;
  var _looking = false;

  /// The finger that woke the table is down, or was a moment ago.
  var _touched = false;
  Timer? _lets;

  void _down(PointerDownEvent _) {
    _lets?.cancel();
    if (!_touched) setState(() => _touched = true);
  }

  void _up(PointerEvent _) {
    _lets?.cancel();
    _lets = Timer(kDoubleTapTimeout, () => setState(() => _touched = false));
  }

  /// Looks again after every frame drawn while the paper is up, and asks for
  /// none: a screen still arriving carries its button with it.
  void _look() {
    if (_looking) return;
    _looking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _looking = false;
      if (!mounted) return;
      if (!ref.read(tableAsleepProvider)) {
        _looked = false;
        return;
      }
      final at = _places.within(context.findRenderObject()! as RenderBox);
      if (at != _at || !_looked) {
        setState(() {
          _at = at;
          _looked = true;
        });
      }
      _look();
    });
  }

  @override
  void dispose() {
    _lets?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final asleep = ref.watch(tableAsleepProvider);
    if (asleep) _look();
    return Stack(
      children: [
        Positioned.fill(
          child: AmbientRest(
            resting: asleep,
            child: ExcludeFocus(
              excluding: asleep,
              child: ExcludeSemantics(
                excluding: asleep,
                child: MainPlacesScope(places: _places, child: widget.child),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: Listener(
            behavior: asleep || _touched
                ? HitTestBehavior.opaque
                : HitTestBehavior.deferToChild,
            onPointerDown: _down,
            onPointerUp: _up,
            onPointerCancel: _up,
            child: asleep && _looked
                ? _Asleep(at: _at, onWake: ref.read(tableSleepProvider).wake)
                : const SizedBox.expand(),
          ),
        ),
      ],
    );
  }
}

/// The dimmed page and the paper on it.
class _Asleep extends StatelessWidget {
  const _Asleep({required this.at, required this.onWake});

  final Rect? at;
  final VoidCallback onWake;

  /// How far the paper reaches past the button on every side: none of its
  /// amber shows round the paper's torn, tilted edge.
  static const _past = Space.xs;

  @override
  Widget build(BuildContext context) => GroundScope(
    ground: GroundKind.night,
    child: DressScope(
      dress: Dress.paper,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Motion.within(context, Motion.reveal),
        builder: (context, ink, child) =>
            FadeTransition(opacity: AlwaysStoppedAnimation(ink), child: child),
        child: ColoredBox(
          color: context.skin.scrim,
          child: LayoutBuilder(
            builder: (context, box) {
              final place = (at ?? _foot(context, box.biggest)).inflate(_past);
              return Stack(
                children: [
                  // Larger words make it taller, upwards.
                  Positioned(
                    left: place.left,
                    width: place.width,
                    bottom: box.maxHeight - place.bottom,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: place.height),
                      child: _WakePaper(onWake: onWake),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  /// Where a screen's main button lies when it has one.
  static Rect _foot(BuildContext context, Size size) {
    final column = size.width.clamp(0.0, ScreenFrame.maxWidth);
    final height = ButtonSize.regular.primaryHeight;
    return Rect.fromLTWH(
      (size.width - column) / 2 + Space.gutter,
      size.height -
          MediaQuery.paddingOf(context).bottom -
          Space.screenBottom -
          height,
      column - 2 * Space.gutter,
      height,
    );
  }
}

class _WakePaper extends StatefulWidget {
  const _WakePaper({required this.onWake});

  final VoidCallback onWake;

  @override
  State<_WakePaper> createState() => _WakePaperState();
}

class _WakePaperState extends State<_WakePaper> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final ink = PaperPiece.inkOf(context, PaperPart.scrap);
    final pin = context.skin.parts.pinSize;
    return Semantics(
      container: true,
      button: true,
      label: CommonCopy.wake,
      excludeSemantics: true,
      onTap: widget.onWake,
      child: ButtonKeys(
        onTap: widget.onWake,
        held: false,
        onFocus: (value) => setState(() => _focused = value),
        child: PaperPiece(
          part: PaperPart.scrap,
          id: CommonCopy.wake,
          lifted: _focused,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: Space.sm + pin,
                  vertical: Space.xxs,
                ),
                child: FitWords(
                  CommonCopy.wake,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  floor: ReadingFloor.act,
                  style: context.skin.typography.headline.copyWith(color: ink),
                ),
              ),
              Positioned(
                left: Space.xs,
                top: Space.xs,
                child: PaperPin(ink: ink),
              ),
              Positioned(
                right: Space.xs,
                top: Space.xs,
                child: PaperPin(ink: ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
