import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../core/router/back_policy.dart';
import '../copy/copy.dart';
import '../faces/face_content.dart';
import '../faces/held_face.dart';
import '../faces/reading_time.dart';
import '../feel/phase_change.dart';
import '../layout/space.dart';
import '../primitives/sealed_note.dart';
import '../primitives/until_touched.dart';
import '../skin/dress.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';

/// What a phone's own night action told it, still to be read as the talk
/// begins: the [face], [place] on the screen where the night board had it
/// open (null: it was still to come), and since when ([opened]).
@immutable
class NightCard {
  const NightCard({required this.face, this.place, this.opened});

  final FaceContent face;
  final Rect? place;
  final DateTime? opened;
}

/// The night board's open card, as it is taken over by the talk: where it is
/// drawn ([face]), and that the talk draws it now ([taken]).
class NightCardLink {
  final face = GlobalKey();
  final taken = ValueNotifier(false);

  Rect? get place {
    final box = face.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }
}

/// [card] over the talk, until it is in My night's envelope ([note]).
///
/// It stays where the board had it, with no cut, while the day comes up round
/// it; one still to come rises out of the envelope as the talk stands. Once
/// the talk stands and it has been up for its reading time
/// ([FaceContent.readingTime], from when it opened), it goes into the
/// envelope by itself; the lift of a finger on it, or Back, does it at once.
/// A finger resting on it keeps it, and so does a screen reader. A touch that
/// comes down before the talk has stood for [firstMoment] was meant for the
/// screen before and does nothing to it. Everything beside it takes its own
/// touches all the while: nothing waits for it.
///
/// It shrinks to a little less than the envelope and slides behind its front
/// paper, in front of the open flap; [onIn] then lets the flap fall. Reduce
/// motion: gone in one frame. It hides at once, as any face does, when
/// another route covers it, the screen leaves or the app goes to the
/// background.
class NightCardOver extends StatefulWidget {
  const NightCardOver({
    super.key,
    required this.card,
    required this.now,
    required this.note,
    required this.low,
    required this.room,
    required this.onOut,
    required this.onIn,
    required this.child,
  });

  /// Null: none, [child] alone.
  final NightCard? card;
  final DateTime Function() now;

  /// The envelope ([SealedNote]), and whether it opens at its side.
  final GlobalKey note;
  final ValueGetter<bool> low;

  /// The board, which a card still to come stays inside.
  final GlobalKey room;

  /// The card is out of the envelope, or on its way.
  final VoidCallback onOut;

  /// It is in.
  final VoidCallback onIn;
  final Widget child;

  static const firstMoment = Motion.reveal;

  /// Into the envelope: shrunk to its mouth, then down behind its paper.
  static const goesIn = Duration(milliseconds: 350);
  static const _shrinks = 0.55;

  /// Of the envelope's width, or height ([low]), what the card shrinks to.
  static const _share = 0.82;

  @override
  State<NightCardOver> createState() => _NightCardOverState();
}

