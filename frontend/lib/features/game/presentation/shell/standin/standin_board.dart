import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../design_system/copy/copy.dart';
import '../../../../../design_system/feel/haptics.dart';
import '../../../../../design_system/feel/phase_change.dart';
import '../../../../../design_system/night/night_story.dart';
import '../../../../../design_system/primitives/art_precache.dart';
import '../../../../../design_system/primitives/countdown.dart';
import '../../../../../design_system/primitives/hold_to_reveal.dart';
import '../../../../../design_system/primitives/name_tag.dart' show TagState;
import '../../../../../design_system/primitives/notice.dart';
import '../../../../../design_system/primitives/primary_button.dart';
import '../../../../../design_system/primitives/screen_frame.dart';
import '../../../../../design_system/primitives/waiting_sign.dart' as sign;
import '../../../../../design_system/skin/art_set.dart';
import '../../../../../design_system/skin/card_back_scope.dart';
import '../../../../../design_system/skin/dress.dart';
import '../../../../../design_system/skin/ground.dart';
import '../../../../../design_system/skin/ground_scope.dart';
import '../../../../../design_system/skin/skin.dart';
import '../../../../../design_system/skin/werewolf_portrait.dart';
import '../../../../../design_system/standin/standin_art.dart';
import '../../../../../design_system/standin/standin_end.dart';
import '../../../../../design_system/standin/standin_layout.dart';
import '../../../../../design_system/standin/standin_paint.dart';
import '../../../../../design_system/standin/standin_rope.dart';
import '../../../../../design_system/standin/standin_sign.dart';
import '../../../domain/game_me.dart';
import '../../../domain/game_outcome.dart';
import '../talk_square.dart';
import '../vote_screen.dart' show VoteView;
import '../waiting_tags.dart';
import 'standin_middle.dart';

StandinLayout standinLayoutOf(BuildContext context, GameMe me) => StandinLayout(
  MediaQuery.sizeOf(context),
  MediaQuery.devicePixelRatioOf(context),
  others: [
    for (final seat in me.seats)
      if (seat.id != me.playerId) seat,
  ],
  piles: pilesOf(me.deck),
);

/// What a touch on the board asks for, and the time left: the live game's
/// (`StandinLive`) or the samples' (`StandinDemo`).
abstract interface class StandinActions {
  void pick(int? playerId);
  void give(int? playerId);
  void ready({required bool on});

  /// "My night" is held; it was read.
  void nightShown();
  void nightRead();

  /// The last touch that never reached the server.
  void sendAgain();
  Future<void> again();
  Countdown? clockOf(GameMe me);
}

/// The night, the talk, the vote and the end as one board that stays up
/// (`BOARD_STANDIN`): the picture, the signs and the names are the same
/// widgets through all of them, and the phase is only told to it. Only the
/// middle (the role cards, the rope, the end's cards), the head and the button
/// are one phase's own. It knows no screen, no server and no provider. Rough,
/// and only for measuring: see [boardStandin].
class StandinBoard extends StatefulWidget {
  const StandinBoard({
    super.key,
    required this.phase,
    required this.me,
    required this.outcome,
    required this.unsent,
    required this.failing,
    required this.onRetry,
    required this.actions,
  });

  final StandinPhase phase;

  /// The game as this phone has it, which may still be of the phase before:
  /// the board's names are drawn from it, nothing else.
  final GameMe? me;

  /// The results the server sent; null until they are here.
  final GameOutcome? outcome;

  /// A touch of this phase never reached the server.
  final bool unsent;
  final bool failing;
  final VoidCallback onRetry;
  final StandinActions actions;

  @override
  State<StandinBoard> createState() => StandinBoardState();
}

class StandinBoardState extends State<StandinBoard> {
  final pictures = StandinPictures();

  StandinLayout? _layout;
  var _places = const <Offset>[];
  var _cards = const <Rect>[];

