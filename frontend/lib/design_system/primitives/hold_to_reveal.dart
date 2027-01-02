import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';

import '../copy/copy.dart';
import '../feel/leaving.dart';
import '../feel/press.dart';
import '../feel/press_paint.dart';
import '../faces/face_content.dart';
import '../faces/held_face.dart';
import '../layout/space.dart';
import '../skin/ground_scope.dart';
import '../skin/dress.dart';
import '../skin/skin.dart';
import 'finger_hold.dart';
import 'hold_press.dart';
import 'paper_flip.dart';
import 'paper_light.dart';

/// How the face came to be shown.
enum _Shown { held, activated, opened }

/// A secret behind press-and-hold (first-time play spec, section 2): [cover]
/// shows until the player presses; [face] is drawn as a role card
/// ([HeldFace]). [inPlace] (04, the card in your hand): the card turns over
/// where it is, filling the cover's own frame, like a piece of paper
/// ([PaperFlip]: a cut with reduce motion), with a light vibration as the face
/// lands. Otherwise the face is drawn above the touch point, as large as fits
/// there (below it, clear of the thumb, when above has less room).
///
/// - The face shows [holdDelay] after the press and hides on release, however
///   long it is held (no cap: spec section 8); let go of before it was ever
///   drawn (a busy phone), it is drawn, up for a moment, and goes.
/// - [onRevealed] fires the moment the face shows: a reveal counts then (it
///   learns the `hold` cue and opens gates), with no minimum time up. The
///   face is timed from the finger, by the pointer events' own times
///   ([FingerTimedLongPress], [fingerTime]): a busy phone that handles the
///   landing late still shows it, and counts it, for a hold of [holdDelay].
///   The hold is the first finger's: another touching the card meanwhile
///   does not end it. A face taller than its room slides with it
///   ([HoldSlide]).
/// - A tap is not a reveal: it reaches the [cover] at once (on the night
///   board, a pick), with no double-tap wait.
/// - A screen reader's activate, a switch or the keyboard (Enter, Space)
///   shows it until activated again, reads it aloud, and counts as a reveal
///   at once. Until then the face is a button labelled "{target}, hidden.
///   Activate to show."
/// - Each new showing shows the face's next page.
///
/// A face shown in any way still hides by itself when focus moves away, when
/// another route covers its screen (no secret behind a dialog's scrim), when
/// its screen gives way to the next, and when the app is left.
///
/// Nothing about the hidden state depends on the secret: the face is built
/// only while shown (it is not in the tree, or read out, otherwise), and the
/// widget is always the cover's size, the face drawn in the cover's box or
/// above it in the overlay. Its art is precached (`precacheArt`): revealing
/// it takes the same time whatever it is.
class HoldToReveal extends StatefulWidget {
  const HoldToReveal({
    super.key,
    required this.cover,
    required this.face,
    required this.target,
    this.onRevealed,
    this.onRevealChanged,
    this.inPlace = false,
    this.reach = 0,
    this.away = false,
    this.open = false,
    this.clearOf,
    this.faceKey,
    this.asked = false,
    this.onSlowTap,
    this.slide,
  });

  /// The face is up by itself, on its first page, while this is true, drawn
  /// as a held one is, above the card's centre. It is not a reveal (nothing
  /// counts, nothing is learned). The screen puts it away by setting this
  /// false; when it hides as any face does, [onRevealChanged] says so.
  final bool open;

  /// The widget at the screen's top the face stays under (the clock), however
  /// small that makes it. Null: the face has the screen to its top.
  final GlobalKey? clearOf;

  /// Where the face over the screen is, for a screen that takes it over.
  final GlobalKey? faceKey;

  /// Its player asked for the [open] face: a screen reader reads it.
  final bool asked;

  /// A press let go of within [slowTap] was a tap, though the face showed:
  /// true keeps it up, [open].
  final bool Function()? onSlowTap;

