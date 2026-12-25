import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show clampDouble;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/healing/healing.dart';
import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/faces/reading_time.dart';
import '../../../../design_system/feel/double_press.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/night/night_card.dart';
import '../../../../design_system/night/night_story.dart';
import '../../../../design_system/night/story_plan.dart';
import '../../../../design_system/primitives/face_up.dart';
import '../../../../design_system/primitives/hold_to_reveal.dart';
import '../../../../design_system/primitives/night_rail.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/primitives/sent_tap.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/primitives/sealed_note.dart';
import '../../../../design_system/primitives/sliced_art.dart';
import '../../../../design_system/primitives/sound_board.dart';
import '../../../../design_system/primitives/square_foot.dart';
import '../../../../design_system/primitives/clock_banner.dart';
import '../../../../design_system/skin/dress.dart';
import '../../../../design_system/skin/ground.dart';
import '../../../../design_system/skin/skin.dart';
import '../../../../design_system/teach/learned_store.dart';
import '../../domain/game_me.dart';
import '../live_game.dart';
import '../stage_seconds.dart';
import 'lane_tap.dart';
import 'talk_square.dart';
import 'waiting_tags.dart';

/// 08 Talk, wired to the server: [TalkView] fed from `/me/` (with this phone's
/// ready only once the server has it), the clock counting to the stage's
/// deadline ([stageCountdown]: a second going by redraws the clock alone),
/// "Ready to vote" sent through the game's outbox as a toggle. The talk opens
/// with My night sealed (owner, 29 November 2026: "Hide it until I hold"); its
/// results are acknowledged the first time it is shown. The talk ends on the
/// server (everyone ready, or its deadline); this screen never decides it.
class TalkScreen extends ConsumerStatefulWidget {
  const TalkScreen({
    super.key,
    required this.game,
    required this.gameId,
    this.card,
  });

  /// The game as the shell has it (`/me/` with this phone's taps on it).
  final LiveGame game;
  final String gameId;

  /// What this phone's night still had to show as the talk came.
  final NightCard? card;

  @override
  ConsumerState<TalkScreen> createState() => _TalkScreenState();
}

class _TalkScreenState extends ConsumerState<TalkScreen> with SentTap, LaneTap {
  LiveGameNotifier get _notifier =>
      ref.read(liveGameProvider(widget.gameId).notifier);

  @override
  Widget build(BuildContext context) {
    final me = widget.game.settledMe;
    final tap = laneTap(widget.game, OutboxLane.ready);
    return TalkView(
      me: me,
      tap: tap,
      card: widget.card,
      clock: stageCountdown(
        _notifier,
        deadline: me.deadline,
        startedAt: me.stageStartedAt,
      ),
      onReady: () => unawaited(
        tap.again
            ? tryAgain(() => _notifier.retry(OutboxLane.ready))
            : _notifier.setReady(!(me.ready ?? false)),
      ),
      onMyNightSeen: () => unawaited(_notifier.acknowledgeNightResults()),
    );
  }
}

/// 08 Talk as the square (the owner's choice, 23 November 2026): the clock
/// banner (the owner chose A on the board, 28 November 2026: "A. The banner
/// from the other screens (adds "The village wakes")"); on the board, the
/// deck in play (a tap or a hold on a pile opens the role; it alone scrolls
/// where it must), under it every player's name on a tag
/// ([BoardTags]: with the hourglass while still to go, flat and dim once
/// ready, torn and dark for one who left), then "My night" sealed at the
/// board's foot, its night shown on the board, from the top, while it is held
/// or a moment after a tap ([MyNightPanel]); on the cobbles the one amber "Ready to vote" with
/// how many are ready under its words; once tapped, one line on quiet paper,
/// a check and the count, tapped again to take it back; never locked.
///
/// The tags never scroll and are never under the fade: who the table waits on
/// is on the screen at every size. Where the board is short the deck's
/// portraits are smaller, then "My night" is a lower note (`SealedNote.low`),
/// then the tags are set smaller ([TagPlan]); only then do the portraits go
/// and the deck is names alone, and last it scrolls, never in less than
/// [_deckLeast].
///
/// It takes plain data and callbacks: [me] is what the server has (this
/// phone's own [GameMe.ready] too), [tap] what this phone has on its way.
class TalkView extends ConsumerStatefulWidget {
  const TalkView({
    super.key,
    required this.me,
    this.card,
    required this.clock,
    required this.onReady,
    this.onMyNightSeen,
    this.tap = ButtonTap.rest,
  });

  final GameMe me;