  /// The row picked after the vote was given, not yet given.
  VoteChoice? _changing;

  /// The vote as it was when it ended: the results' `/me/` has none, and the
  /// rope stands until the end's cards are made.
  MyVote? _voted;

  var _held = false;

  /// The end's cards are made; then its light is up ([_lit]), and they turn.
  var _made = false;

  /// Heard by the rope and the cards alone: the stage is not built again as
  /// the turn begins.
  final _lit = ValueNotifier(false);

  bool get _vote => widget.phase == StandinPhase.vote;
  bool get _end => widget.phase == StandinPhase.end;

  /// This phone's `/me/` while it is this phase's own.
  GameMe? get _now {
    final phase = switch (widget.phase) {
      StandinPhase.night => GamePhase.night,
      StandinPhase.talk => GamePhase.discussion,
      StandinPhase.vote => GamePhase.voting,
      StandinPhase.end => GamePhase.results,
    };
    return widget.me?.phase == phase ? widget.me : null;
  }

  ArtImage get _art => switch (widget.phase) {
    StandinPhase.night => StandinArt.night,
    StandinPhase.end when _made => StandinArt.end,
    _ => StandinArt.board,
  };

  @override
  void initState() {
    super.initState();
    if (_vote || _end) _warmEnd();
  }

  @override
  void didUpdateWidget(StandinBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) {
      _held = false;
      if (_vote) _voted = null;
      if (!_end) _made = _lit.value = false;
      if (_vote || _end && oldWidget.phase != StandinPhase.vote) _warmEnd();
    }
    if (_vote && oldWidget.me?.myVote != widget.me?.myVote) _changing = null;
    if (_now case GameMe(:final myVote?) when _vote) _voted = myVote;
  }

  @override
  void dispose() {
    pictures.dispose();
    _lit.dispose();
    super.dispose();
  }

  /// The end's picture and the cards' back, decoded one at a time while the
  /// vote is up, then held.
  void _warmEnd() => WidgetsBinding.instance.addPostFrameCallback((_) async {
    final layout = _layout;
    if (!mounted) return;
    if (layout == null) return _warmEnd();
    final uses = [
      (StandinArt.end, layout.size),
      (context.cardBack, layout.endBox),
    ];
    final configuration = createLocalImageConfiguration(context);
    await precacheArt(
      uses,
      devicePixelRatio: layout.ratio,
      bundle: DefaultAssetBundle.of(context),
      paced: true,
      stop: () => !mounted,
    );
    if (mounted) pictures.ask(uses, configuration);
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
    _cards = next.endCards(_places);
    pictures.ask([
      (_art, next.size),
      ...next.art(context.skin, WerewolfPortraitScope.of(context)),
    ], createLocalImageConfiguration(context));
    return _layout = next;
  }

  void _pick(VoteChoice choice) {
    final vote = widget.me?.myVote;
    if (vote == null || !vote.locked) {
      widget.actions.pick(choice.playerId);
      return;
    }
    setState(() => _changing = choice == vote.choice ? null : choice);
  }

  @override
  Widget build(BuildContext context) {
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
    final me = widget.me;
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
    final current = _now;
    final skin = context.skin;
    final targets = _vote && current != null
        ? {for (final seat in VoteView.votable(current)) seat.id}
        : const <int>{};
    final vote = _vote
        ? current?.myVote
        : _end
        ? _voted
        : null;
    final given = vote != null && vote.locked ? vote.choice : null;
    final pick = (_vote ? _changing : null) ?? vote?.choice;
    final picked = layout.others.indexWhere((s) => s.id == pick?.playerId);
    final style = layout.nameStyle(skin).copyWith(color: skin.paper.text);
    final givenStyle = style.copyWith(color: skin.paper.onDanger);
    final loose = current != null && _vote;
    return Stack(
      fit: StackFit.expand,
      children: [
        ChangePart(
          name: ScreenPart.board,
          child: Stack(
            fit: StackFit.expand,
            children: [
              StandinLight(
                key: const ValueKey('board'),
                pictures: pictures,
                slices: layout.slices,
                art: _art,
                onLit: () => _lit.value = _end,
              ),
              if (widget.phase == StandinPhase.talk)
                TalkCards(
                  key: const ValueKey('cards'),
                  layout: layout,
                  pictures: pictures,
                )
              else if (_vote || _end)
                RepaintBoundary(
                  key: const ValueKey('line'),
                  child: ValueListenableBuilder(
                    valueListenable: _lit,
                    builder: (context, lit, line) =>
                        lit ? const SizedBox.shrink() : line!,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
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
                    ),
                  ),
                ),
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
              if (_vote || _end)
                RepaintBoundary(
                  key: ObjectKey(layout),
                  child: ValueListenableBuilder(
                    valueListenable: _lit,
                    builder: (context, lit, _) => StandinCards(
                      layout: layout,
                      pictures: pictures,
                      seats: [
                        ...layout.others,
                        for (final seat in me.seats)
                          if (seat.id == me.playerId) seat,
                      ],
                      boxes: _cards,
                      faces: _end ? _faces : null,
                      go: lit,
                      onReady: () => setState(() => _made = _end),
                    ),
                  ),
                ),
              if (_held) _night(layout, me),
              if (widget.phase == StandinPhase.talk && current != null)
                _note(layout, me),
              StandinHead(
                key: ValueKey(_title),
                layout: layout,
                title: _title,
                clock: current == null || _end
                    ? null
                    : widget.actions.clockOf(current),
              ),
              if (current == null && widget.failing)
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
              if (current != null && widget.unsent)
                Notice(
                  message: BannerCopy.notSent,
                  action: BannerCopy.tryAgain,
                  onAction: widget.actions.sendAgain,
                ),
              ChangePart(
                name: ScreenPart.foot,
                child: switch (widget.phase) {
                  StandinPhase.night => const SizedBox.shrink(),
                  StandinPhase.talk => _talkButton(current),
                  StandinPhase.vote => _voteButton(
                    layout,
                    current,
                    pick,
                    given,
                  ),
                  StandinPhase.end => PrimaryButton(
                    label: EndCopy.playAgain,
                    roomForDetail: true,
                    roomForMark: true,
                    onPressed: () => unawaited(widget.actions.again()),
                  ),
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Map<int, EndFace>? get _faces => widget.outcome == null
      ? null
      : {
          for (final player in widget.outcome!.result.players)
            int.parse(player.id): (
              role: player.finalRole,
              hanged: player.isEliminated,
            ),
        };

  String get _title {
    if (widget.phase == StandinPhase.night) return NightCopy.chooseNone;
    if (widget.phase == StandinPhase.talk) return TalkCopy.headline;
    if (!_made) return VoteCopy.headline;
    final hanged = [
      for (final player in widget.outcome!.result.players)
        if (player.isEliminated) player.displayName,
    ];
    return switch (hanged) {
      [] => EndCopy.nobodyHanged,
      [final one] => EndCopy.hanged.fill({'names': one}),
      _ => EndCopy.hangedCount.fill({'n': hanged.length}),
    };
  }

  Widget _talkButton(GameMe? me) {
    if (me == null) return const SizedBox.shrink();
    final progress = me.progress;
    final count = progress == null
        ? null
        : CommonCopy.progress.fill({'d': progress.done, 'n': progress.needed});
    void ready() => widget.actions.ready(on: !(me.ready ?? false));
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
    return PrimaryButton(
      label: words.fill({'name': name}),
      detail: count,
      roomForDetail: true,
      roomForMark: true,
      onPressed: () => widget.actions.give(pick.playerId),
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
          if (shown) widget.actions.nightShown();
        },
        onRevealed: widget.actions.nightRead,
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
