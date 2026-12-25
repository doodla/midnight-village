import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../copy/copy.dart';
import '../faces/face_content.dart';
import '../faces/reading_time.dart';
import '../night/choose_prompt.dart';
import '../night/night_board.dart' show BoardKeep;
import '../night/night_pick.dart';
import '../primitives/countdown.dart';
import '../primitives/hold_to_reveal.dart';
import '../skin/card_back_scope.dart';
import '../skin/dress.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import '../skin/werewolf_portrait.dart';
import '../teach/learned_store.dart';
import 'board_card.dart';
import 'board_ground.dart';
import 'board_hour.dart';
import 'board_pictures.dart';
import 'board_places.dart';
import 'board_sign.dart';
import 'board_words.dart';
import 'frame_shown.dart';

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
/// Hidden information: nothing anyone can see of the covered board depends on
/// the role. The face (its words, its name) is in the tree only while the card
/// is open or on its way; its picture alone is taken in ahead ([TakenIn]),
/// without a word, under the card's own back.
class BoldNight extends ConsumerStatefulWidget {
  const BoldNight({
    super.key,
    required this.seats,
    required this.selfId,
    required ChoosePrompt this.prompt,
    required FaceContent this.face,
    this.told = false,
    this.became = false,
    this.took,
    required this.countdown,
    required Future<ChooseAnswer> Function(String stage, List<NightPick> picks)
    this.onChoose,
    this.choose = ChooseState.none,
    this.onKeep,
    this.hour,
    this.onStill,
  }) : failing = false,
       onRetry = null;

  /// The board before the night is known (its `/me/` on the way, or no window
  /// open): the same board at dusk, its title, no cards on it. What comes lands
  /// on it: the ground stays, the cards hang there, the night falls. While the
  /// read is [failing] a scrap on the cloth tries again.
  const BoldNight.waiting({
    super.key,
    this.countdown,
    this.failing = false,
    this.onRetry,
  }) : seats = const [],
       selfId = null,
       prompt = null,
       face = null,
       told = false,
       became = false,
       took = null,
       onChoose = null,
       choose = ChooseState.none,
       onKeep = null,
       hour = null,
       onStill = null;

  final bool failing;
  final VoidCallback? onRetry;

  /// As `NightBoard`'s; [prompt] and [face] are null while it waits.
  final List<NightSeat> seats;
  final int? selfId;
  final ChoosePrompt? prompt;
  final FaceContent? face;
  final bool told;
  final bool became;
  final Set<NightPick>? took;
  final Countdown? countdown;
  final Future<ChooseAnswer> Function(String stage, List<NightPick> picks)?
  onChoose;
  final ChooseState choose;
  final ValueChanged<BoardKeep>? onKeep;

  /// Holds the board at an hour (a test, a picture); null: dusk, then night.
  final BoardHour? hour;

  /// Told each time the board is up, the light has changed and everything on
  /// it stands still ([BoardGround.onStill]).
  final VoidCallback? onStill;

  /// Where the viewer's own card is taken hold of.
  static const ownKey = ValueKey('bold-night-own');

  @override
  ConsumerState<BoldNight> createState() => _BoldNightState();
}

