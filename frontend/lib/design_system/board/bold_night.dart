import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../copy/copy.dart';
import '../faces/face_content.dart';
import '../faces/reading_time.dart';
import '../night/choose_prompt.dart';
import '../night/night_board.dart' show BoardKeep;
import '../night/night_pick.dart';
import '../primitives/clock_banner.dart';
import '../primitives/hold_to_reveal.dart';
import '../skin/card_back_scope.dart';
import '../skin/dress.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import '../skin/skin.dart';
import '../skin/werewolf_portrait.dart';
import '../teach/learned_store.dart';
import 'board_card.dart';
import 'board_ground.dart';
import 'board_hour.dart';
import 'board_places.dart';
import 'ready_pictures.dart';

/// The night on the painted village board: every friend's card and name on the
/// cloth, the three center cards between them and the viewer's own card below.
/// It takes what `NightBoard` takes, and stands in its place where `boldBoard`
/// is on.
///
/// - The board comes up at dusk, whole, once every picture of it is unpacked;
///   then the night comes over it ([BoardGround]).
/// - The viewer's own card ("You") comes up into the hand and turns its face to
///   them while it is held; a tap opens it for as long as its words take to
///   read, then it goes back by itself. A result or a role that has just come
///   ([told], [became]) opens it until the next touch.
/// - Choosing is not here yet: a tap on another card reaches [_tapped] and
///   changes nothing.
///
/// Hidden information: nothing about the covered board depends on the role. The
/// face is a picture in the phone's memory from the start and is drawn only
/// while the card is open.
class BoldNight extends ConsumerStatefulWidget {
  const BoldNight({
    super.key,
    required this.seats,
    required this.selfId,
    required this.prompt,
    required this.face,
    this.told = false,
    this.became = false,
    this.took,
    required this.countdown,
    required this.onChoose,
    this.choose = ChooseState.none,
    this.onKeep,
    this.hour,
    this.onStill,
  });

  /// As `NightBoard`'s.
  final List<NightSeat> seats;
  final int selfId;
  final ChoosePrompt prompt;
  final FaceContent face;
  final bool told;
  final bool became;
  final Set<NightPick>? took;
  final Countdown? countdown;
  final Future<ChooseAnswer> Function(String stage, List<NightPick> picks)
  onChoose;
  final ChooseState choose;
  final ValueChanged<BoardKeep>? onKeep;

  /// Holds the board at an hour (a test, a picture); null: dusk, then night.
  final BoardHour? hour;

  /// Told when the board is up, and each time the light has changed and
  /// everything on it stands still.
  final VoidCallback? onStill;

  /// Where the viewer's own card is taken hold of.
  static const ownKey = ValueKey('bold-night-own');

  @override
  ConsumerState<BoldNight> createState() => _BoldNightState();
}