  /// Slides a tall face that the screen draws itself ([away]).
  final HoldSlide? slide;

  final Widget cover;

  /// The face is drawn by the screen, somewhere of its own (08's square: the
  /// board's area, from its top), while [onRevealChanged] says it is shown;
  /// this draws nothing but the [cover]. Every other rule here holds.
  final bool away;

  /// The face replaces the cover in its own box, not over the screen.
  final bool inPlace;

  /// [inPlace]: how much further down than the cover the face comes while it
  /// shows, over what lies under the card ([HeldFace.readable]). The same
  /// whatever the secret.
  final double reach;

  /// Null: not known yet, and the [cover] does not open.
  final FaceContent? face;

  /// What this is ("Your card", "You", "My night"): its spoken name.
  final String target;

  /// Told each time a reveal counts.
  final VoidCallback? onRevealed;

  /// Told each time the face is shown or hidden.
  final ValueChanged<bool>? onRevealChanged;

  /// How long a press lasts before the face shows: a shorter one is a tap
  /// (on the night board, a pick).
  static const holdDelay = Duration(milliseconds: 120);

  static const slowTap = Duration(milliseconds: 300);

  /// Between the face's lower edge and the touch point.
  static const gap = Space.lg;

  /// Below the touch point, room for the thumb, when there is no room above.
  static const thumb = 72.0;

  /// The face turning over in place, to the face ([PaperFlip.turn]) and
  /// back to the cover ([PaperFlip.turnBack], never slower than `press`).
  static const flip = PaperFlip.turn;

  @override
  State<HoldToReveal> createState() => _HoldToRevealState();
}