class _NightCardOverState extends State<NightCardOver>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _portal = OverlayPortalController();

  /// How far in the envelope it is: 0 lies open, 1 gone.
  late final _in = AnimationController(
    vsync: this,
    duration: NightCardOver.goesIn,
  );
  Timer? _read;
  Timer? _first;
  Animation<double>? _change;

  /// The talk stands: the change to it has ended.
  var _stands = false;

  /// Touches mean this card now ([NightCardOver.firstMoment]).
  var _answers = false;
  int? _finger;
  var _due = false;
  var _done = false;
  late DateTime _opened;

  /// The one it was built with: a card is over the talk once.
  late final NightCard? _own = widget.card;

  NightCard? get _card => _done ? null : _own;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final card = _own;
    if (card == null) return;
    _opened = card.opened ?? widget.now();
    _portal.show();
    if (card.place == null) _in.value = 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_card == null) return;
    final scope = ChangeScope.maybeOf(context);
    if ((scope?.leaving ?? false) ||
        ModalRoute.of(context)?.isCurrent == false) {
      _gone();
      return;
    }
    if (_stands) return;
    _change?.removeStatusListener(_changed);
    _change = scope?.change == null ? null : scope!.clock;
    _change?.addStatusListener(_changed);
    if (_change?.isCompleted ?? true) _stand();
  }

  void _changed(AnimationStatus status) {
    if (status.isCompleted) _stand();
  }

  void _stand() {
    if (_stands) return;
    _stands = true;
    // The envelope is laid out where it stays from the next frame.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _card == null) return;
      final still = MediaQuery.disableAnimationsOf(context);
      if (_card!.place == null) {
        _opened = widget.now();
        widget.onOut();
        still ? _in.value = 0 : _in.reverse(from: 1);
      }
      setState(() {});
      _first = Timer(NightCardOver.firstMoment, () => _answers = true);
      if (MediaQuery.accessibleNavigationOf(context)) return;
      final left =
          _card!.face.readingTime(MediaQuery.textScalerOf(context)) -
          widget.now().difference(_opened);
      _read = Timer(left.isNegative ? Duration.zero : left, () {
        _due = true;
        if (_finger == null) _tuck();
      });
    });
    SchedulerBinding.instance.scheduleFrame();
  }

  void _tuck() {
    if (_card == null || !_stands || _in.status == AnimationStatus.forward) {
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _gone();
    } else {
      setState(() {});
      unawaited(_in.forward().then((_) => _gone()));
    }
  }

  /// Gone, in this frame or the next when the tree is being built.
  void _gone() {
    if (_done) return;
    _done = true;
    _read?.cancel();
    _first?.cancel();
    void close() {
      if (!mounted) return;
      if (_portal.isShowing) _portal.hide();
      widget.onIn();
    }

    SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks
        ? SchedulerBinding.instance.addPostFrameCallback((_) => close())
        : close();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _own != null) _gone();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _change?.removeStatusListener(_changed);
    _read?.cancel();
    _first?.cancel();
    _in.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent event) {
    if (_answers) _finger ??= event.pointer;
  }

  void _up(PointerEvent event) {
    if (event.pointer != _finger) return;
    _finger = null;
    if (event is PointerUpEvent || _due) _tuck();
  }

  static Rect? _rectOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Widget _over(BuildContext context, OverlayChildLayoutInfo info) {
    final card = _card;
    if (card == null) return const SizedBox.shrink();
    final note = _rectOf(widget.note);
    final low = widget.low();
    final place = card.place;
    // One still to come waits for the envelope to stand.
    if (place == null && (!_stands || note == null)) {
      return const SizedBox.shrink();
    }
    final screen = info.overlaySize;
    final width = place?.width ?? HeldFace.widthFor(screen.width);
    final room = _rectOf(widget.room);
    final top = (room?.top ?? 0) + Space.lg;
    final bottom = (note?.top ?? screen.height) - Space.md;
    final face = Listener(
      onPointerDown: _down,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: Stack(
        children: [
          GroundScope(
            ground: GroundKind.night,
            child: DressScope(
              dress: Dress.paper,
              child: HeldFace(content: card.face, page: 0),
            ),
          ),
          Positioned.fill(
            child: UntilTouched(
              child: Semantics(
                button: true,
                label: RoleSheetCopy.close,
                onTap: _tuck,
                child: const SizedBox.expand(
                  child: ColoredBox(color: Color(0x00000000)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return ClipRect(
      clipper: _Mouth(_in, note: note, low: low),
      child: Flow(
        clipBehavior: Clip.none,
        delegate: _Way(
          _in,
          width: width,
          place: place,
          within: Rect.fromLTRB(0, top, screen.width, math.max(top, bottom)),
          note: note,
          low: low,
        ),
        children: [face],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => BackHandler(
    open: _card != null && _stands,
    onBack: _tuck,
    child: OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: _over,
      child: widget.child,
    ),
  );
}

/// The card where the board had it, or in the middle of the talk's board
/// ([within]); and its way in: shrunk to the envelope's mouth, then through.
class _Way extends FlowDelegate {
  _Way(
    this.run, {
    required this.width,
    required this.place,
    required this.within,
    required this.note,
    required this.low,
  }) : super(repaint: run);

  final Animation<double> run;
  final double width;
  final Rect? place;
  final Rect within;
  final Rect? note;
  final bool low;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: place?.height ?? within.height,
      );

  @override
  void paintChildren(FlowPaintingContext context) {
    final size = context.getChildSize(0)!;
    final from =
        place?.topLeft ??
        within.center - Offset(size.width / 2, size.height / 2);
    final note = this.note;
    final t = run.value;
    if (note == null || t == 0) {
      context.paintChild(
        0,
        transform: Matrix4.translationValues(from.dx, from.dy, 0),
      );
      return;
    }
    if (t == 1) return;
    final shrunk = Motion.curve.transform(
      (t / NightCardOver._shrinks).clamp(0, 1),
    );
    final through = Curves.easeIn.transform(
      ((t - NightCardOver._shrinks) / (1 - NightCardOver._shrinks)).clamp(0, 1),
    );
    final least = low
        ? note.height * NightCardOver._share / size.height
        : note.width * NightCardOver._share / size.width;
    final small = size * least;
    // Before the mouth, then all of it past the mouth.
    final mouth = low
        ? Offset(
            note.left - small.width * (1 - through),
            note.center.dy - small.height / 2,
          )
        : Offset(
            note.center.dx - small.width / 2,
            note.top - small.height * (1 - through),
          );
    final at = Offset.lerp(from, mouth, shrunk)!;
    final scale = 1 - (1 - least) * shrunk;
    context.paintChild(
      0,
      transform: Matrix4.translationValues(at.dx, at.dy, 0)
        ..scaleByDouble(scale, scale, 1, 1),
    );
  }

  @override
  bool shouldRelayout(_Way old) =>
      old.width != width || old.place != place || old.within != within;

  @override
  bool shouldRepaint(_Way old) =>
      shouldRelayout(old) || old.note != note || old.low != low;
}

/// Nothing of the card is drawn past the envelope's mouth once it goes
/// through: it is behind the front paper.
class _Mouth extends CustomClipper<Rect> {
  _Mouth(this.run, {required this.note, required this.low})
    : super(reclip: run);

  final Animation<double> run;
  final Rect? note;
  final bool low;

  @override
  Rect getClip(Size size) {
    final note = this.note;
    if (note == null || run.value < NightCardOver._shrinks) {
      return Offset.zero & size;
    }
    return low
        ? Rect.fromLTRB(0, 0, note.left, size.height)
        : Rect.fromLTRB(0, 0, size.width, note.top);
  }

  @override
  bool shouldReclip(_Mouth old) => old.note != note || old.low != low;
}