class _BoldNightState extends ConsumerState<BoldNight>
    with SingleTickerProviderStateMixin {
  late final _open = AnimationController(vsync: this, duration: HandCard.way);

  ReadyPictures? _pictures;
  PictureOrder? _order;

  /// The ground's first pictures are in.
  var _grounded = false;

  /// Every picture has been drawn once, unseen, since it was made.
  var _warm = false;

  /// Why the own card is open: a finger or a key on it, a tap, a result.
  var _held = false;
  var _tappedOpen = false;
  var _opened = false;
  Timer? _reading;

  /// The finger that is down put an open result away.
  var _putAway = false;
  var _keep = BoardKeep.nothing;

  bool get _up => _grounded && _pictures != null;

  BoardHour get _hour =>
      widget.hour ?? (_up && _warm ? BoardHour.night : BoardHour.dusk);

  /// Everyone, the viewer last, as the board's places are listed.
  late List<NightSeat> _friends = _inPlaces();

  List<NightSeat> _inPlaces() => [
    for (final seat in widget.seats)
      if (seat.id != widget.selfId) seat,
    ...widget.seats.where((seat) => seat.id == widget.selfId),
  ];

  @override
  void didUpdateWidget(BoldNight old) {
    super.didUpdateWidget(old);
    _friends = _inPlaces();
    if (old.prompt.stage != widget.prompt.stage) _opened = false;
    if ((widget.told && !old.told) || (widget.became && !old.became)) {
      _opened = true;
    }
    _turnCard();
  }

  @override
  void dispose() {
    _reading?.cancel();
    _open.dispose();
    _pictures?.dispose();
    super.dispose();
  }

  bool get _wanted => _held || _tappedOpen || _opened;

  void _turnCard() {
    _tellKeep();
    final to = _wanted ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _open.value = to;
    } else if (_wanted) {
      unawaited(_open.forward());
    } else {
      unawaited(_open.reverse());
    }
  }

  void _tellKeep() {
    final keep = _opened || _putAway ? BoardKeep.open : BoardKeep.nothing;
    if (keep == _keep) return;
    _keep = keep;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && _keep == keep) widget.onKeep?.call(keep);
    });
  }

  void _holds(bool held) {
    setState(() {
      _held = held;
      if (held) _putBack();
    });
    _turnCard();
  }

  void _putBack() {
    _reading?.cancel();
    _tappedOpen = false;
    _opened = false;
  }

  /// A tap on the own card: open to read, or away again.
  void _look() {
    if (_putAway) return;
    final open = _wanted;
    setState(() {
      _putBack();
      _tappedOpen = !open;
    });
    _turnCard();
    if (open) return;
    _reading = Timer(
      HandCard.way + widget.face.readingTime(MediaQuery.textScalerOf(context)),
      () {
        if (!mounted) return;
        setState(() => _tappedOpen = false);
        _turnCard();
      },
    );
  }

  /// A tap on another card. Which cards a turn may take is `PickRule`'s.
  void _tapped(NightPick pick) {}

  BoardPlaces _placesFor(Size size, Skin skin) => BoardPlaces(
    size: size,
    friends: _friends.length,
    textScale: MediaQuery.textScalerOf(context).scale(1),
    longestName: longestName([for (final seat in _friends) seat.name], skin),
  );

  (Size, List<NightSeat>, double, Skin)? _placedFor;
  late BoardPlaces _places;

  BoardPlaces _placed(Size size) {
    final skin = context.skin;
    final from = (
      size,
      _friends,
      MediaQuery.textScalerOf(context).scale(1),
      skin,
    );
    if (_placedFor != from) {
      _placedFor = from;
      _places = _placesFor(size, skin);
    }
    return _places;
  }

  void _drawFor(BoardPlaces places) {
    final skin = context.skin;
    final order = PictureOrder(
      places: places,
      scale: math.min(
        MediaQuery.devicePixelRatioOf(context),
        PictureOrder.sharpest,
      ),
      back: context.cardBack,
      names: [
        for (final seat in _friends)
          seat.id == widget.selfId ? NightCopy.you : seat.name,
      ],
      tokens: [
        for (final seat in _friends)
          if (seat.token case final token?) skin.art.token(token) else null,
      ],
      skin: skin,
      face: widget.face,
      portrait: switch (widget.face.pages.first.portrait) {
        RoleFacePortrait(:final role) => context.roleArt(role),
        MoonFacePortrait() => skin.art.sleepingVillage,
      },
    );
    if (order == _order) return;
    _order = order;
    unawaited(_draw(order, createLocalImageConfiguration(context)));
  }

  Future<void> _draw(PictureOrder order, ImageConfiguration reads) async {
    final drawn = await ReadyPictures.draw(
      order,
      reads,
      stop: () => !mounted || _order != order,
    );
    if (drawn == null) return;
    final old = _pictures;
    setState(() {
      _pictures = drawn;
      _warm = false;
    });
    _warmed();
    await WidgetsBinding.instance.endOfFrame;
    old?.dispose();
  }

  /// The frame that is about to be drawn takes every picture in.
  void _warmed() {
    if (!_up) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _warm = true);
      if (widget.hour != null) widget.onStill?.call();
    });
  }

  @override
  Widget build(BuildContext context) {
    return GroundScope(
      ground: GroundKind.night,
      child: DressScope(
        dress: Dress.paper,
        child: Listener(
          onPointerDown: (_) => _touched(),
          onPointerUp: (_) => _lifted(),
          onPointerCancel: (_) => _lifted(),
          child: ColoredBox(
            color: const Color(0xFF14172F),
            child: LayoutBuilder(
              builder: (context, room) {
                final places = _placed(room.biggest);
                _drawFor(places);
                return Offstage(
                  offstage: !_up,
                  child: _board(context, places, _pictures),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// A finger anywhere puts a card that opened by itself away; the board keeps
  /// until it lifts, so the dawn does not come under it.
  void _touched() {
    _putAway = _opened;
    if (!_opened) return;
    setState(_putBack);
    _turnCard();
  }

  void _lifted() {
    if (!_putAway) return;
    // The tap this finger makes is decided first.
    scheduleMicrotask(() {
      _putAway = false;
      if (mounted) _tellKeep();
    });
  }

  Widget _board(
    BuildContext context,
    BoardPlaces places,
    ReadyPictures? pictures,
  ) => Stack(
    clipBehavior: Clip.none,
    children: [
      BoardGround(
        places: places,
        hour: _hour,
        onReady: () {
          setState(() => _grounded = true);
          _warmed();
        },
        onStill: widget.onStill,
      ),
      if (pictures != null) ...[
        if (!_warm)
          for (final picture in pictures.all)
            Positioned(
              left: 0,
              top: 0,
              child: ReadyImage(
                picture,
                width: 1,
                opacity: const AlwaysStoppedAnimation(BoardLight.unseen),
              ),
            ),
        ..._others(places, pictures),
        ..._own(places, pictures),
      ],
      Positioned(
        left: 0,
        right: 0,
        top: MediaQuery.paddingOf(context).top,
        child: ClockBanner(
          title: widget.prompt.kind.title,
          countdown: widget.countdown,
        ),
      ),
      if (widget.prompt.sleeps) _nothingToDo(context, places),
    ],
  );

  Widget _nothingToDo(BuildContext context, BoardPlaces places) => Positioned(
    left: 0,
    right: 0,
    top: places.size.height - places.foot,
    height: places.foot,
    child: Center(
      child: Text(
        NightCopy.nothingToDo,
        textAlign: TextAlign.center,
        style: context.skin.typography.bodyStrong.copyWith(
          color: context.ground.text,
        ),
      ),
    ),
  );

  /// The other friends and the center: they hang still.
  Iterable<Widget> _others(BoardPlaces places, ReadyPictures pictures) sync* {
    final last = _friends.length - 1;
    Widget still(Rect at, double tilt, Widget child) => Positioned.fromRect(
      rect: at,
      child: Transform.rotate(
        angle: tilt,
        child: RepaintBoundary(child: child),
      ),
    );
    for (var i = 0; i < 3; i++) {
      yield still(
        places.centerAt(i),
        BoardPlaces.centerTilt(i),
        ReadyImage(pictures.back, width: places.centerAt(i).width),
      );
    }
    for (var i = 0; i < last; i++) {
      yield still(
        places.cardAt(i),
        BoardPlaces.tilt(i),
        ReadyImage(pictures.back),
      );
    }
    for (var i = 0; i < last; i++) {
      yield _sign(places, pictures, i);
    }
    for (var i = 0; i < 3; i++) {
      yield _touch(places.touchCenter(i), centerName(i), CenterPick(i));
    }
    for (var i = 0; i < last; i++) {
      final friend = _friends[i];
      yield _touch(places.touchAt(i), friend.name, PlayerPick(friend.id));
    }
  }

  Widget _sign(BoardPlaces places, ReadyPictures pictures, int friend) {
    final sign = pictures.signs[friend];
    final name = sign.size.width - places.signWidth(0);
    return Positioned.fromRect(
      rect: places.signAt(friend, name),
      child: RepaintBoundary(child: ReadyImage(sign)),
    );
  }

  Widget _touch(Rect at, String name, NightPick pick) => Positioned.fromRect(
    rect: at,
    child: Semantics(
      container: true,
      label: name,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: () => _tapped(pick),
      ),
    ),
  );

  Iterable<Widget> _own(BoardPlaces places, ReadyPictures pictures) sync* {
    final own = _friends.length - 1;
    yield _sign(places, pictures, own);
    yield Positioned.fill(
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: HandCard(
            open: _open,
            back: pictures.ownBack,
            face: pictures.ownFace,
            rest: places.cardAt(own),
            hand: places.hand,
            tilt: 0,
          ),
        ),
      ),
    );
    yield Positioned.fromRect(
      rect: places.touchAt(own),
      child: HoldToReveal(
        key: BoldNight.ownKey,
        away: true,
        target: NightCopy.you,
        face: widget.face,
        onRevealChanged: _holds,
        onRevealed: () =>
            unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.hold)),
        cover: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: _look,
          child: _Aloud(shown: _held, content: widget.face),
        ),
      ),
    );
  }
}

/// Reads the open face aloud to someone who opened it with a screen reader, a
/// switch or the keyboard. A finger's hold says nothing at the table.
class _Aloud extends StatelessWidget {
  const _Aloud({required this.shown, required this.content});

  final bool shown;
  final FaceContent content;

  @override
  Widget build(BuildContext context) => !shown || HoldPress.of(context)
      ? const SizedBox.expand()
      : Semantics(
          container: true,
          liveRegion: true,
          label: content.pages.map((page) => page.spoken).join(' '),
          child: const SizedBox.expand(),
        );
}