  /// The night's card, open over the talk until it is in the envelope
  /// ([NightCardOver]).
  final NightCard? card;

  /// What the clock counts down; null: the talk has no deadline (no number).
  final Countdown? clock;

  /// "Ready to vote" tapped, or ready taken back, or either tried again.
  final VoidCallback onReady;

  /// My night was shown (held, or activated by a screen reader).
  final VoidCallback? onMyNightSeen;

  /// Where the last tap on the button stands.
  final ButtonTap tap;

  @override
  ConsumerState<TalkView> createState() => _TalkViewState();
}

/// How the board is shared out: the note's height, the tags, and the least
/// height the deck keeps.
typedef _Layout = ({bool low, TagPlan tags, double deck});

class _TalkViewState extends ConsumerState<TalkView> {
  /// The note is held (or shown to a screen reader).
  var _held = false;

  /// How many times the flap has stirred: once as the talk is first in sight,
  /// while My night was never opened. Never the night: a role that woke and
  /// one that slept open alike.
  var _stirs = 0;

  /// No card showed where the night is kept.
  late var _untold = widget.card == null;

  /// The talk was once in sight: whether the flap stirs is settled.
  var _seen = false;

  /// The night's card is out of the envelope.
  late var _out = widget.card?.place != null;

  /// How often a tap on the envelope called the card in.
  var _calls = 0;

  final _noteKey = GlobalKey();
  final _boardKey = GlobalKey();
  final _footKey = GlobalKey();

  /// A tap opened My night: it covers itself after its reading time, or at
  /// the next touch anywhere.
  var _tapped = false;
  Timer? _covers;

  /// The touch that is down put it away: its tap on the note opens nothing.
  var _putAway = false;

