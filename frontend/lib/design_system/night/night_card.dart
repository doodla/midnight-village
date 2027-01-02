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
import '../primitives/face_up.dart';
import '../primitives/sealed_note.dart';
import '../primitives/until_touched.dart';
import '../skin/dress.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import 'night_card_link.dart';
import 'night_card_opens.dart';
import 'night_frame.dart';

/// What a phone's own night action told it, still to be read as the talk
/// begins: the [face], [place] where the night board had it open (null: it was
/// still to come), and since when ([opened]).
@immutable
class NightCard {
  const NightCard({
    required this.face,
    this.place,
    this.opened,
    this.waits = false,
    this.finger,
    this.onHold = false,
    this.own,
  });

  final FaceContent face;
  final Rect? place;
  final DateTime? opened;

  /// News nobody pressed anything for (the Insomniac's look): it lies there
  /// until the first touch anywhere.
  final bool waits;

  /// The finger that was on the own card as the talk came
  /// ([NightCardLink.finger]): the card stays under it until it lifts.
  final NightFinger? finger;

  /// Shut as the talk came: it opens as [finger]'s hold is reached, or never.
  final bool onHold;

  /// The player opened it, from here ([NightCardLink.own]): every touch on it
  /// is meant for it, and an early one here too. Null: it opened by itself.
  final Rect? own;
}

/// [card] over the talk, until it is in My night's envelope ([note]).
///
/// A card already open stays in place above [foot]. New results open in the
/// centre as dawn begins; a card whose hold began on the board opens there
/// too, out of the finger still down. Once the talk stands and the reading
/// time has passed, the card tucks itself away. A [NightCard.waits] card stays
/// for the first touch. Lifting on the card or going Back sends it in.
/// A finger resting on it keeps it, and so does a screen reader. A tap that
/// comes down before the talk has stood for [firstMoment] was meant for the
/// screen before and does not put it away, unless the player had opened the
/// card ([NightCard.own]). Everything beside it takes its own touches all the
/// while. While it goes ([goesIn]) the place it lay on takes the touch still
/// meant for it.
///
/// [onIn] closes the flap after the card slides in. Reduced motion and
/// opening the report skip the slide. Covering or leaving the screen or
/// switching apps hides it immediately. Only a waiting card returns.
class NightCardOver extends StatefulWidget {
  const NightCardOver({
    super.key,
    required this.card,
    this.calls = 0,
    this.reading = false,
    required this.now,
    required this.note,
    required this.room,
    required this.foot,
    required this.onOut,
    required this.onIn,
    required this.child,
  });

  /// Null: none, [child] alone.
  final NightCard? card;
  final DateTime Function() now;

  /// One more: the card is called in, as by a touch on it.
  final int calls;

  /// The envelope was held open. Give its report the board at once.
  final bool reading;

  /// The envelope ([SealedNote]).
  final GlobalKey note;

  /// The board, which a card still to come stays inside.
  final GlobalKey room;

  /// The talk's button, which no card lies on.
  final GlobalKey foot;

  /// The card is out of the envelope, or on its way.
  final VoidCallback onOut;

  /// It is in.
  final VoidCallback onIn;
  final Widget child;

  static const firstMoment = Motion.reveal;

  /// Into the envelope: shrunk to its mouth, then down behind its paper.
  static const goesIn = Duration(milliseconds: 350);
  static const _shrinks = 0.55;

  /// Of the envelope's width, what the card shrinks to.
  static const _share = 0.82;

  @override
  State<NightCardOver> createState() => _NightCardOverState();
}

