import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../design_system/copy/copy.dart';
import '../../../../../design_system/feel/haptics.dart';
import '../../../../../design_system/feel/phase_change.dart';
import '../../../../../design_system/night/night_story.dart';
import '../../../../../design_system/primitives/hold_to_reveal.dart';
import '../../../../../design_system/primitives/name_tag.dart' show TagState;
import '../../../../../design_system/primitives/notice.dart';
import '../../../../../design_system/primitives/primary_button.dart';
import '../../../../../design_system/primitives/screen_frame.dart';
import '../../../../../design_system/primitives/waiting_sign.dart' as sign;
import '../../../../../design_system/skin/dress.dart';
import '../../../../../design_system/skin/ground.dart';
import '../../../../../design_system/skin/ground_scope.dart';
import '../../../../../design_system/skin/skin.dart';
import '../../../../../design_system/skin/werewolf_portrait.dart';
import '../../../../../design_system/teach/learned_store.dart';
import '../../../data/stage_requests.dart';
import '../../../domain/game_me.dart';
import '../../end/end_board_art.dart';
import '../../live_game.dart';
import '../../stage_seconds.dart';
import '../talk_square.dart';
import '../vote_screen.dart' show VoteView;
import '../waiting_tags.dart';
import '../../../../../design_system/standin/standin_layout.dart';
import 'standin_middle.dart';
import '../../../../../design_system/standin/standin_paint.dart';
import '../../../../../design_system/standin/standin_rope.dart';
import '../../../../../design_system/standin/standin_sign.dart';

/// The stand-in's layout for this phone at [me]'s table.
StandinLayout standinLayoutOf(BuildContext context, GameMe me) => StandinLayout(
  MediaQuery.sizeOf(context),
  MediaQuery.devicePixelRatioOf(context),
  others: [
    for (final seat in me.seats)
      if (seat.id != me.playerId) seat,
  ],
  piles: pilesOf(me.deck),
);

/// 08 and 09 as one board that stays up (`BOARD_STANDIN`): the picture, the
/// signs and the names are the same widgets from the talk to the vote. Only
/// the middle (the role cards or the rope), the head and the button are one
/// phase's own. Rough, and only for measuring: see [boardStandin].
class StandinBoard extends ConsumerStatefulWidget {
  const StandinBoard({
    super.key,
    required this.gameId,
    required this.game,
    required this.vote,
    required this.failing,
    required this.onRetry,
  });

  final String gameId;

  /// The game as the shell has it, which may still be of the phase before:
  /// the board's names are drawn from it, nothing else.
  final LiveGame? game;

  /// 09, else 08.
  final bool vote;
  final bool failing;
  final VoidCallback onRetry;

  @override
  ConsumerState<StandinBoard> createState() => StandinBoardState();
}

class StandinBoardState extends ConsumerState<StandinBoard> {
  final pictures = StandinPictures();

  StandinLayout? _layout;
  var _places = const <Offset>[];
  Widget? _board;

  /// The row picked after the vote was given, not yet given.
  VoteChoice? _changing;

  /// "My night" is held.
  var _held = false;

  LiveGameNotifier get _notifier =>
      ref.read(liveGameProvider(widget.gameId).notifier);

  /// The game while it is this phase's own.
  LiveGame? get _now {
    final phase = widget.vote ? GamePhase.voting : GamePhase.discussion;
    return widget.game?.me.phase == phase ? widget.game : null;
  }

  @override
  void initState() {
    super.initState();
    if (widget.vote) _warmEnd();
  }

