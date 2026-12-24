import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/haptics.dart';
import '../../../../design_system/feel/made_ahead.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/night/night_pick.dart';
import '../../../../design_system/skin/skin.dart';
import '../../../../design_system/primitives/name_tag.dart';
import '../../../../design_system/primitives/notice.dart';
import '../../../../design_system/primitives/primary_button.dart';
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
import '../../domain/vote_table.dart';
import '../end/end_board_art.dart';
import '../live_game.dart';
import '../stage_seconds.dart';
import 'vote_rows.dart';
import 'waiting_tags.dart';

export 'vote_rows.dart';

/// 09 Vote, wired to the server: [VoteView] fed from `/me/` (with this
/// phone's taps on it), the clock counting to the stage's deadline
/// ([stageCountdown]: a second going by redraws the clock alone). A tap on a
/// slip is a pick and "Vote for {name}" gives it, both through the game's
/// outbox (one lane, so the vote goes after the picks before it); "Change to
/// {name}" gives it again. A restart opens on `/me/`'s own `my_vote`. The
/// first vote the server takes teaches the slips' nudge away. The vote ends
/// on the server (every vote given, or its deadline); this screen never
/// decides it.
///
/// Made ahead, during the talk ([VoteScreen.ahead]), it is drawn from the
/// table's public names and asks for nothing. Opened before the vote's own
/// `/me/` is here, it takes a pick at once and no vote yet
/// ([VoteView.opening]).
class VoteScreen extends ConsumerStatefulWidget {
  const VoteScreen({
    super.key,
    required LiveGame this.game,
    required this.gameId,
  }) : opening = null;

  VoteScreen.ahead(VoteAhead this.opening, {super.key})
    : game = null,
      gameId = opening.gameId;

  /// The game as the shell has it (`/me/` with this phone's taps on it).
  final LiveGame? game;
  final VoteAhead? opening;
  final String gameId;

  @override
  ConsumerState<VoteScreen> createState() => _VoteScreenState();
}

class _VoteScreenState extends ConsumerState<VoteScreen> {
  LiveGameNotifier get _notifier =>
      ref.read(liveGameProvider(widget.gameId).notifier);

  /// The server has this phone's vote: answered (taken, or a 409 that it
  /// was given already), or `/me/` says so.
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
    final game = widget.game;
    if (game == null) {
      return VoteView(
        me: widget.opening!,
        clock: null,
        opening: true,
        onPick: (_) {},
        onLock: (_) => unawaited(_notifier.refresh()),
      );
    }
    final me = game.me;
    return VoteView(
      me: me,
      clock: stageCountdown(
        _notifier,
        deadline: me.deadline,
        startedAt: me.stageStartedAt,
      ),
      onPick: (choice) => unawaited(_notifier.pickVote(choice.playerId)),
      onLock: (choice) => unawaited(_notifier.lockVote(choice.playerId)),
      accepts: () => _notifier.voteDeclined == null,
      notSent: game.unsent.contains(OutboxLane.vote),
      onTryAgain: () => unawaited(_notifier.retry(OutboxLane.vote)),
    );
  }
}

/// 09 Vote (Shadow paper; the first-time play spec, 09): the clock banner, "Who
/// dies today?"; on the board every player as a slip of paper in seat order
/// ([VoteRows], [VoteSlip]), its own never listed, and "No one" last. None is
/// picked until a tap; the pick lifts and wears the paper mark, a tap on
/// another moves it. On the cobbles the one plaque: "Pick a name" in the kit's
/// locked form while there is no pick (a tap nudges the slips), then "Vote for
/// {name}" in amber. Given, the row turns dried-blood red with a seal stamped
/// on its sigil (owner, 22 November 2026: "red row and seal") and the plaque
/// rests as a check and how many have voted (this phone's own counted at once;
/// the count is under the plaque's words in every other state). A player still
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
/// It takes plain data and callbacks: [me] is `/me/` with this phone's taps
/// on it (its own [GameMe.myVote]).
class VoteView extends StatefulWidget {
  const VoteView({
    super.key,
    required this.me,
    required this.clock,
    required this.onPick,
    required this.onLock,
    this.accepts = VoteRows.defaultAccepts,
    this.opening = false,
    this.notSent = false,
    this.onTryAgain,
  });

  final VoteTable me;