class _HoldToRevealState extends State<HoldToReveal>
    with WidgetsBindingObserver {
  final _portal = OverlayPortalController();
  late final _slide = widget.slide ?? HoldSlide();
  _Shown? _shown;

  /// Where the face is drawn above: the touch point as a share of the
  /// cover's own box (its centre with no touch), so a screen that changes
  /// under a held finger never strands it.
  var _anchor = const Offset(0.5, 0.5);

  /// How many times the face has been shown: which page is next.
  var _showings = 0;
  var _focusHighlight = false;

  /// The finger holding the card: only its own events end the hold.
  int? _finger;
  var _landed = Duration.zero;

  /// How long the press just let go of lasted; zero for none.
  var _lasted = Duration.zero;

  /// The frames still to draw before a held face was seen; let go of already.
  var _undrawn = 0;
  var _letGo = false;

  /// The next frame's callback while such a face is still up ([_leave]).
  int? _leaving;

  bool get _visible => _shown != null;
  bool get _spoken =>
      _shown == _Shown.activated || widget.asked && _shown == _Shown.opened;

  @override
  void didUpdateWidget(HoldToReveal old) {
    super.didUpdateWidget(old);
    if (widget.open == old.open) return;
    if (widget.open) {
      // The portal cannot be opened while the tree is being built.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.open) _open();
      });
    } else if (_shown == _Shown.opened) {
      _hide();
    }
  }

  void _open() {
    if (_covered || widget.face == null || _shown == _Shown.opened) return;
    _stay();
    final wasVisible = _visible;
    setState(() {
      _shown = _Shown.opened;
      _anchor = const Offset(0.5, 0.5);
      _showings = 0;
    });
    if (!widget.inPlace && !widget.away) _portal.show();
    if (!wasVisible) widget.onRevealChanged?.call(true);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Another route over this one (a dialog, a sheet), or its screen going.
    if (_covered && _visible) _hideQuietly();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stay();
    if (widget.slide == null) _slide.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _hide();
  }

  bool get _covered =>
      ModalRoute.of(context)?.isCurrent == false || LeavingScope.now(context);

  void _show(_Shown how, Offset anchor) {
    if (_covered || widget.face == null) return;
    widget.onRevealed?.call();
    final wasVisible = _visible;
    setState(() {
      _shown = how;
      _anchor = anchor;
      _showings++;
    });
    _letGo = false;
    _stay();
    if (how == _Shown.held) _countDrawn();
    // A face turned in place, or shown elsewhere ([HoldToReveal.away]),
    // needs no overlay layer.
    if (!widget.inPlace && !widget.away) _portal.show();
    // One opened by a tap may be on its way out as the hold takes it.
    if (!wasVisible || widget.open) widget.onRevealChanged?.call(true);
  }

  void _hide() {
    if (!mounted || !_visible) return;
    _stay();
    setState(() => _shown = null);
    _closePortal();
    widget.onRevealChanged?.call(false);
  }

  /// Hides while this widget is being rebuilt, without calling setState.
  void _hideQuietly() {
    _stay();
    _shown = null;
    final changed = widget.onRevealChanged;
    scheduleMicrotask(() {
      _closePortal();
      changed?.call(false);
    });
  }

  /// The overlay's layer goes once the face does: an open one drew the whole
  /// screen again at every tick of the clock.
  void _closePortal() {
    // Asked in a build (the screen took [HoldToReveal.open] away): the
    // overlay cannot be changed while the tree is built, so after the frame.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _closePortal());
      return;
    }
    if (mounted && !_visible && _portal.isShowing) _portal.hide();
  }

  /// Where [touch] is on the card, as a share of its size where it was last
  /// laid out (a hold is taken at the start of a frame, before its layout).
  Offset _shareOf(Offset touch) {
    final box = context.findRenderObject();
    final size = box is RenderBox && box.hasSize ? box.size : null;
    if (size == null || size.isEmpty) return const Offset(0.5, 0.5);
    return Offset(touch.dx / size.width, touch.dy / size.height);
  }

  void _activate() {
    if (_shown == _Shown.activated) {
      _hide();
    } else {
      _show(_Shown.activated, const Offset(0.5, 0.5));
    }
  }

  /// [tap]: the lift says it was no hold after all (the timer took it first).
  void _release({bool tap = false}) {
    if (!mounted || _shown != _Shown.held || _letGo) return;
    if (_lasted > Duration.zero &&
        _lasted < HoldToReveal.slowTap &&
        (widget.onSlowTap?.call() ?? false)) {
      return setState(() {
        _shown = _Shown.opened;
        _showings = 0;
      });
    }
    final away =
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed &&
        WidgetsBinding.instance.lifecycleState != null;
    _undrawn > 0 && !tap && !away ? _letGo = true : _hide();
  }

  /// Whether showing it is a turn ([PaperFlip]), not a cut.
  bool get _turns => widget.inPlace && !MediaQuery.disableAnimationsOf(context);

  /// A hold taken by the lift itself (a phone too busy) would show and hide
  /// its face in one event, never drawn: it is drawn first (a turn's first
  /// frame is still the back, so two), and stays as long as a card takes to
  /// turn over: a look, not a flash.
  void _countDrawn() {
    final waiting = _undrawn > 0;
    _undrawn = _turns ? 2 : 1;
    if (!waiting) _afterFrame();
  }

  void _afterFrame() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (--_undrawn > 0) {
        SchedulerBinding.instance.scheduleFrame();
        _afterFrame();
      } else if (_letGo && _shown == _Shown.held) {
        _leave(
          HoldToReveal.flip * (_turns ? 2 : 1),
          GestureBinding.instance.samplingClock.stopwatch()..start(),
        );
      }
    });
  }

  /// Hides it in the first frame [after] it was drawn; by the frames: on a
  /// slow page a timer ran a second and more late.
  void _leave(Duration after, Stopwatch drawn) {
    _leaving = SchedulerBinding.instance.scheduleFrameCallback((_) {
      _leaving = null;
      if (_shown != _Shown.held) return;
      drawn.elapsed >= after ? _hide() : _leave(after, drawn);
    });
  }

  void _stay() {
    if (_leaving case final id?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    }
    _leaving = null;
  }

  /// The finger on the card in place slid too far to be a hold: the card
  /// comes back up though the finger stays, and presses again on the next.
  var _gaveUp = false;

  void _cancelled() {
    if (widget.inPlace &&
        _finger != null &&
        _shown != _Shown.held &&
        !_gaveUp) {
      setState(() => _gaveUp = true);
    }
    _release();
  }

  void _fingerOn(PointerDownEvent event) {
    if (_finger != null && _shown == _Shown.held) return;
    _finger = event.pointer;
    _landed = event.timeStamp;
    _lasted = Duration.zero;
  }

  void _fingerOff(PointerEvent event) {
    if (event.pointer != _finger) return;
    _finger = null;
    // Its card can leave the screen under a finger, which lifts after.
    if (!mounted) return;
    if (_gaveUp) setState(() => _gaveUp = false);
    final held = fingerTime(_landed, event.timeStamp);
    if (event is PointerUpEvent) _lasted = held;
    _release(tap: held > Duration.zero && held < HoldToReveal.holdDelay);
  }

  void _lostFocus() {
    if (_shown == _Shown.activated) _hide();
  }

  @override
  Widget build(BuildContext context) {
    // Only with a face up; one opened in the frame its screen goes hides now.
    if (_visible && LeavingScope.of(context)) _hideQuietly();
    final theme = Theme.of(context).extension<Skin>();
    final skin = theme != null && context.dress.isPaper
        ? theme.dressedUp ?? theme
        : theme;
    final kind = GroundScope.maybeOf(context);
    final ground = skin != null && kind != null ? skin.ground(kind) : null;
    final focusColor = ground?.selection ?? Theme.of(context).focusColor;
    final focusWidth = skin?.shape.selectedRing ?? 3;
    final radius = BorderRadius.circular(skin?.shape.radius ?? 0);

    return Semantics(
      container: true,
      button: true,
      label: _visible
          ? widget.target
          : SpokenCopy.hidden.fill({'target': widget.target}),
      onTap: _activate,
      onDidLoseAccessibilityFocus: _lostFocus,
      child: FocusableActionDetector(
        onShowFocusHighlight: (value) =>
            setState(() => _focusHighlight = value),
        onFocusChange: (focused) {
          if (!focused) _lostFocus();
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => _activate(),
          ),
        },
        child: OverlayPortal.overlayChildLayoutBuilder(
          controller: _portal,
          overlayChildBuilder: widget.inPlace || widget.away ? _nothing : _face,
          child: Container(
            // Dressed up the focus is a lift (the paper's shadow deepens), not
            // an outline.
            decoration: _focusHighlight && context.dress.isPaper
                ? BoxDecoration(
                    borderRadius: radius,
                    boxShadow: ground?.elevation.selected.litBy(context),
                  )
                : null,
            foregroundDecoration: _focusHighlight && !context.dress.isPaper
                ? BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(
                      color: focusColor,
                      width: focusWidth,
                      strokeAlign: BorderSide.strokeAlignOutside,
                    ),
                  )
                : null,
            // The card turned in place presses the frame the finger lands
            // (`Pressable`); nothing is rebuilt for it. Once the face shows,
            // every press under the hold is given back: the face answers.
            child: PressHandedOver(
              took: _shown == _Shown.held,
              child: widget.inPlace
                  ? Pressable(
                      holds: true,
                      enabled: !_gaveUp,
                      builder: (context, press, _) => _held(context, press),
                    )
                  : _held(context, kAlwaysDismissedAnimation),
            ),
          ),
        ),
      ),
    );
  }

  Widget _held(BuildContext context, Animation<double> press) => Listener(
    onPointerDown: _fingerOn,
    onPointerUp: _fingerOff,
    onPointerCancel: _fingerOff,
    child: RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      // Assistive technology shows it through the Semantics above.
      excludeFromSemantics: true,
      gestures: {
        FingerTimedLongPress:
            GestureRecognizerFactoryWithHandlers<FingerTimedLongPress>(
              () => FingerTimedLongPress(duration: HoldToReveal.holdDelay),
              (recognizer) => recognizer
                ..onLongPressStart = ((details) {
                  _slide.start();
                  _show(_Shown.held, _shareOf(details.localPosition));
                })
                ..onLongPressMoveUpdate = ((details) =>
                    _slide.follow(details.localOffsetFromOrigin.dy))
                ..onLongPressEnd = ((_) => _release())
                ..onLongPressCancel = _cancelled,
            ),
      },
      // Hidden information: the cover sets the size, shown or not.
      child: HoldPress(
        held: _shown == _Shown.held,
        child: widget.inPlace ? _turned(context, press) : widget.cover,
      ),
    ),
  );

  static Widget _nothing(BuildContext context, OverlayChildLayoutInfo _) =>
      const SizedBox.shrink();

  /// In place: the card turns over like paper ([PaperFlip]): the cover is
  /// its back, in its own box, and the face its other side. The cover
  /// sets the size, so nothing about the hidden state depends on the secret.
  Widget _turned(BuildContext context, Animation<double> press) => PaperFlip(
    turned: _visible,
    press: press,
    reach: widget.reach,
    back: widget.cover,
    // The face side still faces the table until the turn crosses its
    // edge. The secret goes away in the very first closed frame.
    face: (context) => _visible ? _drawn(fill: true) : HeldFace.barePaper,
  );

  Widget _drawn({Key? key, bool fill = false}) => IgnorePointer(
    child: HeldFace(
      key: key,
      content: widget.face!,
      page: math.max(0, _showings - 1),
      announce: _spoken,
      slide: _slide,
      fill: fill,
    ),
  );

  /// The face, in the overlay, above the touch point, or below it, clear of the
  /// thumb, with more room there. Placed at layout, always whole on screen.
  Widget _face(BuildContext context, OverlayChildLayoutInfo info) {
    if (!_visible || widget.face == null) return const SizedBox.shrink();
    final screen = info.overlaySize;
    final padding = MediaQuery.paddingOf(context);
    final width = HeldFace.widthFor(screen.width);
    final touch = MatrixUtils.transformPoint(
      info.childPaintTransform,
      Offset(
        _anchor.dx * info.childSize.width,
        _anchor.dy * info.childSize.height,
      ),
    );
    final top = math.max(
      padding.top + HeldFace.topRoom(context, widget.face!),
      footOf(widget.clearOf, context),
    );
    final bottom = screen.height - padding.bottom - Space.sm;
    final aboveEnds = math.min(touch.dy - HoldToReveal.gap, bottom);
    final belowStarts = math.max(touch.dy + HoldToReveal.thumb, top);
    // A role's card over the night board: one height, in the middle. No finger
    // is on one that opened by itself: short of room it reaches over the card.
    final board = widget.clearOf == null
        ? null
        : HeldFace.footOver(context, widget.face!, top: top, bottom: bottom);
    final reaches =
        board ??
        (widget.clearOf == null || _shown == _Shown.held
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
    final middle = widget.clearOf == null ? touch.dx : screen.width / 2;
    final double x = (middle - width / 2).clamp(
      Space.gutter,
      math.max(Space.gutter, screen.width - Space.gutter - width),
    );
    final face = ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: math.max(0, above ? roomAbove : roomBelow),
      ),
      // Only the anchor needs to follow the board on every clock tick.
      child: RepaintBoundary(child: _drawn(key: widget.faceKey)),
    );
    final foot = above ? screen.height - reaches : null;
    final lies = Positioned(
      left: x,
      width: width,
      top: above ? null : belowStarts,
      bottom: foot,
      child: face,
    );
    return Stack(children: [lies]);
  }
}
