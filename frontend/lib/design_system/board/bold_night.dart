import 'dart:async';

import 'package:flutter/foundation.dart';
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
import 'board_title.dart';
import 'board_words.dart';
import 'frame_shown.dart';
import 'kept.dart';
import 'own_card_open.dart';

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
    required this.game,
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
    required this.game,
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

  /// Which game this is the night of ([BoardStage.game]).
  final String game;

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
  late final _open = OwnCardOpen(
    vsync: this,
    onKeep: (keep) => widget.onKeep?.call(keep),
  );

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

  /// Runs from the cards' first frame: the night waits for a slow picture this
  /// long.
  Timer? _slow;

  /// The board has every picture of this night that came in time.
  var _ready = false;

  /// The hour the board stands still in, as it said last.
  BoardHour? _still;

  bool get _waits => widget.prompt == null;
  bool get _lost => widget.failing || widget.offline;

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
    _away = AppLifecycleListener(onInactive: _open.leave);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _open.still = MediaQuery.disableAnimationsOf(context);
    _follow();
  }

  @override
  void didUpdateWidget(BoldNight old) {
    super.didUpdateWidget(old);
    if (old.game != widget.game) {
      _slow?.cancel();
      _slow = null;
      _still = null;
      _warm = false;
    }
    final friends = _inPlaces();
    if (!listEquals(friends, _friends)) _friends = friends;
    _follow();
    if (_waits) return _open.reset();
    if (old.prompt case final before?) {
      if (before.stage != widget.prompt!.stage) _open.tellNoMore();
      if ((widget.told && !old.told) || (widget.became && !old.became)) {
        _open.tell();
      }
    }
    _open.turn();
  }

  @override
  void dispose() {
    _away.dispose();
    _slow?.cancel();
    _open.dispose();
    super.dispose();
  }

  /// A tap on the own card.
  void _look() {
    final face = widget.face;
    if (face == null) return;
    _open.tap(face.readingTime(MediaQuery.textScalerOf(context)));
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
        written: _waits ? null : BoardName.linesOf(names, skin),
      );
      _names = [
        for (final (i, name) in names.indexed)
          BoardName.of(
            name,
            skin,
            _places.names,
            own: _friends[i].id == widget.selfId,
          ),
      ];
    }
    return _places;
  }

  /// What this night needs of the board.
  void _follow() {
    if (widget.face case final face?) {
      final art = context.skin.art;
      final back = BoardPictures.back(art, CardBackScope.of(context));
      if (_back == null || BoardHost.tried(context, back)) _back = back;
      _tokens = [
        for (final seat in _friends)
          if (seat.token case final token?) art.token(token) else null,
      ];
      _portrait = switch (face.pages.first.portrait) {
        RoleFacePortrait(:final role) => context.roleArt(role),
        MoonFacePortrait() => art.sleepingVillage,
      };
      final needs = [back, ?_back, ..._tokens.nonNulls, ?_portrait];
      if (!listEquals(needs, _needs)) {
        _needs = needs;
        _ready = false;
      }
    }
    if (_waits || _warm) return;
    _slow ??= Timer(const HealTiming().firstRetry, () => unawaited(_warmed()));
  }

  /// The night may begin once dusk stands and the cards have been on the page
  /// with all their pictures, but for a lost or a slow one.
  Future<void> _warmed() async {
    if (_waits || _warm) return;
    if (_slow!.isActive && (!_ready || _still == null)) return;
    await frameShown();
    if (!mounted || _waits || _warm) return;
    _slow?.cancel();
    setState(() => _warm = true);
    _tellStill();
  }

  void _tellStill() {
    if (!_waits && _warm && _still == _hour) widget.onStill?.call();
  }

  @override
  Widget build(BuildContext context) => BoardStage(
    game: widget.game,
    hour: _hour,
    pictures: _needs,
    onReady: () {
      _ready = true;
      unawaited(_warmed());
    },
    onStill: (hour) {
      _still = hour;
      unawaited(_warmed());
      _tellStill();
    },
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _open.touched(),
      onPointerUp: (_) => _open.lifted(),
      onPointerCancel: (_) => _open.lifted(),
      child: LayoutBuilder(
        // Whatever is built anew in here has the builder paint again: this
        // keeps it to itself.
        builder: (context, room) =>
            RepaintBoundary(child: _layer(context, _placed(room.biggest))),
      ),
    ),
  );

  String get _titled => widget.prompt?.title ?? CommonCopy.nightTitle;

  /// What reads or remembers something has a key: the cards come and grow in
  /// number before it, and without one it would begin anew.
  Widget _layer(BuildContext context, BoardPlaces places) => Stack(
    clipBehavior: Clip.none,
    children: [
      if (widget.face != null && !_waits)
        ..._cloth((places, _back), () => _others(places).toList()),
      if (_waits || _lost)
        LampWords(
          key: const ValueKey('lamp words'),
          places: places,
          lost: _lost,
          waits: _waits,
          taken: !_waits ? _taken(places) : const [],
          onRetry: widget.onRetry,
        ),
      if (widget.face case final face? when !_waits)
        ..._yours((
          places,
          _back,
          _portrait,
          face,
        ), () => _own(places, face).toList()),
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
      if (widget.prompt case final prompt? when prompt.sleeps)
        BoardRests(places: places, yet: prompt.notYet, opened: _open.faced),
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
    if (places.centerSign case final sign?) {
      yield Positioned.fromRect(
        rect: sign,
        child: RepaintBoundary(
          child: CenterSign(
            places: places,
            paper: signPaper(context.skin, sign.size),
          ),
        ),
      );
    }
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
          own: own,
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
            valueListenable: _open.faced,
            builder: (context, faced, _) => HandCard(
              open: _open.way,
              back: back,
              face: faced
                  ? OwnFront(
                      face,
                      front,
                      _portrait!,
                      over: places.title.size * places.title.scale,
                    )
                  : null,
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
        onRevealChanged: _open.hold,
        onRevealed: () =>
            unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.hold)),
        cover: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: _look,
          child: ValueListenableBuilder(
            valueListenable: _open.held,
            builder: (_, held, _) => FaceAloud(shown: held, content: face),
          ),
        ),
      ),
    );
  }
}