  void _tap() {
    if (_tapped || _putAway) return;
    // The card is still out: the tap on its envelope puts it in.
    if (_out) return setState(() => _calls++);
    setState(() => _tapped = true);
    unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.myNight));
    if (MediaQuery.accessibleNavigationOf(context)) return;
    _covers = Timer(
      widget.me.report.myNight.readingTime(MediaQuery.textScalerOf(context)),
      () {
        _cover();
        _late(true);
        _lets = Timer(lateTouch, () => _late(false));
      },
    );
  }

  /// It has just covered itself: a touch on the board now was meant for it
  /// ([lateTouch]).
  var _justCovered = false;
  Timer? _lets;

  void _late(bool late) {
    if (mounted) setState(() => _justCovered = late);
  }

  bool _slowTap() {
    if (!_out) _tap();
    return _tapped;
  }

  void _cover() {
    _covers?.cancel();
    if (mounted && _tapped) setState(() => _tapped = _held = false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_seen || PageOver.covers(context)) return;
    _seen = true;
    if (_untold && !_learned) _stirs = 1;
  }

  @override
  void dispose() {
    _covers?.cancel();
    _lets?.cancel();
    super.dispose();
  }

  /// The held night's panel, kept while the night is the same: a new `/me/`
  /// rebuilds this screen, and the very same widget is not built again (nor
  /// its picture laid out, nor repainted).
  MyNightPanel? _panel;

  Widget _panelOf(GameMe me) {
    final story = NightStory.of(me.report);
    if (_panel?.story != story) _panel = MyNightPanel(story: story);
    return _panel!;
  }

  final _tags = TagPlanner();
  final _smallerTags = TagPlanner();
  final _leastTags = TagPlanner();

  /// The least height the deck is left over the tags: a row of its cards and
  /// a half, so it is seen to go on.
  static const _deckLeast = 64.0;

  /// The most of the height over the note the tags take before they are set
  /// smaller.
  static const _tagsShare = 0.42;

  /// Between the deck and the tags, and at each end of the tags' rows.
  static const _tagsGap = Space.sm;

  bool get _learned => ref.read(learnedCuesProvider).contains(Cue.myNight);

  void _shown(bool shown) {
    if (shown == _held) return;
    setState(() => _held = shown);
    if (!shown) _cover();
    if (shown) widget.onMyNightSeen?.call();
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    final least = math.max(
      context.skin.parts.squareLeastBoard,
      [
            NightRail.leastHeightOf(context, me.deck),
            _storyLeastOf(context, me),
            _deckLeast + _tagsGap + _tagsLeastOf(context, me),
          ].reduce(math.max) +
          _besideOf(context, low: true),
    );
    final screen = ScreenFrame(
      ground: GroundKind.night,
      dress: Dress.paper,
      bleed: true,
      topSlot: ClockBanner(title: TalkCopy.headline, countdown: widget.clock),
      fitsHeight: true,
      minBodyHeight: least,
      foot: _foot(me),
      body: LayoutBuilder(
        builder: (context, box) {
          final layout = _layoutOf(context, me, box.maxHeight);
          final low = layout.low;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ChangePart(
                  name: ScreenPart.board,
                  child: AbsorbPointer(
                    absorbing: _justCovered,
                    child: BoardFrame(
                      key: _boardKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _boardAndRail(
                              context,
                              me,
                              box.maxHeight,
                              layout,
                            ),
                          ),
                          const SizedBox(height: Space.sm),
                          Center(
                            child: _note(me, pressed: _held, low: low),
                          ),
                          SizedBox(height: _underNote(low)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
    return NightCardOver(
      card: widget.card,
      calls: _calls,
      now: ref.read(clockProvider),
      note: _noteKey,
      room: _boardKey,
      foot: _footKey,
      onOut: () => setState(() => _out = true),
      // Read once it is in, not as the day comes: the news of it draws the
      // whole screen again.
      onIn: ({required seen}) {
        setState(() {
          _out = false;
          _untold = !seen;
        });
        if (seen) widget.onMyNightSeen?.call();
      },
      child: Listener(
        onPointerDown: (_) {
          _putAway = _tapped;
          _cover();
        },
        child: screen,
      ),
    );
  }

  /// The body's height the deck and the rail do not get: the board's frame
  /// (08 is always dressed in paper), and the note with the gaps round it.
  /// The body keeps the rail's least over it, so held, its "You" tag is
  /// never cut.
  static double _besideOf(BuildContext context, {required bool low}) =>
      BoardFrame.ends.vertical +
      Space.sm +
      SealedNote.heightOf(
        context,
        context.skin.typography.buttonLabel,
        low: low,
      ) +
      _underNote(low);

  static double _underNote(bool low) => low ? Space.sm : Space.md;

  /// How the board is shared out in a body [body] tall. It hangs on the
  /// public table alone (names, deck, phone), never on the night in the note.
  _Layout _layoutOf(BuildContext context, GameMe me, double body) {
    final width = _boardWidthOf(context);
    double over({required bool low}) => body - _besideOf(context, low: low);
    final tags = _tagsPlanOf(context, me, Size(width, over(low: false)));
    final portraits = SquareBoard.leastPortraitsOf(context, me.deck, width);
    for (final low in [false, true]) {
      if (over(low: low) - _tagsGap - tags.height >= portraits) {
        return (low: low, tags: tags, deck: portraits);
      }
    }
    final left = over(low: true) - _tagsGap - portraits;
    if (left > 0) {
      final smaller = _smallerTags.plan(
        context,
        me.seats,
        most: context.skin.typography.name.fontSize!,
        width: width - 2 * _tagsGap,
        room: left,
      );
      if (smaller.height <= left) {
        return (low: true, tags: smaller, deck: portraits);
      }
    }
    final names = SquareBoard.leastWholeOf(context, me.deck, width);
    return (low: true, tags: tags, deck: names);
  }

  /// The tags in [room], the deck's and theirs: as large as leaves the deck
  /// most of it.
  TagPlan _tagsPlanOf(BuildContext context, GameMe me, Size room) => _tags.plan(
    context,
    me.seats,
    most: context.skin.typography.name.fontSize!,
    width: room.width - 2 * _tagsGap,
    room: math.min(
      room.height * _tagsShare,
      room.height - _deckLeast - _tagsGap,
    ),
  );

  static double _boardWidthOf(BuildContext context) =>
      math.min(MediaQuery.sizeOf(context).width, ScreenFrame.maxWidth) -
      BoardFrame.ends.horizontal;

  /// The height the tags take at their smallest.
  double _tagsLeastOf(BuildContext context, GameMe me) => _leastTags
      .plan(
        context,
        me.seats,
        most: ReadingFloor.act,
        width: _boardWidthOf(context) - 2 * _tagsGap,
        room: 0,
      )
      .height;

  /// The least room held My night takes: its slip whole, at the width it
  /// has beside the night order, so scrolled to its end the slip is all in
  /// view.
  static double _storyLeastOf(BuildContext context, GameMe me) {
    final width = _boardWidthOf(context) - NightRail.widthOf(context, me.deck);
    return StoryPlan.slipOf(context, NightStory.of(me.report), width).height +
        2 * Space.sm;
  }

  /// The deck, the night order beside it where it fits, and the tags under
  /// both; held, My night takes the place of the deck and the tags, the order
  /// beside it. [body] is the body's height, to check [_besideOf] by.
  Widget _boardAndRail(
    BuildContext context,
    GameMe me,
    double body,
    _Layout layout,
  ) => LayoutBuilder(
    builder: (context, box) {
      assert(
        (body - box.maxHeight - _besideOf(context, low: layout.low)).abs() <
            0.5,
        'TalkScreen: the note and the frame take '
        '${body - box.maxHeight}, not ${_besideOf(context, low: layout.low)}. '
        'Fix: keep _besideOf true to the body.',
      );
      final plan = layout.tags;
      // The gap under the tags is what the whole deck leaves.
      final under = clampDouble(
        box.maxHeight - _tagsGap - plan.height - layout.deck,
        0,
        Space.md,
      );
      final deck = Size(
        box.maxWidth,
        box.maxHeight - _tagsGap - plan.height - under,
      );
      final rail = _railAtRest(context, me, deck);
      if (_held) {
        // Drawn at rest, the order stays where it stood; else it has the
        // whole height.
        return _besideRail(
          _panelOf(me),
          NightRail(deck: me.deck, you: me.dealt),
          height: rail ? deck.height : box.maxHeight,
        );
      }
      final square = SquareBoard(deck: me.deck);
      return Column(
        children: [
          SizedBox.fromSize(
            size: deck,
            child: rail
                ? _besideRail(
                    square,
                    NightRail(deck: me.deck),
                    height: deck.height,
                  )
                : square,
          ),
          const SizedBox(height: _tagsGap),
          ChangePart(
            name: ScreenPart.tag,
            child: BoardTags(me: me, plan: plan),
          ),
          SizedBox(height: under),
        ],
      );
    },
  );

  /// Whether the night order is drawn beside the deck in [room]: where it is
  /// whole over the tags, held too, and costs the deck nothing.
  static bool _railAtRest(BuildContext context, GameMe me, Size room) =>
      room.height >= NightRail.leastHeightOf(context, me.deck) &&
      SquareBoard.drawsRail(
        context,
        deck: me.deck,
        room: room,
        rail: NightRail.widthOf(context, me.deck),
        held: false,
      );

  /// [child] with the night order beside it, [height] tall from the top.
  static Widget _besideRail(
    Widget child,
    NightRail rail, {
    required double height,
  }) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(child: child),
      Align(
        alignment: Alignment.topCenter,
        child: SizedBox(height: height, child: rail),
      ),
    ],
  );

  /// The sealed note: held, the night shows on the board.
  Widget _note(GameMe me, {required bool pressed, required bool low}) {
    final mine = me.seats.where((s) => s.id == me.playerId).firstOrNull;
    final note = HoldToReveal(
      away: true,
      open: _tapped,
      onSlowTap: _slowTap,
      target: TalkCopy.myNight,
      face: me.report.myNight,
      onRevealChanged: _shown,
      onRevealed: () =>
          unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.myNight)),
      cover: GestureDetector(
        // A tap opens it for a moment, a hold for as long as it lasts.
        // Not a semantic tap: a screen reader shows the night through
        // HoldToReveal's own action, with no second, unnamed target here.
        excludeFromSemantics: true,
        // The whole note takes the finger, its torn edge too: low, it is no
        // taller than a finger needs.
        behavior: HitTestBehavior.opaque,
        onTap: _tap,
        child: ExcludeSemantics(
          child: SealedNote(
            key: _noteKey,
            label: TalkCopy.myNight,
            token: mine?.token,
            pressed: pressed,
            stir: _stirs,
            open: _out || _held,
            low: low,
          ),
        ),
      ),
    );
    return ChangePart(name: ScreenPart.note, child: note);
  }

  /// On the cobbles: the one button, how many are ready under its words, and
  /// alone on it once this phone is ready.
  Widget _foot(GameMe me) {
    final progress = me.progress;
    final count = progress == null
        ? null
        : CommonCopy.progress.fill({'d': progress.done, 'n': progress.needed});
    final button = me.ready ?? false
        ? PrimaryButton.on(
            label: count ?? CommonCopy.readyDone,
            roomForDetail: true,
            roomForMark: true,
            roomFor: TalkCopy.readyToVote,
            tap: widget.tap,
            tries: TalkCopy.notReady,
            onPressed: widget.onReady,
          )
        : PrimaryButton(
            label: TalkCopy.readyToVote,
            detail: count,
            roomForDetail: true,
            roomForMark: true,
            tap: widget.tap,
            onPressed: widget.onReady,
          );
    return SquareFoot(
      action: DoublePressOnce(key: _footKey, child: button),
      beside: const SoundBoard(),
    );
  }
}
