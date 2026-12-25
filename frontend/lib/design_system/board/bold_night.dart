import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/healing/healing.dart';
import '../copy/copy.dart';
import '../faces/face_content.dart';
import '../faces/reading_time.dart';
import '../night/choose_prompt.dart';
import '../night/night_board.dart' show BoardKeep;
import '../night/night_pick.dart';
import '../primitives/countdown.dart';
import '../primitives/hold_to_reveal.dart';
import '../skin/card_back_scope.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import '../skin/werewolf_portrait.dart';
import '../teach/learned_store.dart';
import 'board_card.dart';
import 'board_host.dart';
import 'board_hour.dart';
import 'board_pictures.dart';
import 'board_places.dart';
import 'board_sign.dart';
import 'board_words.dart';
import 'frame_shown.dart';
import 'kept.dart';

/// The night on the painted village board: every friend's card and name on the
/// cloth, the three center cards between them and the viewer's own card below.
/// It takes what `NightBoard` takes, and stands in its place where `boldBoard`
/// is on.
///
/// - It is a stage on the evening's board ([BoardStage]). One that comes up here
///   does so at dusk; once the cards hang with their pictures, the night comes
///   over it. A picture that comes later takes its place where it is drawn.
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
    this.offline = false,
    this.onRetry,
  }) : failing = false;

  /// The board before the night is known (its `/me/` on the way, or no window
  /// open): the same board at dusk, its title, no cards on it. What comes lands
  /// on it: the ground stays, the cards hang there, the night falls. While the
  /// read is [failing] a scrap beside the lamp tries again.
  const BoldNight.waiting({
    super.key,
    this.countdown,
    this.failing = false,
    this.offline = false,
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

  /// This phone does not reach the server: "Try again" hangs beside the lamp
  /// until it does.
  final bool offline;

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

  /// Holds the board at an hour (a test, a picture); null: as it is, then night.
  final BoardHour? hour;

  /// Told each time the board is up, the light has changed and everything on
  /// it stands still ([BoardStage.onStill]).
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
      if (status.isDismissed && !_wanted) _faced.value = false;
    });

  /// The own card's face is there: open, or on its way.
  final _faced = ValueNotifier(false);

  late BoardView _board;

  /// The back every card here shows: the last one until another is in.
  ArtImage? _back;

  /// Everyone's token, in the order of [_friends], and the picture on the own
  /// card's face. Every phone reads its own and nothing here says who holds
  /// which card.
  List<ArtImage?> _tokens = const [];
  ArtImage? _portrait;

  /// What the board keeps for this night, while it waits still the last one's.
  List<ArtImage> _needs = const [];

  /// The cards have been drawn once, with every picture that came in time.
  var _warm = false;

  /// Runs once the cards hang: the night waits for a slow picture this long.
  Timer? _slow;

  /// The hour the board stands still in, as it said last.
  BoardHour? _still;

  /// Why the own card is open: a finger or a key on it, a tap, a result.
  final _held = ValueNotifier(false);
  var _tappedOpen = false;
  var _opened = false;
  Timer? _reading;

  /// The finger that is down put an open result away.
  var _putAway = false;
  var _keep = BoardKeep.nothing;

  bool get _waits => widget.prompt == null;
  bool get _lost => widget.failing || widget.offline;
  bool get _hangs => _board.up && _back != null && !_waits;

  BoardHour? get _hour => widget.hour ?? (_warm ? BoardHour.night : null);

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
        _putBack();
        _turnCard();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(BoldNight old) {
    super.didUpdateWidget(old);
    final friends = _inPlaces();
    if (!listEquals(friends, _friends)) _friends = friends;
    _follow();
    if (_waits) return _holdNothing();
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
    _slow?.cancel();
    _open.dispose();
    _faced.dispose();
    _held.dispose();
    super.dispose();
  }

  void _holdNothing() {
    _putBack();
    _open.value = 0;
    _held.value = _faced.value = false;
    _tellKeep();
  }

  bool get _wanted => _held.value || _tappedOpen || _opened;

  void _turnCard() {
    _tellKeep();
    final to = _wanted ? 1.0 : 0.0;
    if (_wanted) _faced.value = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _open.value = to;
    } else if (_wanted) {
      unawaited(_open.forward());
    } else {
      unawaited(_open.reverse());
    }
  }

  void _tellKeep() {
    final keep = _opened
        ? BoardKeep.open
        : _putAway
        ? BoardKeep.lifting
        : BoardKeep.nothing;
    if (keep == _keep) return;
    _keep = keep;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && _keep == keep) widget.onKeep?.call(keep);
    });
  }

  void _holds(bool held) {
    _held.value = held;
    if (held) _putBack();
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
    _putBack();
    _tappedOpen = !open;
    _turnCard();
    if (open) return;
    _reading = Timer(
      HandCard.way + face.readingTime(MediaQuery.textScalerOf(context)),
      () {
        if (!mounted) return;
        _tappedOpen = false;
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

  /// What this night needs, and what the board has of it.
  void _follow() {
    _board = BoardHost.of(context);
    if (widget.face case final face?) {
      final art = context.skin.art;
      final back = BoardPictures.back(art, CardBackScope.of(context));
      if (_board.has([back])) _back = back;
      _tokens = [
        for (final seat in _friends)
          if (seat.token case final token?) art.token(token) else null,
      ];
      _portrait = switch (face.pages.first.portrait) {
        RoleFacePortrait(:final role) => context.roleArt(role),
        MoonFacePortrait() => art.sleepingVillage,
      };
      _needs = [back, ?_back, ..._tokens.nonNulls, ?_portrait];
    }
    if (!_warm) unawaited(_warmed());
  }

  /// The night may begin once the cards have been on the page with all their
  /// pictures, but for a lost or a slow one.
  Future<void> _warmed() async {
    if (!_hangs) return;
    _slow ??= Timer(const HealTiming().firstRetry, () => unawaited(_warmed()));
    if (_slow!.isActive && !_board.has(_needs)) return;
    final board = _board;
    await frameShown();
    if (!mounted || _warm || !_hangs) return;
    if (_slow!.isActive && board != _board) return;
    _slow!.cancel();
    setState(() => _warm = true);
    _tellStill();
  }

  void _tellStill() {
    if (_hangs && _warm && _still == _hour) widget.onStill?.call();
  }

  @override
  Widget build(BuildContext context) => BoardStage(
    hour: _hour,
    pictures: _needs,
    onStill: (hour) {
      _still = hour;
      _tellStill();
    },
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _touched(),
      onPointerUp: (_) => _lifted(),
      onPointerCancel: (_) => _lifted(),
      child: LayoutBuilder(
        builder: (context, room) => _layer(context, _placed(room.biggest)),
      ),
    ),
  );

  /// A finger anywhere puts a card that opened by itself away; the board keeps
  /// until it lifts, so the dawn does not come under it.
  void _touched() {
    _putAway = _opened;
    if (!_opened) return;
    _putBack();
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

  String get _titled => widget.prompt?.kind.title ?? CommonCopy.nightTitle;

  /// What reads or remembers something has a key: the cards come and grow in
  /// number before it, and without one it would begin anew.
  Widget _layer(BuildContext context, BoardPlaces places) => Stack(
    clipBehavior: Clip.none,
    children: [
      if (widget.face case final face? when _hangs) ...[
        ..._cloth((places, _back), () => _others(places).toList()),
        ..._yours((
          places,
          _back,
          _portrait,
          face,
        ), () => _own(places, face).toList()),
      ],
      Positioned(
        key: const ValueKey('title'),
        left: 0,
        right: 0,
        top: MediaQuery.paddingOf(context).top,
        child: _title(
          (places, _titled, widget.countdown),
          () => BoardTitle(
            places: places,
            title: _titled,
            countdown: widget.countdown,
          ),
        ),
      ),
      if (_waits || _lost)
        LampWords(
          places: places,
          lost: _lost,
          waits: _waits,
          taken: _hangs ? _taken(places) : const [],
          onRetry: widget.onRetry,
        ),
      if (widget.prompt?.sleeps ?? false) BoardRests(places: places),
    ],
  );

  // What the night is made of, each part made anew only for what it shows: the
  // same widget is not built again, whatever else the night is told. Each
  // picture on them comes by itself ([BoardPiece]).
  final _title = Kept<Widget>();
  final _cloth = Kept<List<Widget>>();
  final _hand = Kept<({Widget back, Widget sign})>();
  final _yours = Kept<List<Widget>>();

  /// The other friends and the center: they hang still.
  Iterable<Widget> _others(BoardPlaces places) sync* {
    final last = _friends.length - 1;
    Widget still(Rect at, double tilt, Widget child) => Positioned.fromRect(
      rect: at,
      child: Transform.rotate(
        angle: tilt,
        child: RepaintBoundary(child: child),
      ),
    );
    for (var i = 0; i < 3; i++) {
      yield still(places.centerAt(i), BoardPlaces.centerTilt(i), _cardBack);
    }
    for (var i = 0; i < last; i++) {
      yield still(places.cardAt(i), BoardPlaces.tilt(i), _cardBack);
    }
    yield Positioned.fromRect(
      rect: places.centerSign,
      child: RepaintBoundary(
        child: CenterSign(
          places: places,
          paper: signPaper(context.skin, places.centerSign.size),
        ),
      ),
    );
    for (var i = 0; i < last; i++) {
      yield Positioned.fromRect(
        rect: _signAt(places, i),
        child: _sign(places, i),
      );
    }
    for (var i = 0; i < 3; i++) {
      yield Positioned.fromRect(
        rect: places.touchCenter(i),
        child: BoardTouch(centerName(i), onTap: () => _tapped(CenterPick(i))),
      );
    }
    for (var i = 0; i < last; i++) {
      final friend = _friends[i];
      yield Positioned.fromRect(
        rect: places.touchAt(i),
        child: BoardTouch(
          friend.name,
          onTap: () => _tapped(PlayerPick(friend.id)),
        ),
      );
    }
  }

  /// Where a card or a name hangs.
  List<Rect> _taken(BoardPlaces places) => [
    for (var i = 0; i < 3; i++) places.centerAt(i),
    for (var i = 0; i < _friends.length; i++) ...[
      places.cardAt(i),
      _signAt(places, i),
    ],
  ];

  Rect _signAt(BoardPlaces places, int friend) =>
      places.signAt(friend, _names[friend].width);

  Widget get _cardBack => BoardPiece(_back!, shape: PieceShape.card);

  Widget _sign(BoardPlaces places, int friend) {
    final own = friend == _friends.length - 1;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: BoardSign(
          name: _names[friend],
          paper: own
              ? BoardPiece(
                  BoardPictures.own(context.skin.art),
                  shape: PieceShape.signs.first,
                )
              : signPaper(context.skin, _signAt(places, friend).size),
          token: _tokens[friend],
        ),
      ),
    );
  }

  Iterable<Widget> _own(BoardPlaces places, FaceContent face) sync* {
    final front = BoardPictures.front(context.skin.art);
    final own = _friends.length - 1;
    final (:back, :sign) = _hand((
      places,
      _back,
    ), () => (back: _cardBack, sign: _sign(places, own)));
    yield Positioned.fromRect(
      key: const ValueKey('taken in'),
      rect: Rect.fromCenter(center: places.friends[own], width: 1, height: 1),
      child: TakenIn([front, _portrait]),
    );
    yield Positioned.fill(
      key: const ValueKey('hand'),
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: ValueListenableBuilder(
            valueListenable: _faced,
            builder: (context, faced, _) => HandCard(
              open: _open,
              back: back,
              face: faced ? OwnFront(face, front, _portrait!) : null,
              sign: sign,
              signAt: _signAt(places, own),
              rest: places.cardAt(own),
              hand: places.hand,
              tilt: 0,
            ),
          ),
        ),
      ),
    );
    yield Positioned.fromRect(
      key: const ValueKey('own touch'),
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
          child: ValueListenableBuilder(
            valueListenable: _held,
            builder: (_, held, _) => FaceAloud(shown: held, content: face),
          ),
        ),
      ),
    );
  }
}
