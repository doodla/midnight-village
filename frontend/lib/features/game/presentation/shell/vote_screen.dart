import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/haptics.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/night/night_pick.dart';
import '../../../../design_system/skin/skin.dart';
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
import '../../../../design_system/teach/beckon.dart';
import '../../../../design_system/teach/learned_store.dart';
import '../../../../design_system/teach/teach_once.dart';
import '../../data/stage_requests.dart';
import '../../domain/game_me.dart';
import '../end/end_board_art.dart';
import '../live_game.dart';
import '../stage_seconds.dart';
import 'lane_tap.dart';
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

  /// The game as the shell has it (`/me/` with this phone's taps on it).
  final LiveGame game;
  final String gameId;

  @override
  ConsumerState<VoteScreen> createState() => _VoteScreenState();
}

class _VoteScreenState extends ConsumerState<VoteScreen> with SentTap, LaneTap {
  /// The lines on who dies stand for the whole of this vote.
  late final bool _rule;

  /// What the first vote the server takes here teaches; null: the app opened
  /// on a vote already given, which has taught it.
  Cue? _teaches;

  @override
  void initState() {
    super.initState();
    final learned = ref.read(learnedCuesProvider);
    _rule = !learned.contains(Cue.voteRule);
    if (!_lockTaken(widget.game)) {
      _teaches = learned.contains(Cue.voteLock) ? Cue.voteRule : Cue.voteLock;
    }
  }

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
      final teaches = _teaches;
      if (teaches != null && game != null && _lockTaken(game)) {
        _teaches = null;
        ref.read(learnedCuesProvider.notifier).learn(teaches);
      }
    });
    final game = widget.game, me = game.settledMe;
    final tapped = game.outbox.shown(OutboxLane.vote)?.request;
    final tap = laneTap(game, OutboxLane.vote);
    final gives = tapped is VoteRequest && tapped.lock;
    void again() => unawaited(tryAgain(() => _notifier.retry(OutboxLane.vote)));
    return VoteView(
      me: me,
      pick: game.me.myVote?.choice,
      tap: gives ? tap : ButtonTap.rest,
      clock: stageCountdown(
        _notifier,
        deadline: me.deadline,
        startedAt: me.stageStartedAt,
      ),
      onPick: (choice) => unawaited(_notifier.pickVote(choice.playerId)),
      onLock: (choice) => unawaited(_notifier.lockVote(choice.playerId)),
      onTryAgain: again,
      accepts: () => _notifier.voteDeclined == null,
      notSent: !gives && tap == ButtonTap.lost,
      rule: _rule,
    );
  }
}