  @override
  void didUpdateWidget(StandinBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.vote && !oldWidget.vote) {
      _held = false;
      _warmEnd();
    }
    if (oldWidget.game?.me.myVote != widget.game?.me.myVote) _changing = null;
  }

  @override
  void dispose() {
    pictures.dispose();
    super.dispose();
  }

  void _warmEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) EndBoardArt.warm(context);
  });

  /// The layout for this phone and table, kept while they are the same.
  StandinLayout _layoutOf(BuildContext context, GameMe me) {
    final next = standinLayoutOf(context, me);
    final last = _layout;
    if (last != null &&
        last.size == next.size &&
        last.ratio == next.ratio &&
        listEquals(
          [for (final seat in last.others) (seat.id, seat.name)],
          [for (final seat in next.others) (seat.id, seat.name)],
        ) &&
        listEquals(last.piles, next.piles)) {
      return last;
    }
    final style = next.nameStyle(context.skin);
    _places = next.signsWith(style.fontSize! * style.height!);
    pictures.ask(
      next.art(context.skin, WerewolfPortraitScope.of(context)),
      createLocalImageConfiguration(context),
    );
    _board = RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: BoardPaint(pictures, next.slices),
      ),
    );
    return _layout = next;
  }

  static bool _lockTaken(LiveGame game) {
    final item = game.outbox.current(OutboxLane.vote);
    final request = item?.request;
    return item?.leg == Leg.confirming &&
            request is VoteRequest &&
            request.lock ||
        (game.server.myVote?.locked ?? false);
  }

  void _pick(VoteChoice choice) {
    final vote = widget.game?.me.myVote;
    if (vote == null || !vote.locked) {
      unawaited(_notifier.pickVote(choice.playerId));
      return;
    }
    setState(() => _changing = choice == vote.choice ? null : choice);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(liveGameProvider(widget.gameId), (_, next) {
      final game = next.value;
      if (widget.vote && game != null && _lockTaken(game)) {
        ref.read(learnedCuesProvider.notifier).learn(Cue.voteLock);
      }
    });
    return DressScope(
      dress: Dress.paper,
      child: FrameMark(
        child: OpenDay(
          child: GroundScope(
            ground: GroundKind.night,
            child: Material(
              type: MaterialType.transparency,
              child: Builder(builder: _stage),
            ),
          ),
        ),
      ),
    );
  }

  Widget _stage(BuildContext context) {
    final me = widget.game?.me;
    if (me == null) {
      return ColoredBox(
        color: context.skin.parts.boardFelt,
        child: Center(
          child: sign.Waiting(
            failing: widget.failing,
            onRetry: widget.onRetry,
            centred: true,
          ),
        ),
      );
    }
    final layout = _layoutOf(context, me);
    final now = _now;
    final current = now?.me;
    final skin = context.skin;
    final targets = widget.vote && current != null
        ? {for (final seat in VoteView.votable(current)) seat.id}
        : const <int>{};
    final vote = widget.vote ? current?.myVote : null;
    final given = vote != null && vote.locked ? vote.choice : null;
    final pick = widget.vote ? _changing ?? vote?.choice : null;
    final picked = layout.others.indexWhere((s) => s.id == pick?.playerId);
    final style = layout.nameStyle(skin).copyWith(color: skin.paper.text);
    final givenStyle = style.copyWith(color: skin.paper.onDanger);
    final loose = now != null && widget.vote;
    return Stack(
      fit: StackFit.expand,
      children: [
        ChangePart(
          name: ScreenPart.board,
          child: Stack(
            fit: StackFit.expand,
            children: [
              KeyedSubtree(key: const ValueKey('board'), child: _board!),
              if (!widget.vote)
                TalkCards(
                  key: const ValueKey('cards'),
                  layout: layout,
                  pictures: pictures,
                )
              else ...[
                VoteCoil(
                  key: const ValueKey('coil'),
                  layout: layout,
                  pictures: pictures,
                  own: me.seats
                      .where((s) => s.id == me.playerId)
                      .firstOrNull
                      ?.token
                      ?.index,
                  out: picked >= 0,
                  picked: pick == VoteChoice.noOne,
                  given: given != null,
                  givenNoOne: given == VoteChoice.noOne,
                  onNoOne: loose ? () => _pick(VoteChoice.noOne) : null,
                ),
                if (picked >= 0)
                  StandinRope(
                    key: const ValueKey('rope'),
                    layout: layout,
                    pictures: pictures,
                    to: _places[picked],
                    side: layout.sideOf(picked),
                    given: given == pick,
                  ),
              ],
              RepaintBoundary(
                key: const ValueKey('signs'),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    for (final (i, seat) in layout.others.indexed)
                      StandinSign(
                        key: ValueKey(seat.id),
                        seat: seat,
                        layout: layout,
                        at: _places[i],
                        side: layout.sideOf(i),
                        style: given?.playerId == seat.id && given != null
                            ? givenStyle
                            : style,
                        pictures: pictures,
                        paper: given?.playerId == seat.id && given != null
                            ? skin.paper.danger
                            : skin.paper.ground,
                        state: current == null
                            ? TagState.plain
                            : Waiting.stateOf(current, seat.id),
                        picked: i == picked,
                        onTap: targets.contains(seat.id)
                            ? () => _pick(VoteChoice.player(seat.id))
                            : null,
                      ),
                  ],
                ),
              ),
              if (_held) _night(layout, me),
              if (!widget.vote && now != null) _note(layout, me),
              StandinHead(
                key: ValueKey(('head', widget.vote)),
                layout: layout,
                title: widget.vote ? VoteCopy.headline : TalkCopy.headline,
                clock: current == null
                    ? null
                    : stageCountdown(
                        _notifier,
                        deadline: current.deadline,
                        startedAt: current.stageStartedAt,
                      ),
              ),
              if (now == null && widget.failing)
                Center(
                  child: sign.Waiting(
                    failing: true,
                    onRetry: widget.onRetry,
                    centred: true,
                  ),
                ),
            ],
          ),
        ),
        Positioned(
          left: layout.buttonSide,
          right: layout.buttonSide,
          bottom: layout.buttonFoot,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (now != null) ?_notSent(now),
              ChangePart(
                name: ScreenPart.foot,
                child: widget.vote
                    ? _voteButton(layout, current, pick, given)
                    : _talkButton(current),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget? _notSent(LiveGame game) {
    final lane = widget.vote ? OutboxLane.vote : OutboxLane.ready;
    if (!game.unsent.contains(lane)) return null;
    return Notice(
      message: BannerCopy.notSent,
      action: BannerCopy.tryAgain,
      onAction: () => unawaited(_notifier.retry(lane)),
    );
  }

  Widget _talkButton(GameMe? me) {
    if (me == null) return const SizedBox.shrink();
    final progress = me.progress;
    final count = progress == null
        ? null
        : CommonCopy.progress.fill({'d': progress.done, 'n': progress.needed});
    void ready() => unawaited(_notifier.setReady(!(me.ready ?? false)));
    return me.ready ?? false
        ? PrimaryButton.on(
            label: count ?? CommonCopy.readyDone,
            roomForDetail: true,
            roomForMark: true,
            onPressed: ready,
          )
        : PrimaryButton(
            label: TalkCopy.readyToVote,
            detail: count,
            roomForDetail: true,
            roomForMark: true,
            onPressed: ready,
          );
  }

  Widget _voteButton(
    StandinLayout layout,
    GameMe? me,
    VoteChoice? pick,
    VoteChoice? given,
  ) {
    final progress = me?.progress;
    final count = progress == null
        ? null
        : VoteCopy.progress.fill({'d': progress.done, 'n': progress.needed});
    if (given != null && pick == given) {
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
        onLockedTap: () {},
      );
    }
    final name = pick.playerId == null
        ? VoteCopy.noOneInLine
        : layout.others.firstWhere((s) => s.id == pick.playerId).name;
    final words = given == null ? VoteCopy.voteFor : VoteCopy.changeTo;
    return Builder(
      builder: (context) => PrimaryButton(
        label: words.fill({'name': name}),
        detail: count,
        roomForDetail: true,
        roomForMark: true,
        onPressed: () {
          if (_notifier.voteDeclined == null) Haptics.light(context);
          unawaited(_notifier.lockVote(pick.playerId));
        },
      ),
    );
  }

  /// "My night", sealed: held, the night is on the board.
  Widget _note(StandinLayout layout, GameMe me) => Positioned(
    key: const ValueKey('note'),
    left: 0,
    right: 0,
    top: layout.noteTop,
    height: layout.note,
    child: Center(
      child: HoldToReveal(
        away: true,
        target: TalkCopy.myNight,
        face: me.report.myNight,
        onRevealChanged: (shown) {
          setState(() => _held = shown);
          if (shown) unawaited(_notifier.acknowledgeNightResults());
        },
        onRevealed: () => unawaited(
          ref.read(learnedCuesProvider.notifier).learn(Cue.myNight),
        ),
        cover: ExcludeSemantics(
          child: NightNote(
            layout: layout,
            pictures: pictures,
            own: me.seats
                .where((s) => s.id == me.playerId)
                .firstOrNull
                ?.token
                ?.index,
          ),
        ),
      ),
    ),
  );

  Widget _night(StandinLayout layout, GameMe me) => Positioned(
    key: const ValueKey('night'),
    left: layout.clothSide,
    right: layout.clothSide,
    top: layout.top,
    bottom: layout.size.height - layout.noteTop,
    child: ColoredBox(
      color: context.skin.parts.boardFelt,
      child: MyNightPanel(story: NightStory.of(me.report)),
    ),
  );
}
