import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/haptics.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/night/night_pick.dart';
import '../../../../design_system/skin/skin.dart';
import '../../../../design_system/primitives/kept_part.dart';
import '../../../../design_system/primitives/name_tag.dart';
import '../../../../design_system/primitives/notice.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/primitives/sent_tap.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/primitives/sliced_art.dart';
import '../../../../design_system/primitives/square_foot.dart';
import '../../../../design_system/primitives/clock_banner.dart';
import '../../../../design_system/skin/dress.dart';
import '../../../../design_system/skin/ground.dart';
import '../../../../design_system/teach/learned_store.dart';
import '../../../../design_system/teach/teach_once.dart';
import '../../data/stage_requests.dart';
import '../../domain/game_me.dart';
import '../end/end_board_art.dart';
import '../live_game.dart';
import '../stage_seconds.dart';
import 'lane_tap.dart';
import 'own_stage.dart';
import 'vote_rows.dart';
import 'waiting_tags.dart';

export 'vote_rows.dart';

/// 09 Vote, wired to the server: [VoteView] fed from `/me/` (with this phone's
/// vote only once the server has it), the clock counting to the stage's
/// deadline ([stageCountdown]: a second going by redraws the clock alone). A
/// tap on a slip is a pick and "Vote for {name}" gives it, both through the
/// game's outbox (one lane, so the vote goes after the picks before it);
/// "Change to {name}" gives it again. A restart opens on `/me/`'s own
/// `my_vote`. The first vote the server takes teaches the slips' nudge away.
/// The vote ends on the server (every vote given, or its deadline); this screen
/// never decides it.
class VoteScreen extends ConsumerStatefulWidget {
  const VoteScreen({super.key, required this.game, required this.gameId});

  /// The game as the shell had it when it built the screen, which then hears it
  /// itself ([OwnStage]).
  final LiveGame game;
  final String gameId;

  @override
  ConsumerState<VoteScreen> createState() => _VoteScreenState();
}

class _VoteScreenState extends ConsumerState<VoteScreen>
    with OwnStage, SentTap, LaneTap {
  @override
  String get gameId => widget.gameId;

  @override
  LiveGame handedBy(VoteScreen widget) => widget.game;

  @override
  bool inStage(GameMe me) => me.phase == GamePhase.voting;

  LiveGameNotifier get _notifier =>
      ref.read(liveGameProvider(widget.gameId).notifier);

  /// The server has this phone's vote: its answer or `/me/` says so.
  static bool _lockTaken(LiveGame game) {
    final item = game.outbox.current(OutboxLane.vote);
    final answered =
        item?.leg == Leg.confirming &&
        item!.request is VoteRequest &&
        (item.request as VoteRequest).lock;
    return answered || (game.server.myVote?.locked ?? false);
  }

  @override
  Widget build(BuildContext context) {
    // The first vote the server takes teaches the rows' nudge away (it can
    // wait behind a pick, so it is read from the game, not the tap).
    ref.listen(liveGameProvider(widget.gameId), (_, next) {
      final game = next.value;
      if (game != null && _lockTaken(game)) {
        ref.read(learnedCuesProvider.notifier).learn(Cue.voteLock);
      }
    });
    final (:me, :pick, :lane, :gives) = shown(
      (game) => (
        me: game!.settledMe,
        pick: game.me.myVote?.choice,
        lane: LaneTap.of(game, OutboxLane.vote),
        gives: switch (game.outbox.shown(OutboxLane.vote)?.request) {
          VoteRequest(:final lock) => lock,
          _ => false,
        },
      ),
    );
    final tap = laneTap(lane);
    return KeptPart(
      shows: (
        me: me,
        pick: pick,
        tap: gives ? tap : ButtonTap.rest,
        notSent: !gives && tap == ButtonTap.lost,
      ),
      build: _view,
    );
  }

  Widget _view(BuildContext context, _Tapped shows) => VoteView(
    me: shows.me,
    pick: shows.pick,
    tap: shows.tap,
    clock: stageCountdown(
      _notifier,
      deadline: shows.me.deadline,
      startedAt: shows.me.stageStartedAt,
    ),
    onPick: (choice) => unawaited(_notifier.pickVote(choice.playerId)),
    onLock: (choice) => unawaited(_notifier.lockVote(choice.playerId)),
    onTryAgain: () =>
        unawaited(tryAgain(() => _notifier.retry(OutboxLane.vote))),
    accepts: () => _notifier.voteDeclined == null,
    notSent: shows.notSent,
  );
}

