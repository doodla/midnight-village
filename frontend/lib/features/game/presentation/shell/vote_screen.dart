import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/haptics.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/night/night_pick.dart';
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
import '../end/end_board_art.dart';
import '../live_game.dart';
import '../stage_seconds.dart';
import 'pending_names.dart';
import 'vote_rows.dart';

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
class VoteScreen extends ConsumerStatefulWidget {
  const VoteScreen({super.key, required this.game, required this.gameId});

  /// The game as the shell has it (`/me/` with this phone's taps on it).
  final LiveGame game;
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
    final me = widget.game.me;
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
      notSent: widget.game.unsent.contains(OutboxLane.vote),
      onTryAgain: () => unawaited(_notifier.retry(OutboxLane.vote)),
      gone: PendingNames.goneOf(me, widget.game.presence),
    );
  }
}

/// 09 Vote (Shadow paper; the first-time play spec, 09): the clock banner,
/// "Who dies today?"; on the board every player as a slip of paper in seat
/// order ([VoteRows], [VoteSlip]), its own never listed, and "No one" last.
/// None is picked until a tap; the pick lifts and wears the paper mark, a tap
/// on another moves it. On the cobbles the one plaque: "Pick a name" in the
/// kit's locked form while there is no pick (a tap nudges the slips), then
/// "Vote for {name}" in amber. Given, the row turns dried-blood red with a
/// seal stamped on its sigil (owner, 22 November 2026: "red row and seal")
/// and the plaque rests as a check and how many have voted (this phone's
/// own counted at once). At the board's foot, over the plaque, every
/// player's name tag ([PendingNames]), in seat order: lifted, named, for each
/// still to vote, a green seal for each vote given, never whom anyone chose;
/// while they say it the plaque has no count. Every other row stays a
/// button: a tap lifts it, nothing is sent, and the plaque says "Change to
/// {name}"; given,
/// the seal moves there. A tap on the sealed row puts the change down. In a
/// first vote the slips nudge once, in a wave. A pick ticks and a vote
/// knocks ([OpenDay]: the vote is the day's, whatever its sky).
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
    this.notSent = false,
    this.onTryAgain,
    this.gone = const {},
  });

  final GameMe me;

  /// The players who left while the table waited (`PendingNames.goneOf`).
  final Set<int> gone;

  /// What the clock counts down; null: the vote has no deadline (no number).
  final Countdown? clock;

  /// A slip tapped before the vote is given: pick it.
  final ValueChanged<VoteChoice> onPick;

  /// "Vote for {name}" or "Change to {name}" tapped, with the row picked.
  final ValueChanged<VoteChoice> onLock;

  /// Whether a tap would be taken now (the vote is on): a declined tap makes
  /// no tick and no knock.
  final bool Function() accepts;

  /// The last pick or vote got no answer: "Not sent." with [onTryAgain].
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

class _VoteViewState extends State<VoteView> {
  /// A tap on "Pick a name" nudges the slips again.
  final _replay = CueReplay();

  /// The row picked after the vote was given, not yet given; this screen's
  /// alone (nothing is sent until "Change to {name}").
  VoteChoice? _changing;

  @override
  void didUpdateWidget(VoteView old) {
    super.didUpdateWidget(old);
    if (old.me.myVote != widget.me.myVote) _changing = null;
  }

  void _picked(VoteChoice choice) {
    final vote = widget.me.myVote;
    if (vote == null || !vote.locked) {
      widget.onPick(choice);
      return;
    }
    setState(() => _changing = choice == vote.choice ? null : choice);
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
    final vote = me.myVote;
    final given = vote != null && vote.locked ? vote.choice : null;
    bool onBoard(VoteChoice? choice) =>
        choice != null &&
        (choice.playerId == null || others.any((s) => s.id == choice.playerId));
    final changing = _changing, mine = vote?.choice;
    final pick = onBoard(changing) ? changing : (onBoard(mine) ? mine : null);
    final progress = me.progress;
    final Words? count = progress == null || PendingNames.shows(me)
        ? null
        : VoteCopy.progress.fill({'d': progress.done, 'n': progress.needed});
    return OpenDay(
      child: ScreenFrame(
        ground: GroundKind.night,
        dress: Dress.paper,
        bleed: true,
        topSlot: ClockBanner(title: VoteCopy.headline, countdown: widget.clock),
        fitsHeight: true,
        minBodyHeight: PendingNames.leastBody(context, me, size: TagSize.small),
        foot: SquareFoot(
          notice: widget.notSent && widget.onTryAgain != null
              ? Notice(
                  message: BannerCopy.notSent,
                  action: BannerCopy.tryAgain,
                  onAction: widget.onTryAgain,
                )
              : null,
          action: _plaque(count, others, pick, given),
        ),
        body: LayoutBuilder(
          builder: (context, box) {
            final size = PendingNames.sizeIn(
              box.maxHeight,
              (size) => PendingNames.leastBody(context, me, size: size),
            );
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
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                Space.md,
                                Space.md,
                                Space.md,
                                Space.md,
                              ),
                              child: TeachOnce(
                                cue: Cue.voteLock,
                                replay: _replay,
                                builder: (context, teaching) => VoteRows(
                                  seats: others,
                                  practice: me.practiceIds,
                                  pick: pick,
                                  sealed: given,
                                  nudge: teaching && given == null,
                                  onPick: _picked,
                                  accepts: widget.accepts,
                                ),
                              ),
                            ),
                          ),
                          if (PendingNames.shows(me))
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                Space.sm,
                                0,
                                Space.sm,
                                Space.md,
                              ),
                              child: PendingNames(
                                me,
                                gone: widget.gone,
                                keepsRoom: false,
                                size: size,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// The one plaque: what unlocks it, the vote, the change, or the vote at
  /// rest (a check and the count, or "Voted" while the tags over it say
  /// the count; no button: the seal is the row's).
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
      );
    }
    if (pick == null) {
      return PrimaryButton.locked(
        label: VoteCopy.pickName,
        detail: count,
        roomForDetail: true,
        onLockedTap: _replay.replay,
      );
    }
    final name = pick.playerId == null
        ? VoteCopy.noOneInLine
        : others.firstWhere((s) => s.id == pick.playerId).name;
    final words = given == null ? VoteCopy.voteFor : VoteCopy.changeTo;
    // Under the frame (and [OpenDay]), where a knock is allowed.
    return Builder(
      builder: (context) => PrimaryButton(
        label: words.fill({'name': name}),
        detail: count,
        roomForDetail: true,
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