  /// What the clock counts down; null: the vote has no deadline (no number).
  final Countdown? clock;

  /// A slip tapped before the vote is given: pick it.
  final ValueChanged<VoteChoice> onPick;

  /// "Vote for {name}" or "Change to {name}" tapped, with the row picked.
  final ValueChanged<VoteChoice> onLock;

  /// Whether a tap would be taken now (the vote is on): a declined tap makes
  /// no tick and no knock.
  final bool Function() accepts;

  /// The vote is on and its own `/me/`, whose stage every request names, is
  /// not here yet. A pick is this screen's own until it comes, then goes to
  /// [onPick]; no vote is given: the plaque names the pick, locked, and a tap
  /// on it is [onLock]'s, to ask for the `/me/` again.
  final bool opening;

  /// The last pick or vote got no answer: "Not sent." with [onTryAgain].
  final bool notSent;
  final VoidCallback? onTryAgain;

  /// The players this phone may vote for: exactly `/me/`'s `vote_targets`
  /// (the server sends it in every vote), in seat order. The phone holds no
  /// rule of its own.
  static List<NightSeat> votable(VoteTable me) {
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

  /// The row picked and not sent, this screen's alone: after the vote was
  /// given (until "Change to {name}"), or before its `/me/` was here
  /// ([VoteView.opening]).
  VoteChoice? _own;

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
    if (old.me.myVote != widget.me.myVote) _own = null;
    if (old.opening && !widget.opening) _sendOwn();
  }

  void _sendOwn() {
    if (_own case final own? when _onBoard(own)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _own == own) widget.onPick(own);
      });
    }
  }

  bool _onBoard(VoteChoice? choice) =>
      choice != null &&
      (choice.playerId == null ||
          VoteView.votable(widget.me).any((s) => s.id == choice.playerId));

  void _picked(VoteChoice choice) {
    if (widget.opening) {
      setState(() => _own = choice);
      return;
    }
    final vote = widget.me.myVote;
    if (vote == null || !vote.locked) {
      widget.onPick(choice);
      return;
    }
    setState(() => _own = choice == vote.choice ? null : choice);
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
    final vote = me.myVote;
    final given = vote != null && vote.locked ? vote.choice : null;
    final mine = vote?.choice;
    final pick = _onBoard(_own) ? _own : (_onBoard(mine) ? mine : null);
    final tags = _tagsOf(context, others, voted: given != null);
    final progress = me.progress;
    final Words? count = progress == null
        ? null
        : VoteCopy.progress.fill({'d': progress.done, 'n': progress.needed});
    final hidden = AheadScope.hidden(context);
    // The end board's art, read and decoded while the vote is up, so the
    // board opens on its sky, banner, roof and lantern.
    return OnceShown(
      then: EndBoardArt.warm,
      child: OpenDay(
        child: ScreenFrame(
          ground: GroundKind.night,
          dress: Dress.paper,
          bleed: true,
          topSlot: ClockBanner(
            title: VoteCopy.headline,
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
              action: _plaque(count, others, pick, given),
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
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(
                              Space.md,
                              Space.md,
                              Space.md,
                              Space.md,
                            ),
                            child: AheadPart(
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
                                  nudge: teaching && given == null && !hidden,
                                  onPick: _picked,
                                  accepts: widget.accepts,
                                  // A line that comes and goes is no reason.
                                  onFits: widget.notSent ? null : _fits,
                                ),
                              ),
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
    final name = pick.playerId == null
        ? VoteCopy.noOneInLine
        : others.firstWhere((s) => s.id == pick.playerId).name;
    final words = given == null ? VoteCopy.voteFor : VoteCopy.changeTo;
    if (widget.opening) {
      return PrimaryButton.locked(
        label: words.fill({'name': name}),
        detail: count,
        roomForDetail: true,
        roomForMark: true,
        onLockedTap: () => widget.onLock(pick),
      );
    }
    // Under the frame (and [OpenDay]), where a knock is allowed.
    return Builder(
      builder: (context) => PrimaryButton(
        label: words.fill({'name': name}),
        detail: count,
        roomForDetail: true,
        roomForMark: true,
        onPressed: () {
          // A light knock on the tap, not on the answer, and none for a tap
          // the phone declines.
          if (widget.accepts()) Haptics.light(context);
          widget.onLock(pick);
        },
      ),
    );
  }
}