/// What [VoteView] is handed of the game.
typedef _Tapped = ({GameMe me, VoteChoice? pick, ButtonTap tap, bool notSent});

/// 09 Vote (Shadow paper; the first-time play spec, 09): the clock banner, "Who
/// dies today?"; on the board every player as a slip of paper in seat order
/// ([VoteRows], [VoteSlip]), its own never listed, and "No one" last. None is
/// picked until a tap; the pick lifts and wears the paper mark, a tap on
/// another moves it. On the cobbles the one plaque: "Pick a name" in the kit's
/// locked form while there is no pick (a tap nudges the slips), then "Vote for
/// {name}" in amber. Given, the row turns dried-blood red with a seal stamped
/// on its sigil (owner, 22 November 2026: "red row and seal") and the plaque
/// rests as a check and how many have voted (the count is under the plaque's
/// words in every other state). A player still to vote has the hourglass at
/// their row's end, one who left "Left", one who has voted nothing: never whom
/// anyone chose. This phone's own player has no row: the plaque asks them. The
/// rows never change places, so where they do not all fit, the last player
/// waited for may be out of view: once this phone has voted, the tags of those
/// still to vote are over the plaque ([TagsToGo]) from when they fit on two
/// lines. Every other row stays a button: a tap lifts it, nothing is sent, and
/// the plaque says "Change to {name}"; given, the seal moves there. A tap on
/// the sealed row puts the change down. In a first vote the slips nudge once,
/// in a wave. A pick ticks and a vote knocks ([OpenDay]: the vote is the day's,
/// whatever its sky).
///
/// A vote on its way keeps the plaque down under its words and the name
/// lifted, with the one seal pressed on it; the red, the check and the count
/// come once the server has it. Lost, the seal lifts off (back to the vote the
/// server has) and the plaque says "Try again" ([tap]) while its name is
/// picked; any other name can be picked and given in its place.
///
/// It takes plain data and callbacks: [me] is what the server has (this
/// phone's own given [GameMe.myVote] too), [pick] and [tap] what this phone
/// tapped.
class VoteView extends StatefulWidget {
  const VoteView({
    super.key,
    required this.me,
    required this.pick,
    this.tap = ButtonTap.rest,
    required this.clock,
    required this.onPick,
    required this.onLock,
    this.accepts = VoteRows.defaultAccepts,
    this.notSent = false,
    this.onTryAgain,
  });

  final GameMe me;

  /// The name this phone last picked or gave, whether or not the server has
  /// it.
  final VoteChoice? pick;

  /// Where the vote given to [pick] stands.
  final ButtonTap tap;

  /// What the clock counts down; null: the vote has no deadline (no number).
  final Countdown? clock;

  /// A slip tapped before the vote is given: pick it.
  final ValueChanged<VoteChoice> onPick;

  /// "Vote for {name}" or "Change to {name}" tapped, with the row picked.
  final ValueChanged<VoteChoice> onLock;

  /// Whether a tap would be taken now (the vote is on): a declined tap makes
  /// no tick and no knock.
  final bool Function() accepts;

  /// The last pick got no answer: "Not sent." with [onTryAgain] until it is
  /// pressed (for a vote the button calls it, [tap]).
  final bool notSent;
  final VoidCallback? onTryAgain;

  /// The players this phone may vote for: exactly `/me/`'s `vote_targets`
  /// (the server sends it in every vote), in seat order. The phone holds no
  /// rule of its own.
  static List<NightSeat> votable(GameMe me) {
    final targets = me.voteTargets ?? const <int>[];
    return [
      for (final seat in me.seats)
        if (targets.contains(seat.id)) seat,
    ];
  }

  @override
  State<VoteView> createState() => _VoteViewState();
}

/// What 09 shows, as the last build of [VoteView] had it: each part of the
/// screen reads its own share of it ([PartOf]).
typedef _Vote = ({
  GameMe me,
  Countdown? clock,
  List<NightSeat> others,
  VoteChoice? pick,
  VoteChoice? given,
  VoteChoice? sent,
  ButtonTap tap,
  bool notSent,
  TagPlan? tags,
});