/// 09 Vote (Shadow paper; the first-time play spec, 09): the clock banner, "Who
/// dies today?"; on the board every player as a slip of paper in seat order
/// ([VoteRows], [VoteSlip]), its own never listed, and "No one" last. None is
/// picked until a tap; the pick slides out over amber paper, the button's own,
/// with no mark (a tick read as a vote given), a tap on another moves it. On
/// the cobbles the one plaque: "Pick a name" in the kit's locked form while
/// there is no pick (a tap nudges the slips), then "Vote for {name}" in amber,
/// which beckons if it is left alone ([Beckon]), and again as this phone
/// becomes the last to vote. In a phone's first two votes a line under the
/// question and one on No one say who dies ([rule]). Given, the row turns
/// dried-blood red with a seal stamped on its sigil (owner, 22 November 2026:
/// "red row and seal") and the plaque rests as a check and how many have voted
/// (the count is under the plaque's words in every other state). A player still
/// to vote has the hourglass at their row's end, one who left "Left", one who
/// has voted nothing: never whom anyone chose. This phone's own player has no
/// row: the plaque asks them. The rows never change places, so where they do
/// not all fit, the last player waited for may be out of view: once this phone
/// has voted, the tags of those still to vote are over the plaque ([TagsToGo])
/// from when they fit on two lines. Every other row stays a button: a tap lifts
/// it, nothing is sent, and the plaque says "Change to {name}"; given, the seal
/// moves there. A tap on the sealed row puts the change down. In a first vote
/// the slips nudge once, in a wave. A pick ticks and a vote knocks ([OpenDay]:
/// the vote is the day's, whatever its sky).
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
    this.rule = false,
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

  /// The two lines on who dies ([VoteCopy.rule], [VoteCopy.noOneRule]).
  final bool rule;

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

  /// The line under the question took something from the names: it is gone for
  /// this vote, so it never comes and goes.
  var _lineCosts = false;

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
    final line = widget.rule && !_lineCosts;
    bool onBoard(VoteChoice? choice) =>
        choice != null &&
        (choice.playerId == null || others.any((s) => s.id == choice.playerId));
    final changing = _changing, mine = widget.pick;
    final pick = onBoard(changing) ? changing : (onBoard(mine) ? mine : null);
    final tags = _tagsOf(context, others, voted: given != null);
    final progress = me.progress;
    final Words? count = progress == null
        ? null
        : VoteCopy.progress.fill({'d': progress.done, 'n': progress.needed});
    return OpenDay(
      child: ScreenFrame(
        ground: GroundKind.night,
        dress: Dress.paper,
        bleed: true,
        topSlot: ClockBanner(
          title: VoteCopy.headline,
          detail: line ? VoteCopy.rule : null,
          countdown: widget.clock,
        ),
        fitsHeight: true,
        minBodyHeight: context.skin.parts.squareLeastBoard,
        foot: Builder(
          builder: (context) => SquareFoot(
            notice: widget.notSent && widget.onTryAgain != null
                ? Notice(
                    message: BannerCopy.notSent,
                    action: BannerCopy.tryAgain,
                    onAction: widget.onTryAgain,
                  )
                : null,
            over: tags == null
                ? null
                // The rows say who, to a screen reader.
                : ExcludeSemantics(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: Motion.within(context, Motion.settle),
                      curve: Motion.curve,
                      builder: (context, shown, child) =>
                          Opacity(opacity: shown, child: child),
                      child: TagsToGo(
                        me: me,
                        plan: tags,
                        width: SquareFoot.widthOf(context),
                        inPlace: true,
                      ),
                    ),
                  ),
            action: Beckon(
              on:
                  given == null &&
                  pick != null &&
                  widget.tap == ButtonTap.rest &&
                  !widget.notSent,
              // Asked again as this phone becomes the last to vote.
              ask: (
                pick,
                progress != null && progress.done == progress.needed - 1,
              ),
              child: _plaque(count, others, pick, given),
            ),
          ),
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
                          builder: (context, teaching) => VoteRows(
                            seats: others,
                            practice: me.practiceIds,
                            states: {
                              for (final seat in others)
                                seat.id: Waiting.stateOf(me, seat.id),
                            },
                            pick: pick,
                            sealed: given,
                            sent: widget.tap.held ? widget.pick : null,
                            nudge: teaching && given == null,
                            noOneDetail: widget.rule
                                ? VoteCopy.noOneRule
                                : null,
                            headTakes: line
                                ? ClockBanner.detailRoom(
                                    context.skin.typography,
                                    MediaQuery.textScalerOf(context),
                                    ClockBanner.titleLines,
                                  )
                                : 0,
                            onHeadCosts: widget.notSent
                                ? null
                                : () => setState(() => _lineCosts = true),
                            onPick: _picked,
                            accepts: _accepts,
                            // A line that comes and goes is no reason.
                            onFits: widget.notSent ? null : _fits,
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
    );
  }

  /// The one plaque: what unlocks it, the vote, the change, or the vote at
  /// rest (a check and the count, or "Voted" where the server sent none; no
  /// button: the seal is the row's).
  Widget _plaque(
    Words? count,
    List<NightSeat> others,
    VoteChoice? pick,
    VoteChoice? given,
  ) {
    if (given != null && (pick == null || pick == given)) {
      return PrimaryButton.done(
        label: count ?? VoteCopy.voted,
        roomForDetail: true,
        roomForMark: true,
        roomFor: VoteCopy.voteFor.fill({'name': _nameOf(given, others)}),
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
    final tap = pick == widget.pick ? widget.tap : ButtonTap.rest;
    final words = given == null ? VoteCopy.voteFor : VoteCopy.changeTo;
    // Under the frame (and [OpenDay]), where a knock is allowed.
    return Builder(
      builder: (context) => PrimaryButton(
        label: words.fill({'name': _nameOf(pick, others)}),
        tap: tap,
        detail: count,
        roomForDetail: true,
        roomForMark: true,
        againNames: true,
        onPressed: () {
          // A light knock on the tap, not on the answer, and none for a tap
          // the phone declines.
          if (widget.accepts()) Haptics.light(context);
          tap.again ? widget.onTryAgain?.call() : widget.onLock(pick);
        },
      ),
    );
  }

  static String _nameOf(VoteChoice choice, List<NightSeat> seats) =>
      seats.where((s) => s.id == choice.playerId).firstOrNull?.name ??
      VoteCopy.noOneInLine;
}