class _BoldNightState extends ConsumerState<BoldNight>
    with SingleTickerProviderStateMixin {
  late final _open = AnimationController(vsync: this, duration: HandCard.way)
    ..addStatusListener((status) {
      if (status.isDismissed && !_wanted) setState(() => _faced = false);
    });

  /// The own card's face is there: open, or on its way.
  var _faced = false;

  BoardPictures? _pictures;
  PictureOrder? _order;

  /// The ground's first pictures are in.
  var _grounded = false;

  /// The board has been drawn once since its pictures came.
  var _warm = false;

  /// The light stands still.
  var _still = false;

  /// Why the own card is open: a finger or a key on it, a tap, a result.
  var _held = false;
  var _tappedOpen = false;
  var _opened = false;
  Timer? _reading;

  /// The finger that is down put an open result away.
  var _putAway = false;
  var _keep = BoardKeep.nothing;

  bool get _waits => widget.prompt == null;
  bool get _up => _grounded && _pictures != null && !_waits;

  /// The board is there to be seen, and stays so.
  var _seen = false;

  BoardHour get _hour =>
      widget.hour ?? (_warm ? BoardHour.night : BoardHour.dusk);

  /// Everyone, the viewer last, as the board's places are listed.
  late List<NightSeat> _friends = _inPlaces();

  List<NightSeat> _inPlaces() => [
    for (final seat in widget.seats)
      if (seat.id != widget.selfId) seat,
    ...widget.seats.where((seat) => seat.id == widget.selfId),
  ];

  /// The app left for another, or the phone put away: so is the card.
  late final AppLifecycleListener _away;

  @override
  void initState() {
    super.initState();
    _away = AppLifecycleListener(
      onInactive: () {
        setState(_putBack);
        _turnCard();
      },
    );
  }

  @override
  void didUpdateWidget(BoldNight old) {
    super.didUpdateWidget(old);
    _friends = _inPlaces();
    if (_waits) return _holdNothing();
    if (!_warm) unawaited(_warmed());
    if (old.hour != widget.hour) _still = false;
    if (old.prompt case final before?) {
      if (before.stage != widget.prompt!.stage) _opened = false;
      if ((widget.told && !old.told) || (widget.became && !old.became)) {
        _opened = true;
      }
    }
    _turnCard();
  }

  @override
  void dispose() {
    _away.dispose();
    _reading?.cancel();
    _open.dispose();
    if (_pictures case final last?) unawaited(letGoWhenGone(last.dispose));
    super.dispose();
  }

  void _holdNothing() {
    _held = false;
    _putBack();
    _open.value = 0;
    _faced = false;
    _tellKeep();
  }

  bool get _wanted => _held || _tappedOpen || _opened;

  void _turnCard() {
    _tellKeep();
    final to = _wanted ? 1.0 : 0.0;
    if (_wanted && !_faced) setState(() => _faced = true);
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
    final face = widget.face;
    if (face == null) return;
    final open = _wanted;
    setState(() {
      _putBack();
      _tappedOpen = !open;
    });
    _turnCard();
    if (open) return;
    _reading = Timer(
      HandCard.way + face.readingTime(MediaQuery.textScalerOf(context)),
      () {
        if (!mounted) return;
        setState(() => _tappedOpen = false);
        _turnCard();
      },
    );
  }

  /// A tap on another card. Which cards a turn may take is `PickRule`'s.
  void _tapped(NightPick pick) {}

  (Size, List<NightSeat>, double, double, Skin)? _placedFor;
  late BoardPlaces _places;
  late List<BoardName> _names;

  /// The places and the names on them, worked out again only for another
  /// screen, table or text size.
  BoardPlaces _placed(Size size) {
    final skin = context.skin;
    final text = MediaQuery.textScalerOf(context).scale(1);
    final inset = MediaQuery.paddingOf(context).top;
    final from = (size, _friends, text, inset, skin);
    if (_placedFor != from) {
      _placedFor = from;
      final names = [
        for (final seat in _friends)
          seat.id == widget.selfId ? NightCopy.you : seat.name,
      ];
      final longest = BoardName.longest(names, skin);
      _places = BoardPlaces(
        size: size,
        friends: _waits ? 3 : _friends.length,
        textScale: text,
        inset: inset,
        longestName: longest.whole,
        longestLine: longest.line,
      );
      _names = [
        for (final name in names) BoardName.of(name, skin, _places.names),
      ];
    }
    return _places;
  }

  void _readFor(FaceContent face) {
    final art = context.skin.art;
    final order = PictureOrder(
      art: art,
      back: CardBackScope.of(context),
      tokens: [
        for (final seat in _friends)
          if (seat.token case final token?) art.token(token) else null,
      ],
      portrait: _portrait(face),
    );
    if (order == _order) return;
    _order = order;
    unawaited(_read(order, createLocalImageConfiguration(context)));
  }

  ArtImage _portrait(FaceContent face) => switch (face.pages.first.portrait) {
    RoleFacePortrait(:final role) => context.roleArt(role),
    MoonFacePortrait() => context.skin.art.sleepingVillage,
  };

  Future<void> _read(PictureOrder order, ImageConfiguration reads) async {
    final read = await BoardPictures.read(
      order,
      reads,
      stop: () => !mounted || _order != order,
    );
    if (read == null) return;
    final old = _pictures;
    setState(() => _pictures = read);
    unawaited(_warmed());
    if (old != null) await letGoWhenGone(old.dispose);
  }

  /// The night may begin once the cards of [_pictures] have been on the page.
  Future<void> _warmed() async {
    final pictures = _pictures;
    if (!_up) return;
    await frameShown();
    if (!mounted || _warm || !_up || pictures != _pictures) return;
    final hour = _hour;
    setState(() => _warm = true);
    if (_hour != hour) _still = false;
    if (_still) widget.onStill?.call();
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
                if (widget.face case final face?) _readFor(face);
                _seen = _seen || _up || _waits && _grounded;
                return Offstage(
                  offstage: !_seen,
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
    BoardPictures? pictures,
  ) => Stack(
    clipBehavior: Clip.none,
    children: [
      BoardGround(
        places: places,
        hour: _hour,
        onReady: () {
          setState(() => _grounded = true);
          unawaited(_warmed());
        },
        onStill: (hour) {
          _still = hour == _hour;
          if (_up && _warm && _still) widget.onStill?.call();
        },
      ),
      if (widget.face case final face? when pictures != null) ...[
        ..._others(places, pictures),
        ..._own(places, pictures, face),
      ],
      Positioned(
        left: 0,
        right: 0,
        top: MediaQuery.paddingOf(context).top,
        child: BoardTitle(
          places: places,
          title: widget.prompt?.kind.title ?? CommonCopy.nightTitle,
          countdown: widget.countdown,
        ),
      ),
      if (_waits)
        BoardComing(
          places: places,
          failing: widget.failing,
          onRetry: widget.onRetry,
        ),
      if (widget.prompt?.sleeps ?? false) BoardRests(places: places),
    ],
  );

  /// The other friends and the center: they hang still.
  Iterable<Widget> _others(BoardPlaces places, BoardPictures pictures) sync* {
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
        PieceImage(pictures.back, shape: PieceShape.card),
      );
    }
    for (var i = 0; i < last; i++) {
      yield still(
        places.cardAt(i),
        BoardPlaces.tilt(i),
        PieceImage(pictures.back, shape: PieceShape.card),
      );
    }
    yield Positioned.fromRect(
      rect: places.centerSign,
      child: RepaintBoundary(
        child: CenterSign(places: places, papers: pictures.signs),
      ),
    );
    for (var i = 0; i < last; i++) {
      yield Positioned.fromRect(
        rect: _signAt(places, i),
        child: _sign(places, pictures, i),
      );
    }
    for (var i = 0; i < 3; i++) {
      yield _touch(places.touchCenter(i), centerName(i), CenterPick(i));
    }
    for (var i = 0; i < last; i++) {
      final friend = _friends[i];
      yield _touch(places.touchAt(i), friend.name, PlayerPick(friend.id));
    }
  }

  Rect _signAt(BoardPlaces places, int friend) =>
      places.signAt(friend, _names[friend].width);

  Widget _sign(BoardPlaces places, BoardPictures pictures, int friend) {
    final name = _names[friend];
    final at = _signAt(places, friend);
    final own = friend == _friends.length - 1;
    final shape = own
        ? PieceShape.signs.first
        : PieceShape.nearest(PieceShape.signs, at.size);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: BoardSign(
          name: name,
          paper: own
              ? pictures.own
              : pictures.signs[PieceShape.signs.indexOf(shape)],
          shape: shape,
          token: pictures.tokens[friend],
        ),
      ),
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

  Iterable<Widget> _own(
    BoardPlaces places,
    BoardPictures pictures,
    FaceContent face,
  ) sync* {
    final own = _friends.length - 1;
    yield Positioned.fromRect(
      rect: Rect.fromCenter(center: places.friends[own], width: 1, height: 1),
      child: TakenIn([pictures.front, pictures.portrait]),
    );
    yield Positioned.fill(
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: HandCard(
            open: _open,
            back: PieceImage(pictures.back, shape: PieceShape.card),
            face: _faced
                ? CardFront(
                    content: face,
                    paper: pictures.front,
                    shape: PieceShape.card,
                    portrait: pictures.portrait,
                    focus: _portrait(face).focus,
                  )
                : null,
            sign: _sign(places, pictures, own),
            signAt: _signAt(places, own),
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
        face: face,
        onRevealChanged: _holds,
        onRevealed: () =>
            unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.hold)),
        cover: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: _look,
          child: FaceAloud(shown: _held, content: face),
        ),
      ),
    );
  }
}