/// A choice with its name on the board.
typedef _Named = ({VoteChoice choice, String name});

/// What the plaque shows.
typedef _Plaque = ({Words? count, _Named? pick, _Named? given, ButtonTap tap});

class _VoteViewState extends State<VoteView> {
  /// A tap on "Pick a name" nudges the slips again.
  final _replay = CueReplay();

  /// The row picked after the vote was given, not yet given; this screen's
  /// alone (nothing is sent until "Change to {name}").
  VoteChoice? _changing;

  /// The most lines of tags the foot takes from the ballot.
  static const _lines = 2;

  /// The ballot does not fit whole: some of its rows are out of view.
  var _short = false;

  final _planner = TagPlanner();

  /// The tags over the plaque, and the phone they were laid out for. Kept to
  /// the vote's end once they are up, so the ballot gives up their room once
  /// and not again at each vote.
  TagPlan? _tags;
  (Size, TextScaler)? _phone;

  /// The tags of those of [others] still to vote; null: none to show.
  TagPlan? _tagsOf(
    BuildContext context,
    List<NightSeat> others, {
    required bool voted,
  }) {
    final phone = (
      MediaQuery.sizeOf(context),
      MediaQuery.textScalerOf(context),
    );
    if (phone != _phone) {
      // Measured again without them first.
      _phone = phone;
      _tags = null;
      _short = false;
    }
    final waiting = [
      for (final seat in others)
        if (Waiting.stateOf(widget.me, seat.id) == TagState.pending) seat,
    ];
    if (!voted || !_short) return _tags = null;
    final kept = _tags?.widths.keys.toSet();
    if (kept != null && kept.containsAll([for (final s in waiting) s.id])) {
      return _tags;
    }
    if (waiting.isEmpty) return _tags = null;
    final plan = WaitingTags.planOf(
      context,
      waiting,
      _planner,
      SquareFoot.widthOf(context),
    );
    return _tags = plan.rows.length <= _lines ? plan : null;
  }

  void _fits(bool fits) {
    if (_short == fits) setState(() => _short = !fits);
  }

  @override
  void didUpdateWidget(VoteView old) {
    super.didUpdateWidget(old);
    if (old.pick != widget.pick) _changing = null;
  }

  /// The vote the server has.
  VoteChoice? get _given => switch (widget.me.myVote) {
    MyVote(locked: true, :final choice) => choice,
    _ => null,
  };

  bool _accepts() => !widget.tap.held && widget.accepts();

  void _picked(VoteChoice choice) {
    if (widget.tap.held) return;
    final given = _given;
    if (given == null && widget.tap == ButtonTap.rest) {
      widget.onPick(choice);
    } else if (choice == given && given != widget.pick) {
      // The change that was lost is still sent by itself: the vote given
      // before it takes its place.
      setState(() => _changing = null);
      widget.onLock(choice);
    } else {
      setState(() => _changing = choice == widget.pick ? null : choice);
    }
  }

