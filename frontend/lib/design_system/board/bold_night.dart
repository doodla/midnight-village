import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/healing/healing.dart';
import '../copy/copy.dart';
import '../faces/face_content.dart';
import '../faces/held_face.dart';
import '../faces/reading_time.dart';
import '../feel/press.dart';
import '../night/choose_prompt.dart';
import '../night/night_board.dart' show BoardKeep;
import '../night/night_pick.dart';
import '../night/night_turn.dart';
import '../primitives/countdown.dart';
import '../primitives/hold_press.dart';
import '../primitives/hold_to_reveal.dart';
import '../primitives/sent_tap.dart';
import '../skin/art_set.dart';
import '../skin/card_back_scope.dart';
import '../skin/skin.dart';
import '../teach/learned_store.dart';
import '../teach/teach_once.dart';
import 'board_card.dart';
import 'board_foot.dart';
import 'board_host.dart';
import 'board_hour.dart';
import 'board_hung.dart';
import 'board_pictures.dart';
import 'board_places.dart';
import 'board_title.dart';
import 'board_words.dart';
import 'frame_shown.dart';
import 'kept.dart';
import 'own_card.dart';
import 'own_card_open.dart';
import 'pick_card.dart';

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
/// - Choosing goes by [NightTurn], as on `NightBoard`: a picked card comes off
///   the cloth with the tick on it ([PickCard]), one that cannot join the pick
///   steps back into the dark, and the button stands on the ground below. A tap
///   on a card beside the open one puts that away and chooses.
///
/// Hidden information: nothing anyone can see of the covered board depends on
/// the role. The face (its words, its name) is in the tree only while the card
/// is open or on its way; its picture alone is taken in ahead ([TakenIn]),
/// without a word, under the card's own back.
class BoldNight extends NightTurnBoard {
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
    this.extraSeconds = 0,
    this.onPick,
    this.held = false,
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
       extraSeconds = 0,
       onPick = null,
       held = false,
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
  @override
  final List<NightSeat> seats;
  final int? selfId;
  @override
  final ChoosePrompt? prompt;
  final FaceContent? face;
  @override
  final bool told;
  @override
  final bool became;
  @override
  final Set<NightPick>? took;
  @override
  final Countdown? countdown;
  @override
  final Future<ChooseAnswer> Function(String stage, List<NightPick> picks)?
  onChoose;
  @override
  final int extraSeconds;
  @override
  final void Function(String stage, List<NightPick> picks)? onPick;
  @override
  final bool held;
  @override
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
    with SingleTickerProviderStateMixin, SentTap, NightTurn {
  late final _open = OwnCardOpen(
    vsync: this,
    onKeep: (keep) => widget.onKeep?.call(keep),
  );

  /// The back every card here shows: the last one until another is in.
  ArtImage? _back;

  /// Everyone's token, in the order of [_friends].
  List<ArtImage?> _tokens = const [];

  /// What the board keeps for this night, while it waits still the last one's.
  List<ArtImage> _needs = const [];

  /// The cards have been drawn once, with every picture that came in time.
  var _warm = false;

  /// Runs from the cards' first frame: the night waits for a slow picture this
  /// long.
  Timer? _slowPicture;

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

  /// The finger on the own card, for the card itself, which hangs elsewhere in
  /// the tree.
  final _ownPress = ProxyAnimation(kAlwaysDismissedAnimation);

  /// Slides the open card with the finger that holds it.
  final _slide = HoldSlide();

  /// The press just let go of was a tap, though the card came up for it.
  var _slow = false;

  /// The app left for another, or the phone put away: so is the card.
  late final AppLifecycleListener _away;

  @override
  void initState() {
    super.initState();
    _away = AppLifecycleListener(onInactive: _open.leave);
    if (_waits) return;
    // The server may have this turn's whole choice already.
    _open.coming = resultComing;
    _open.turn();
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
      _slowPicture?.cancel();
      _slowPicture = null;
      _still = null;
      _warm = false;
    }
    final friends = _inPlaces();
    if (!listEquals(friends, _friends)) _friends = friends;
    _follow();
    if (_waits) return _open.reset();
    if (old.prompt case final before?) {
      if (before.stage != widget.prompt!.stage) _open.tellNoMore();
      if (followTurn(old)) _open.tell();
    } else {
      followTurn(old);
    }
    _open.coming = resultComing;
    _open.turn();
  }

