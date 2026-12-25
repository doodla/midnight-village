import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show clampDouble;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/double_press.dart';
import '../../../../design_system/faces/night_report.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/models/role.dart';
import '../../../../design_system/night/night_pick.dart';
import '../../../../design_system/night/night_story.dart';
import '../../../../design_system/night/story_plan.dart';
import '../../../../design_system/primitives/hold_to_reveal.dart';
import '../../../../design_system/primitives/kept_part.dart';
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
import 'own_stage.dart';
import 'talk_square.dart';
import 'waiting_tags.dart';

/// 08 Talk, wired to the server: [TalkView] fed from `/me/` (with this phone's
/// ready only once the server has it), the clock counting to the stage's
/// deadline ([stageCountdown]: a second going by redraws the clock alone),
/// "Ready to vote" sent through the game's outbox as a toggle. The talk opens
/// with My night sealed (owner, 29 November 2026: "Hide it until I hold"); its
/// results are acknowledged the first time it is held. The talk ends on the
/// server (everyone ready, or its deadline); this screen never decides it.
class TalkScreen extends ConsumerStatefulWidget {
  const TalkScreen({super.key, required this.game, required this.gameId});

  /// The game as the shell had it when it built the screen, which then hears it
  /// itself ([OwnStage]).
  final LiveGame game;
  final String gameId;

  @override
  ConsumerState<TalkScreen> createState() => _TalkScreenState();
}

class _TalkScreenState extends ConsumerState<TalkScreen>
    with OwnStage, SentTap, LaneTap {
  @override
  String get gameId => widget.gameId;

  @override
  LiveGame handedBy(TalkScreen widget) => widget.game;

  @override
  bool inStage(GameMe me) => me.phase == GamePhase.discussion;

  late GameMe _me;
  var _tap = ButtonTap.rest;

  LiveGameNotifier get _notifier =>
      ref.read(liveGameProvider(widget.gameId).notifier);

  @override
  Widget build(BuildContext context) {
    final (me, ready) = shown(
      (game) => (game!.settledMe, LaneTap.of(game, OutboxLane.ready)),
    );
    _me = me;
    _tap = laneTap(ready);
    return KeptPart(shows: (me: me, tap: _tap), build: _view);
  }

  Widget _view(BuildContext context, ({GameMe me, ButtonTap tap}) shows) =>
      TalkView(
        me: shows.me,
        tap: shows.tap,
        clock: stageCountdown(
          _notifier,
          deadline: shows.me.deadline,
          startedAt: shows.me.stageStartedAt,
        ),
        onReady: _ready,
        onMyNightSeen: () => unawaited(_notifier.acknowledgeNightResults()),
      );

  void _ready() => unawaited(
    _tap.again
        ? tryAgain(() => _notifier.retry(OutboxLane.ready))
        : _notifier.setReady(!(_me.ready ?? false)),
  );
}

/// 08 Talk as the square (the owner's choice, 23 November 2026): the clock
/// banner (the owner chose A on the board, 28 November 2026: "A. The banner
/// from the other screens (adds "The village wakes")"); on the board, the
/// deck in play (a tap or a hold on a pile opens the role; it alone scrolls
/// where it must), under it every player's name on a tag
/// ([BoardTags]: with the hourglass while still to go, flat and dim once
/// ready, torn and dark for one who left), then "My night" sealed at the
/// board's foot, its night shown on the board, from the top, only while it is
/// held ([MyNightPanel]); on the cobbles the one amber "Ready to vote" with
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
    required this.clock,
    required this.onReady,
    this.onMyNightSeen,
    this.tap = ButtonTap.rest,
  });

  final GameMe me;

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

/// What 08 shows, as the last build of [TalkView] had it: each part of the
/// screen reads its own share of it ([PartOf]).
typedef _Talk = ({
  _Table table,
  GameMe me,
  Countdown? clock,
  ButtonTap tap,
  bool held,
  int stirs,
});

/// What the board is laid out from: nothing here changes as friends get ready.
typedef _Table = ({
  int playerId,
  List<NightSeat> seats,
  Map<RoleId, int> deck,
  RoleId dealt,
  NightReport report,
});

/// What the button on the cobbles shows.
typedef _Ready = ({bool ready, Words? count, ButtonTap tap});