  @override
  void initState() {
    super.initState();
    // The end board's art, read and decoded while the vote is up, so the
    // board opens on its sky, banner, roof and lantern.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) EndBoardArt.warm(context);
    });
  }

  @override
  void dispose() {
    _replay.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    final others = VoteView.votable(me);
    final given = _given;
    bool onBoard(VoteChoice? choice) =>
        choice != null &&
        (choice.playerId == null || others.any((s) => s.id == choice.playerId));
    final changing = _changing, mine = widget.pick;
    final pick = onBoard(changing) ? changing : (onBoard(mine) ? mine : null);
    return PageOf<_Vote>(
      page: (
        me: me,
        clock: widget.clock,
        others: others,
        pick: pick,
        given: given,
        sent: widget.tap.held ? widget.pick : null,
        tap: pick == widget.pick ? widget.tap : ButtonTap.rest,
        notSent: widget.notSent,
        tags: _tagsOf(context, others, voted: given != null),
      ),
      child: _page,
    );
  }

  late final Widget _page = OpenDay(
    child: Builder(
      builder: (context) => ScreenFrame(
        ground: GroundKind.night,
        dress: Dress.paper,
        bleed: true,
        topSlot: PartOf(read: (_Vote vote) => vote.clock, build: _clock),
        fitsHeight: true,
        minBodyHeight: context.skin.parts.squareLeastBoard,
        foot: PartOf(
          read: (_Vote vote) => (
            notSent: vote.notSent && widget.onTryAgain != null,
            tags: vote.tags,
          ),
          build: _foot,
        ),
        body: Column(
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
                        child: TeachOnce(
                          cue: Cue.voteLock,
                          replay: _replay,
                          builder: (context, teaching) => PartOf(
                            read: (_Vote vote) => vote,
                            build: (context, vote) =>
                                _ballot(vote, teaching: teaching),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  static Widget _clock(BuildContext context, Countdown? clock) =>
      ClockBanner(title: VoteCopy.headline, countdown: clock);

  Widget _ballot(_Vote vote, {required bool teaching}) => VoteRows(
    seats: vote.others,
    practice: vote.me.practiceIds,
    states: {
      for (final seat in vote.others)
        seat.id: Waiting.stateOf(vote.me, seat.id),
    },
    pick: vote.pick,
    sealed: vote.given,
    sent: vote.sent,
    nudge: teaching && vote.given == null,
    onPick: _picked,
    accepts: _accepts,
    // A line that comes and goes is no reason.
    onFits: vote.notSent ? null : _fits,
  );

  Widget _foot(BuildContext context, ({bool notSent, TagPlan? tags}) shows) =>
      SquareFoot(
        notice: shows.notSent
            ? Notice(
                message: BannerCopy.notSent,
                action: BannerCopy.tryAgain,
                onAction: _tryAgain,
              )
            : null,
        over: switch (shows.tags) {
          null => null,
          // The rows say who, to a screen reader.
          final tags => ExcludeSemantics(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: Motion.within(context, Motion.settle),
              curve: Motion.curve,
              builder: (context, shown, child) =>
                  Opacity(opacity: shown, child: child),
              child: PartOf(
                read: (_Vote vote) => vote.me,
                build: (context, me) => TagsToGo(
                  me: me,
                  plan: tags,
                  width: SquareFoot.widthOf(context),
                  inPlace: true,
                ),
              ),
            ),
          ),
        },
        action: _plaquePart,
      );

  late final Widget _plaquePart = PartOf(
    read: (_Vote vote) => (
      count: switch (vote.me.progress) {
        final progress? => VoteCopy.progress.fill({
          'd': progress.done,
          'n': progress.needed,
        }),
        null => null,
      },
      pick: _named(vote.pick, vote.others),
      given: _named(vote.given, vote.others),
      tap: vote.tap,
    ),
    build: _plaque,
  );

  void _tryAgain() => widget.onTryAgain?.call();

  /// The one plaque: what unlocks it, the vote, the change, or the vote at
  /// rest (a check and the count, or "Voted" where the server sent none; no
  /// button: the seal is the row's).
  Widget _plaque(BuildContext context, _Plaque shows) {
    final (:count, :pick, :given, :tap) = shows;
    if (given != null && (pick == null || pick == given)) {
      return PrimaryButton.done(
        label: count ?? VoteCopy.voted,
        roomForDetail: true,
        roomForMark: true,
        roomFor: VoteCopy.voteFor.fill({'name': given.name}),
      );
    }
    if (pick == null) {
      return PrimaryButton.locked(
        label: VoteCopy.pickName,
        detail: count,
        roomForDetail: true,
        roomForMark: true,
        onLockedTap: _replay.replay,
      );
    }
    final words = given == null ? VoteCopy.voteFor : VoteCopy.changeTo;
    return PrimaryButton(
      label: words.fill({'name': pick.name}),
      tap: tap,
      detail: count,
      roomForDetail: true,
      roomForMark: true,
      againNames: true,
      onPressed: () {
        // A light knock on the tap, not on the answer, and none for a tap
        // the phone declines ([context] is under [OpenDay], where it may).
        if (widget.accepts()) Haptics.light(context);
        tap.again ? _tryAgain() : widget.onLock(pick.choice);
      },
    );
  }

  static _Named? _named(VoteChoice? choice, List<NightSeat> seats) =>
      choice == null ? null : (choice: choice, name: _nameOf(choice, seats));

  static String _nameOf(VoteChoice choice, List<NightSeat> seats) =>
      seats.where((s) => s.id == choice.playerId).firstOrNull?.name ??
      VoteCopy.noOneInLine;
}