  @override
  void dispose() {
    _away.dispose();
    _slowPicture?.cancel();
    _slide.dispose();
    _open.dispose();
    super.dispose();
  }

  @override
  bool get showing => _open.faced.value;

  @override
  bool get strayTap => _open.stray;

  @override
  void peek() {
    final face = widget.face;
    if (face == null) return;
    looked();
    _open.tap(
      // Read out, it waits to be put away.
      MediaQuery.accessibleNavigationOf(context)
          ? null
          : face.readingTime(MediaQuery.textScalerOf(context)),
    );
  }

  /// A tap on a card in sight is for that card, whatever is open beside it.
  void _tap(NightPick pick) {
    if (!strayTap && _open.wanted && pick is! SelfPick) _open.leave();
    tapCard(pick);
    _open.coming = resultComing;
    _open.turn();
  }

  void _hold(bool on) {
    _open.hold(on);
    final slow = _slow && !on;
    _slow = false;
    if (slow) peek();
  }

  bool _slowTap() {
    _slow = widget.prompt!.sleeps || chosen;
    return false;
  }

  final _plan = HungPlaces();

  Hung _hung(BoardPlaces places) => Hung(
    places: places,
    names: _plan.names,
    friends: _friends,
    back: _back!,
    tokens: _tokens,
  );

  /// What this night needs of the board.
  void _follow() {
    if (widget.face != null) {
      final art = context.skin.art;
      final back = BoardPictures.back(art, CardBackScope.of(context));
      if (_back == null || BoardHost.tried(context, back)) _back = back;
      _tokens = [
        for (final seat in _friends)
          if (seat.token case final token?) art.token(token) else null,
      ];
      final needs = [back, ?_back, ..._tokens.nonNulls];
      if (!listEquals(needs, _needs)) {
        _needs = needs;
        _ready = false;
      }
    }
    if (_waits || _warm) return;
    _slowPicture ??= Timer(
      const HealTiming().firstRetry,
      () => unawaited(_warmed()),
    );
  }