/// How the board is shared out: the note's height, the tags, and the least
/// height the deck keeps.
typedef _Layout = ({bool low, TagPlan tags, double deck});

class _TalkViewState extends ConsumerState<TalkView> {
  /// The note is held (or shown to a screen reader).
  var _held = false;

  /// How many times the seal has stirred: once as the talk opens while the
  /// hold is not learned, then (until learned) on each tap too short to open
  /// it. Never the night: a role that woke and one that slept open alike.
  late var _stirs = _learned ? 0 : 1;

  static Widget _panel(BuildContext context, NightStory story) =>
      MyNightPanel(story: story);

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
    setState(() => _held = shown);
    if (shown) widget.onMyNightSeen?.call();
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    return PageOf<_Talk>(
      page: (
        table: (
          playerId: me.playerId,
          seats: me.seats,
          deck: me.deck,
          dealt: me.dealt,
          report: me.report,
        ),
        me: me,
        clock: widget.clock,
        tap: widget.tap,
        held: _held,
        stirs: _stirs,
      ),
      child: _page,
    );
  }

  late final Widget _page = PartOf(
    read: (_Talk talk) => talk.table,
    build: _square,
  );

  static Widget _clock(BuildContext context, Countdown? clock) =>
      ClockBanner(title: TalkCopy.headline, countdown: clock);

  Widget _square(BuildContext context, _Table table) {
    final least = math.max(
      context.skin.parts.squareLeastBoard,
      [
            NightRail.leastHeightOf(context, table.deck),
            _storyLeastOf(context, table),
            _deckLeast + _tagsGap + _tagsLeastOf(context, table),
          ].reduce(math.max) +
          _besideOf(context, low: true),
    );
    return ScreenFrame(
      ground: GroundKind.night,
      dress: Dress.paper,
      bleed: true,
      topSlot: PartOf(read: (_Talk talk) => talk.clock, build: _clock),
      fitsHeight: true,
      minBodyHeight: least,
      foot: _foot,
      body: LayoutBuilder(
        builder: (context, box) {
          final layout = _layoutOf(context, table, box.maxHeight);
          final low = layout.low;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ChangePart(
                  name: ScreenPart.board,
                  child: BoardFrame(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _boardAndRail(
                            context,
                            table,
                            box.maxHeight,
                            layout,
                          ),
                        ),
                        const SizedBox(height: Space.sm),
                        Center(child: _note(table, low: low)),
                        SizedBox(height: _underNote(low)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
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
  _Layout _layoutOf(BuildContext context, _Table table, double body) {
    final width = _boardWidthOf(context);
    double over({required bool low}) => body - _besideOf(context, low: low);
    final tags = _tagsPlanOf(context, table, Size(width, over(low: false)));
    final portraits = SquareBoard.leastPortraitsOf(context, table.deck, width);
    for (final low in [false, true]) {
      if (over(low: low) - _tagsGap - tags.height >= portraits) {
        return (low: low, tags: tags, deck: portraits);
      }
    }
    final left = over(low: true) - _tagsGap - portraits;
    if (left > 0) {
      final smaller = _smallerTags.plan(
        context,
        table.seats,
        most: context.skin.typography.name.fontSize!,
        width: width - 2 * _tagsGap,
        room: left,
      );
      if (smaller.height <= left) {
        return (low: true, tags: smaller, deck: portraits);
      }
    }
    final names = SquareBoard.leastWholeOf(context, table.deck, width);
    return (low: true, tags: tags, deck: names);
  }

  /// The tags in [room], the deck's and theirs: as large as leaves the deck
  /// most of it.
  TagPlan _tagsPlanOf(BuildContext context, _Table table, Size room) =>
      _tags.plan(
        context,
        table.seats,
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
  double _tagsLeastOf(BuildContext context, _Table table) => _leastTags
      .plan(
        context,
        table.seats,
        most: ReadingFloor.act,
        width: _boardWidthOf(context) - 2 * _tagsGap,
        room: 0,
      )
      .height;

  /// The least room held My night takes: its slip whole, at the width it
  /// has beside the night order, so scrolled to its end the slip is all in
  /// view.
  static double _storyLeastOf(BuildContext context, _Table table) {
    final width =
        _boardWidthOf(context) - NightRail.widthOf(context, table.deck);
    return StoryPlan.slipOf(
          context,
          NightStory.of(table.report),
          width,
        ).height +
        2 * Space.sm;
  }

  /// The deck, the night order beside it where it fits, and the tags under
  /// both; held, My night takes the place of the deck and the tags, the order
  /// beside it. [body] is the body's height, to check [_besideOf] by.
  Widget _boardAndRail(
    BuildContext context,
    _Table table,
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
      final rail = _railAtRest(context, table, deck);
      // Drawn at rest, the order stays where it stood; else it has the whole
      // height.
      Widget night() => _besideRail(
        KeptPart(shows: NightStory.of(table.report), build: _panel),
        NightRail(deck: table.deck, you: table.dealt),
        height: rail ? deck.height : box.maxHeight,
      );
      final square = SquareBoard(deck: table.deck);
      Widget atRest() => Column(
        children: [
          SizedBox.fromSize(
            size: deck,
            child: rail
                ? _besideRail(
                    square,
                    NightRail(deck: table.deck),
                    height: deck.height,
                  )
                : square,
          ),
          const SizedBox(height: _tagsGap),
          ChangePart(
            name: ScreenPart.tag,
            child: PartOf(
              read: (_Talk talk) => talk.me,
              build: (context, me) => BoardTags(me: me, plan: plan),
            ),
          ),
          SizedBox(height: under),
        ],
      );
      return PartOf(
        read: (_Talk talk) => talk.held,
        build: (context, held) => held ? night() : atRest(),
      );
    },
  );

  /// Whether the night order is drawn beside the deck in [room]: where it is
  /// whole over the tags, held too, and costs the deck nothing.
  static bool _railAtRest(BuildContext context, _Table table, Size room) =>
      room.height >= NightRail.leastHeightOf(context, table.deck) &&
      SquareBoard.drawsRail(
        context,
        deck: table.deck,
        room: room,
        rail: NightRail.widthOf(context, table.deck),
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
  Widget _note(_Table table, {required bool low}) {
    final mine = table.seats.where((s) => s.id == table.playerId).firstOrNull;
    final note = HoldToReveal(
      away: true,
      target: TalkCopy.myNight,
      face: table.report.myNight,
      onRevealChanged: _shown,
      onRevealed: () =>
          unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.myNight)),
      cover: GestureDetector(
        // A tap too short to open it: until it is learned, the seal stirs.
        // Not a semantic tap: a screen reader shows the night through
        // HoldToReveal's own action, with no second, unnamed target here.
        excludeFromSemantics: true,
        // The whole note takes the finger, its torn edge too: low, it is no
        // taller than a finger needs.
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (!_learned) setState(() => _stirs++);
        },
        child: ExcludeSemantics(
          child: PartOf(
            read: (_Talk talk) => (pressed: talk.held, stir: talk.stirs),
            build: (context, seal) => SealedNote(
              label: TalkCopy.myNight,
              token: mine?.token,
              pressed: seal.pressed,
              stir: seal.stir,
              low: low,
            ),
          ),
        ),
      ),
    );
    return ChangePart(name: ScreenPart.note, child: note);
  }

  /// On the cobbles: the one button, how many are ready under its words, and
  /// alone on it once this phone is ready.
  late final Widget _foot = SquareFoot(
    action: DoublePressOnce(
      child: PartOf(
        read: (_Talk talk) => (
          ready: talk.me.ready ?? false,
          count: switch (talk.me.progress) {
            final progress? => CommonCopy.progress.fill({
              'd': progress.done,
              'n': progress.needed,
            }),
            null => null,
          },
          tap: talk.tap,
        ),
        build: _button,
      ),
    ),
    beside: const SoundBoard(),
  );

  Widget _button(BuildContext context, _Ready shows) => shows.ready
      ? PrimaryButton.on(
          label: shows.count ?? CommonCopy.readyDone,
          roomForDetail: true,
          roomForMark: true,
          roomFor: TalkCopy.readyToVote,
          tap: shows.tap,
          tries: TalkCopy.notReady,
          onPressed: _press,
        )
      : PrimaryButton(
          label: TalkCopy.readyToVote,
          detail: shows.count,
          roomForDetail: true,
          roomForMark: true,
          tap: shows.tap,
          onPressed: _press,
        );

  void _press() => widget.onReady();
}