class _NightCardOverState extends State<NightCardOver>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _portal = OverlayPortalController();
  final _face = GlobalKey();

  /// How far in the envelope it is: 0 lies open, 1 gone.
  late final _in = AnimationController(
    vsync: this,
    duration: NightCardOver.goesIn,
  );
  Timer? _read;
  Timer? _first;
  Timer? _went;

  /// Where it lay as it began to go.
  Rect? _lay;
  Animation<double>? _change;
  FacesUpNow? _ups;

  /// The talk stands: the change to it has ended.
  var _stands = false;

  /// Touches mean this card now ([NightCardOver.firstMoment]).
  var _answers = false;

  /// [_finger] came down before that, on a card that opened by itself: it
  /// keeps the card, and its lift puts away only a card already read.
  var _early = false;
  int? _finger;

  /// [NightCard.finger] is still down.
  var _held = false;
  var _due = false;
  var _done = false;
  late DateTime _opened;

  /// The screen the card lay on as the talk came.
  Size? _screen;

  /// The one it was built with: a card is over the talk once.
  late final NightCard? _own = widget.card;

  /// The app is not in front: a card that waits is hidden, and back with it.
  var _away = false;

  /// The fingers that came down beside a card that waits, once it answers.
  final _besides = <int>{};

  HoldToCome? _toCome;
  NightCard? get _card => _done || _toCome != null ? null : _own;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final card = _own;
    if (card == null) return;
    card.onHold ? _toCome = HoldToCome(card.finger!, _holds) : _opens(card);
  }

  void _holds(bool reached) {
    _toCome = null;
    _done = !reached || _leaves;
    if (_done) return;
    setState(() => _opens(_own!));
    _own!.finger!.opened();
    _follows();
  }

  void _opens(NightCard card) {
    _opened = card.opened ?? widget.now();
    _portal.show();
    _held = card.finger?.value != null;
    if (_held) card.finger!.addListener(_letGo);
    if (card.place != null) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && _card != null) widget.onOut();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_card == null) return;
    _leaves ? _gone() : _follows();
  }

  /// Another route covers it, or the screen goes.
  bool get _leaves =>
      (ChangeScope.maybeOf(context)?.leaving ?? false) ||
      ModalRoute.of(context)?.isCurrent == false;

  void _follows() {
    // One still to come lies clear of the foot, and the cog there answers.
    if (_card!.place != null) _ups = FacesUp.of(context)?..tell(this, up: true);
    if (_stands) return;
    final scope = ChangeScope.maybeOf(context);
    _change?.removeStatusListener(_changed);
    _change = scope?.change == null ? null : scope!.clock;
    _change?.addStatusListener(_changed);
    if (_change?.isCompleted ?? true) _stand();
  }

  @override
  void didUpdateWidget(NightCardOver old) {
    super.didUpdateWidget(old);
    if (_card == null || _finger != null || _held) return;
    if (widget.reading && !old.reading) {
      _lay ??= rectOf(_face);
      return _gone(guards: true);
    }
    if (widget.calls != old.calls) _tuck();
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
      setState(() {});
      _first = Timer(NightCardOver.firstMoment, () => _answers = true);
      if (_card!.waits || MediaQuery.accessibleNavigationOf(context)) return;
      final left =
          _card!.face.readingTime(MediaQuery.textScalerOf(context)) -
          widget.now().difference(_opened);
      _read = Timer(left.isNegative ? Duration.zero : left, () {
        _due = true;
        if (_finger == null && !_held) _tuck();
      });
    });
    SchedulerBinding.instance.scheduleFrame();
  }

  void _tuck() {
    if (_card == null || !_stands || _in.status == AnimationStatus.forward) {
      return;
    }
    _lay = rectOf(_face);
    setState(() {});
    MediaQuery.disableAnimationsOf(context)
        ? _gone(guards: true)
        : unawaited(_in.forward().then((_) => _gone()));
  }

  /// Gone, in this frame or the next. [guards]: its place takes touches longer.
  void _gone({bool guards = false}) {
    if (_done) return;
    _done = true;
    if (_toCome case final toCome?) return toCome.cancel();
    _read?.cancel();
    _first?.cancel();
    void hide() {
      if (mounted && _portal.isShowing) _portal.hide();
    }

    void close() {
      if (!mounted) return;
      guards ? _went = Timer(NightCardOver.goesIn, hide) : hide();
      _ups?.tell(this, up: false);
      widget.onIn();
    }

    SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks
        ? SchedulerBinding.instance.addPostFrameCallback((_) => close())
        : close();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final away = state != AppLifecycleState.resumed;
    if (_card?.waits ?? false) return setState(() => _away = away);
    if (away && _own != null) _gone();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ups?.tell(this, up: false);
    _toCome?.cancel();
    _own?.finger?.removeListener(_letGo);
    _change?.removeStatusListener(_changed);
    _read?.cancel();
    _first?.cancel();
    _went?.cancel();
    _in.dispose();
    super.dispose();
  }

  /// The night's finger lifted: a hold covers at once, a tap is read.
  void _letGo() {
    if (!_held || _own!.finger!.value != null) return;
    _held = false;
    if (_finger != null || !(_own.finger!.putAway || _due)) return;
    _stands ? _tuck() : _gone();
  }

  void _down(PointerDownEvent event) {
    if (_finger != null) return;
    _finger = event.pointer;
    _early = !_answers && _own!.own == null;
  }

  void _up(PointerEvent event) {
    if (event.pointer != _finger) return;
    _finger = null;
    if (!(event is PointerUpEvent && !_early || _due)) return;
    _stands ? _tuck() : _gone();
  }

  /// The envelope reaches over where "You" lay: a touch there is its own.
  void _downBeside(PointerDownEvent event) {
    bool on(Rect? place) => place?.contains(event.position) ?? false;
    if (!_answers && on(_card?.own) && !on(rectOf(widget.note))) _down(event);
    if (!_answers || _away || _card?.waits != true) return;
    _besides.add(event.pointer);
  }

  /// A finger lifted beside a card that waits: the touch does its own thing
  /// first (Ready is Ready, the envelope calls the card in), then the card
  /// goes.
  void _beside(PointerUpEvent event) {
    _up(event);
    if (!_besides.remove(event.pointer) || _finger != null) return;
    scheduleMicrotask(() {
      if (mounted) _tuck();
    });
  }

  Widget _over(BuildContext context, BoxConstraints constraints) => Stack(
    children: [
      Positioned.fill(child: _open(context, constraints.biggest)),
      if (_lay case final lay?)
        Positioned.fromRect(
          rect: lay,
          child: const AbsorbPointer(child: SizedBox.expand()),
        ),
    ],
  );

  Widget _open(BuildContext context, Size screen) {
    final card = _card;
    if (card == null || _away) return const SizedBox.shrink();
    final note = rectOf(widget.note);
    // Where the board had it, while the screen is the one it was there on: a
    // phone turned since shows it as one that came out of the envelope.
    _screen ??= screen;
    final was = card.place;
    final place =
        was != null &&
            screen.width == _screen!.width &&
            was.bottom <= screen.height
        ? was
        : null;
    final width = place?.width ?? HeldFace.widthFor(screen.width);
    final room = rectOf(widget.room);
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
              // Carried over from the board, its words stay as large as they
              // were there.
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: place == null
                    ? HeldFace.maxTextScale
                    : NightFrame.labelScale,
                child: HeldFace(
                  content: card.face,
                  page: 0,
                  announce: MediaQuery.accessibleNavigationOf(context),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: UntilTouched(
              here: true,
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
    // Opening and tucking move one picture of the face.
    final picture = RepaintBoundary(child: face);
    final within = Rect.fromLTRB(0, top, screen.width, math.max(top, bottom));
    // Taller than the talk's board (large text on a small phone): once the
    // talk stands it draws in to it, clear of the button.
    final tall = place == null
        ? within.height
        : _stands
        ? math.min(
            place.height,
            [
                  ?room?.bottom,
                  ?rectOf(widget.foot)?.top,
                ].fold(place.bottom, math.min) -
                place.top,
          )
        : place.height;
    return ClipRect(
      clipper: _Mouth(_in, note: note),
      child: CustomSingleChildLayout(
        delegate: _Lies(width: width, place: place, within: within),
        child: AnimatedBuilder(
          animation: _in,
          builder: (context, child) => Transform(
            transform: _way(
              place?.topLeft ?? within.center,
              note,
              centred: place == null,
            ),
            child: child,
          ),
          child: KeyedSubtree(
            key: _face,
            child: was == null
                ? CardOpens(
                    from: (card.finger?.at ?? within.center) - within.center,
                    duration: Motion.within(context, Motion.reveal),
                    child: picture,
                  )
                : TweenAnimationBuilder(
                    tween: Tween(end: tall),
                    duration: Motion.within(context, Motion.reveal),
                    curve: Motion.curve,
                    builder: (context, tall, child) => ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: tall),
                      child: child,
                    ),
                    child: picture,
                  ),
          ),
        ),
      ),
    );
  }

  /// From where it lies ([from]: its corner, or its middle when [centred]) to
  /// where it is now: shrunk to the envelope's mouth, then through. Moved in
  /// the paint alone.
  Matrix4 _way(Offset from, Rect? note, {required bool centred}) {
    final t = _in.value;
    if (t == 0) return Matrix4.identity();
    final size = rectOf(_face, whole: true)?.size;
    if (t == 1 || note == null || size == null) return Matrix4.zero();
    final lies = centred ? from - size.center(Offset.zero) : from;
    final shrunk = Motion.curve.transform(
      (t / NightCardOver._shrinks).clamp(0, 1),
    );
    final through = Curves.easeIn.transform(
      ((t - NightCardOver._shrinks) / (1 - NightCardOver._shrinks)).clamp(0, 1),
    );
    final least = note.width * NightCardOver._share / size.width;
    final small = size * least;
    // Before the mouth, then all of it past the mouth.
    final mouth = Offset(
      note.center.dx - small.width / 2,
      note.top - small.height * (1 - through),
    );
    final moved = (mouth - lies) * shrunk;
    final scale = 1 - (1 - least) * shrunk;
    return Matrix4.translationValues(moved.dx, moved.dy, 0)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  @override
  Widget build(BuildContext context) => _own == null
      ? widget.child
      : BackHandler(
          open: _card != null && _stands,
          onBack: _tuck,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Listener(
                onPointerDown: _downBeside,
                onPointerUp: _beside,
                onPointerCancel: (event) {
                  _besides.remove(event.pointer);
                  _up(event);
                },
                child: widget.child,
              ),
              // Beside the screen, not round it: a new layout of the card is
              // none of the screen's.
              Positioned(
                left: 0,
                top: 0,
                width: 0,
                height: 0,
                child: OverlayPortal(
                  controller: _portal,
                  // Only the overlay's size matters here. Tracking the
                  // portal's transform would force a layout every frame.
                  overlayChildBuilder: (context) =>
                      RepaintBoundary(child: LayoutBuilder(builder: _over)),
                  child: const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        );
}

/// The card where the board had it, or in the middle of the talk's board
/// ([within]).
class _Lies extends SingleChildLayoutDelegate {
  _Lies({required this.width, required this.place, required this.within});

  final double width;
  final Rect? place;
  final Rect within;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: place?.height ?? within.height,
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      place?.topLeft ?? within.center - childSize.center(Offset.zero);

  @override
  bool shouldRelayout(_Lies old) =>
      old.width != width || old.place != place || old.within != within;
}

/// Nothing of the card is drawn past the envelope's mouth once it goes
/// through: it is behind the front paper.
class _Mouth extends CustomClipper<Rect> {
  _Mouth(this.run, {required this.note}) : super(reclip: run);

  final Animation<double> run;
  final Rect? note;

  @override
  Rect getClip(Size size) {
    final note = this.note;
    if (note == null || run.value < NightCardOver._shrinks) {
      return Offset.zero & size;
    }
    return Rect.fromLTRB(0, 0, size.width, note.top);
  }

  @override
  bool shouldReclip(_Mouth old) => old.note != note;
}