  /// The night may begin once dusk stands and the cards have been on the page
  /// with all their pictures, but for a lost or a slow one.
  Future<void> _warmed() async {
    if (_waits || _warm) return;
    if (_slowPicture!.isActive && (!_ready || _still == null)) return;
    await frameShown();
    if (!mounted || _waits || _warm) return;
    _slowPicture?.cancel();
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
        builder: (context, room) => RepaintBoundary(
          child: _layer(
            context,
            _plan.of(
              context,
              room.biggest,
              friends: _waits ? const [] : _friends,
              selfId: widget.selfId,
            ),
          ),
        ),
      ),
    ),
  );

  String get _titled =>
      widget.prompt?.kind.whole ??
      widget.prompt?.title ??
      CommonCopy.nightTitle;

  /// What reads or remembers something has a key: the cards come and grow in
  /// number before it, and without one it would begin anew.
  Widget _layer(BuildContext context, BoardPlaces places) => Stack(
    clipBehavior: Clip.none,
    children: [
      if (widget.face != null && !_waits)
        Positioned.fill(
          key: const ValueKey('cloth'),
          child: _cloth(
            (places, _back, lookOfPicks),
            () => TeachOnce(
              cue: Cue.nightChoose,
              replay: replay,
              builder: (context, teaching) => RepaintBoundary(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: _hung(places)
                      .others(
                        context,
                        this,
                        teaching: teaching && !widget.prompt!.sleeps,
                        onTap: _tap,
                      )
                      .toList(),
                ),
              ),
            ),
          ),
        ),
      if (_waits || _lost)
        LampWords(
          key: const ValueKey('lamp words'),
          places: places,
          lost: _lost,
          waits: _waits,
          taken: !_waits ? _hung(places).taken : const [],
          onRetry: widget.onRetry,
        ),
      if (widget.face case final face? when !_waits) ...[
        _ahead((places, face), () => ownPictures(context, _hung(places), face)),
        _inHand((
          places,
          _back,
          lookOfPicks,
          lifts,
          // Closed it shows nothing of what it says, and as it opens it asks.
          _open.faced.value ? face : null,
        ), () => _own(_hung(places))),
        ..._yours((places, face), () => _touch(_hung(places), face)),
      ],
      Positioned(
        key: const ValueKey('title'),
        left: 0,
        right: 0,
        top: MediaQuery.paddingOf(context).top,
        child: _title((
          places,
          _titled,
          titleAtZero,
          widget.countdown,
        ), () => _paper(places, _titled, titleAtZero)),
      ),
      if (widget.prompt != null)
        Positioned(
          key: const ValueKey('foot'),
          left: 0,
          right: 0,
          bottom: 0,
          height: places.foot,
          child: _foot(
            (places, lookOfButton),
            () => RepaintBoundary(
              child: BoardFoot(
                places: places,
                // Only a sleeper's button minds the open card ([showing]).
                child: widget.prompt!.sleeps
                    ? ListenableBuilder(
                        listenable: _open.faced,
                        builder: (context, _) => turnButton(),
                      )
                    : turnButton(),
              ),
            ),
          ),
        ),
    ],
  );

  // What the night is made of, each part made anew only for what it shows: the
  // same widget is not built again, whatever else the night is told. Each
  // picture on them comes by itself ([BoardPiece]).
  final _title = Kept<Widget>();
  final _cloth = Kept<Widget>();
  final _foot = Kept<Widget>();
  final _ahead = Kept<Widget>();
  final _hand = Kept<({Widget back, Widget sign, Widget sheet})>();
  final _inHand = Kept<Widget>();
  final _yours = Kept<List<Widget>>();

  Widget _paper(BoardPlaces places, String title, String? atZero) => ClockZero(
    countdown: widget.countdown,
    builder: (context, ended) {
      final late = ended ? atZero : null;
      return Semantics(
        liveRegion: late != null,
        child: BoardTitle(
          places: places,
          title: late ?? title,
          countdown: widget.countdown,
        ),
      );
    },
  );

  Widget _own(Hung hung) => ownCard(
    context,
    hung,
    _open,
    face: () => widget.face!,
    made: _hand(
      (hung.places, _back),
      () => (
        back: BoardPiece(hung.back, shape: PieceShape.card),
        sign: hung.sign(context, hung.own),
        sheet: HeldFace.sheet(),
      ),
    ),
    press: _ownPress,
    slide: _slide,
    picked: picks.contains(const SelfPick()),
    lifts: lifts,
  );

  /// Where a finger takes the own card: as it hangs, and as it is open.
  List<Widget> _touch(Hung hung, FaceContent face) {
    final hand = hung.places.hand(HeldFace.readable(context));
    // Where its words go is worked out now, not under the finger.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        HeldFace.warm(
          context,
          face,
          hand.size,
          fill: true,
          larger: BoardPlaces.larger(hand),
        );
      }
    });
    final own = Positioned.fromRect(
      key: const ValueKey('own touch'),
      rect: hung.places
          .touchAt(hung.own)
          .expandToInclude(hung.signAt(hung.own)),
      // Its press is no other part's to paint.
      child: RepaintBoundary(
        child: HoldToReveal(
          key: BoldNight.ownKey,
          away: true,
          target: NightCopy.you,
          face: face,
          slide: _slide,
          onSlowTap: _slowTap,
          onRevealChanged: _hold,
          onRevealed: () {
            looked();
            unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.hold));
          },
          cover: Pressable(
            outlives: true,
            builder: (context, press, child) {
              _ownPress.parent = press;
              return child!;
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: () => _tap(const SelfPick()),
              child: FaceAloud(shown: _open.held, content: face),
            ),
          ),
        ),
      ),
    );
    return [own, openCardTouch(hand, _open, _slide, face)];
  }
}
