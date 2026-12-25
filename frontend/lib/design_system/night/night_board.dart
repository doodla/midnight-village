import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/router/back_policy.dart';
import '../copy/copy.dart';
import '../faces/face_content.dart';
import '../feel/foot_guard.dart';
import '../feel/phase_change.dart';
import '../feel/press.dart';
import '../layout/space.dart';
import '../primitives/clock_banner.dart';
import '../primitives/face_down_card.dart';
import '../primitives/fit_line.dart';
import '../primitives/paper_card.dart';
import '../primitives/paper_piece.dart';
import '../skin/dress_style.dart';
import '../primitives/primary_button.dart';
import '../primitives/until_touched.dart';
import '../primitives/screen_frame.dart';
import '../primitives/text_backing.dart';
import '../skin/dress.dart';
import '../skin/skin.dart';
import '../skin/skin_tilt.dart';
import '../skin/skin_type.dart';
import '../teach/cue_wave.dart';
import '../teach/learned_store.dart';
import '../teach/teach_once.dart';
import '../teach/teaching_hold.dart';
import 'board_layout.dart';
import 'choose_prompt.dart';
import 'night_frame.dart';
import 'night_pick.dart';
import 'night_turn.dart';
import 'own_night_card.dart';

part 'night_board_pieces.dart';

/// The night (06), sections 3, 7 and 8 of the first-time play spec.
///
/// - Drawn from [seats]: the other players in seat order, in rows
///   ([BoardLayout]); in front of them the viewer's own card, "You", on its
///   paper place, beside Left, Middle and Right on their strip: the same
///   cards, places, lift and button on every phone, whatever the role.
/// - "You" lies face down, like every card on the board ([OwnNightCard]);
///   holding it shows [face] (the role, what this phone may do, what the night
///   changed), and letting go hides it. The hold ring is on it only on a
///   device that has never held a face, as on 04. Nothing waits on the hold;
///   a tap on "You" picks it at once.
/// - A tap selects a card the prompt's rule can take (lift plus the
///   selection's outline) and unselects a chosen one; a card it cannot take
///   does not select. "You" alone (do nothing) is always a choice. The picks
///   are always that, one of the rule's shapes or the start of one, so a
///   slip cannot waste the turn.
/// - The button: "Choose a card" and "Choose 1 more" are locked (a tap
///   replays the wave over the cards), then "Choose {cards}", or "Keep my
///   card" for "You" alone; pressed, it stays down under those words, the
///   picks lifted, and is "Chosen" once the server has them.
/// - A board with nothing to choose ([ChoosePrompt.sleeps]) asks nothing: no
///   button, "Nothing to do" quiet in its place; a tap on a card bobs it
///   (a fidget, cover for anyone who wants it) and picks or sends nothing.
/// - At 0 in the night's second turn, a phone that still owes a choice reads
///   in the title that a moment is left and what is missing, or that the
///   tapped cards count ([held]); the cards and the button work on until the
///   server ends the turn.
/// - One Choose per turn. The board re-arms only when [prompt]'s stage or
///   turn changes ([ChoosePrompt.turn]: the Doppelganger's look giving way
///   to her follow-up), never on the prompt's counts.
/// - What the board shows of its choose is [choose] alone: on its way, or
///   answered and not stored, the button is down; lost it says "Try again";
///   landed, "Chosen"; refused, the board is armed again, the picks still
///   lifted. What the server sends back belongs on a held face; of it the
///   board takes only which cards the turn took ([took]).
///
/// Hidden information: the role reaches the board only as [face], while held,
/// and the prompt's rule only decides what the player's own taps select; the
/// board's layout and motion are the same for every role
/// (test/design_system/night/night_layout_test.dart).
class NightBoard extends ConsumerStatefulWidget {
  const NightBoard({
    super.key,
    required this.seats,
    required this.selfId,
    required this.prompt,
    required this.face,
    this.told = false,
    this.became = false,
    this.took,
    required this.countdown,
    this.extraSeconds = 0,
    required this.onChoose,
    this.onPick,
    this.held = false,
    this.choose = ChooseState.none,
    this.onKeep,
    this.onward,
    this.over = false,
    this.dress,
  });

  /// How the screen is dressed (`ScreenFrame.dress`; null: as the screen
  /// above it): plain is the look the game has today; paper puts the title and
  /// the seconds on a banner and the mood's own village behind the board
  /// instead of a strip of it.
  final Dress? dress;

  /// The dress the live screen has (`dress` null): the one source the test
  /// pages and their sweeps read, never a second constant.
  static const defaultDress = Dress.paper;

  final List<NightSeat> seats;

  /// The viewer's seat.
  final int selfId;

  /// This phone's prompt, read from `/me/`.
  final ChoosePrompt prompt;

  /// What "You" shows while held.
  final FaceContent face;

  /// [face] holds a result to read (`NightReport.toldOn`). When it
  /// turns true on the same turn (the answer to Choose brought it, or the
  /// view the board is kept on at the window's close), the face opens by
  /// itself, once, as a held one shows; the first touch anywhere (or Back)
  /// puts it away. Held again, "You" shows it as before. A board built with
  /// the result already there never opens it.
  final bool told;

  /// [face] is the role the Doppelganger copied (`NightReport.became`). When
  /// it turns true on a board already up, the face opens by itself as for
  /// [told], whatever the turn: her look's answer arms her follow-up too, and
  /// a look that timed out comes with the next window.
  final bool became;

  /// The cards the server says this turn took (`NightReport.tookOn`), read as
  /// a pressed turn's result comes ([told], [became]): where they are not the
  /// picks, the choose came too late, and the board lifts these instead. Null:
  /// not known, the picks stand.
  final Set<NightPick>? took;

  /// Told what the board has to stay up for when the table moves on
  /// ([BoardKeep]); the caller keeps it on its turn for that.
  final ValueChanged<BoardKeep>? onKeep;

  /// The table has moved on under the open card. Null while the turn goes on.
  final BoardOnward? onward;

  /// The board is kept past its turn: it owes nothing any more.
  final bool over;

  /// The stage's countdown, as the server gives it, for the clock banner
  /// (only the clock reads it: a second going by redraws the clock, not the
  /// board); null in a window with no deadline (no number).
  final Countdown? countdown;

  /// What the table gives, past the second turn's 0, to those who still owe
  /// a choice (`GameMe.nightExtraSeconds`); 0: nothing, and no word of it.
  final int extraSeconds;

  /// Sends the picks, in tap order, with the prompt's stage; again for "Try
  /// again". It turns [choose] to [ChooseState.sending] at once. Its answer
  /// teaches the board's cue when [ChooseAnswer.taken], and nothing else.
  final Future<ChooseAnswer> Function(String stage, List<NightPick> picks)
  onChoose;

  /// Told the picks as every tap leaves them, whole or not, with the prompt's
  /// stage. The caller sends them on, and the board shows nothing of that.
  final void Function(String stage, List<NightPick> picks)? onPick;

  /// The server has the [prompt]'s own picks ([ChoosePrompt.picks]).
  final bool held;

  /// How far this turn's choose has come, as the caller holds it.
  final ChooseState choose;

  /// The strip behind the title grows with the height a phone has beyond
  /// [tallPhone], by [stripShare] of it, to at most [stripMost], at a table of
  /// [smallTable] seats.
  static const smallTable = 3;
  static const tallPhone = 700.0;
  static const stripShare = 0.45;
  static const stripMost = 72.0;

  @override
  ConsumerState<NightBoard> createState() => _NightBoardState();
}

class _NightBoardState extends ConsumerState<NightBoard>
    with _NightBoardPieces {
  final _replay = CueReplay();

  /// The clock banner, which a team told at waking and the card a
  /// Doppelganger became never cover.
  @override
  final _clock = GlobalKey();
  @override
  late NightTurn _turn;

  /// A sleeper's idle taps: each card's latest one, which bobs it once.
  final _fidgets = <NightPick, int>{};
  var _taps = 0;

  /// What [NightBoard.onKeep] was last told.
  var _kept = BoardKeep.nothing;

  /// A finger came down on the result while it was up: the board keeps until
  /// it lifts, so the dawn comes after the touch, not under the finger.
  var _lifting = false;

  /// The last layout and what it was worked out from: the board is rebuilt
  /// every second (the countdown) and on every tap, and measures its names
  /// again only when the names, the room, the text or the skin change.
  (_LayoutKey, BoardLayout)? _layout;

  BoardLayout _layoutFor(_LayoutKey key, BoardLayout Function() solve) {
    if (_layout case (final last, final layout) when last == key) {
      return layout;
    }
    final layout = solve();
    _layout = (key, layout);
    return layout;
  }

  NightNews get _news => NightNews(
    prompt: widget.prompt,
    choose: widget.choose,
    told: widget.told,
    became: widget.became,
    took: widget.took,
    held: widget.held,
    onward: widget.onward?.button,
    extraSeconds: widget.extraSeconds,
    over: widget.over,
  );

  @override
  void initState() {
    super.initState();
    _turn = NightTurn(_news);
  }

  @override
  void didUpdateWidget(NightBoard old) {
    super.didUpdateWidget(old);
    final before = _turn;
    _turn = before.hear(_news);
    // This board opens a team told during the turn by itself too.
    if (_turn.isTurnOf(before) && widget.told && !old.told) {
      _turn = _turn.look();
    }
    _guardFoot(before);
  }

  void _tellKeep() {
    final keep = _opened || _lifting
        ? BoardKeep.open
        : _turn.result == TurnResult.coming || _turn.plays
        ? BoardKeep.coming
        : BoardKeep.nothing;
    if (keep == _kept || widget.onKeep == null) return;
    _kept = keep;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _kept == keep) widget.onKeep?.call(keep);
    });
  }

  @override
  void _putAway() {
    if (_opened) setState(() => _turn = _turn.putAway());
  }

  void _fingerDown() {
    if (_opened) _lifting = true;
  }

  void _fingerUp() {
    if (_lifting) setState(() => _lifting = false);
  }

  @override
  void dispose() {
    _replay.dispose();
    super.dispose();
  }

  @override
  void _tap(NightPick pick) {
    if (widget.prompt.sleeps) {
      setState(() => _fidgets[pick] = ++_taps);
      return;
    }
    final before = _turn.picks;
    setState(() => _turn = _turn.tap(pick));
    if (listEquals(_turn.picks, before)) return;
    widget.onPick?.call(widget.prompt.stage, _turn.picks);
  }

  /// [card] bobbing once for its latest idle tap.
  @override
  Widget _fidget(NightPick pick, Widget card) => switch (_fidgets[pick]) {
    final tap? => CueWave(
      key: ValueKey(tap),
      play: true,
      index: 0,
      distance: CueWave.boardLift,
      child: card,
    ),
    null => card,
  };

  /// Choose, or "Try again": [pressed] is the turn as the press leaves it.
  Future<void> _send(NightTurn pressed) async {
    setState(() => _turn = pressed);
    final answer = await widget.onChoose(widget.prompt.stage, _turn.picks);
    if (!mounted) return;
    setState(() => _turn = _turn.triedAgain());
    if (answer != ChooseAnswer.taken) return;
    unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.nightChoose));
  }

  String _caption(NightPick pick) => switch (pick) {
    SelfPick() => NightCopy.you,
    CenterPick(:final index) => centerName(index),
    PlayerPick(:final playerId) =>
      widget.seats.firstWhere((s) => s.id == playerId).name,
  };

  /// The title once the clock stands at 0, on a phone that still owes a
  /// choice; null: the turn's own stays.
  String? get _titleAtZero => !_turn.late(zero: true)
      ? null
      : _turn.counts
      ? _turn.picks.length == 1
            ? NightCopy.cardCounts
            : NightCopy.cardsCount
      : _turn.complete
      ? NightCopy.momentLeft
      : [
          NightCopy.momentLeft,
          _turn.picks.isEmpty ? NightCopy.momentNone : NightCopy.momentMore,
        ].join(' ');

  /// What Choose says it does with the picks.
  Words get _asks {
    final kind = widget.prompt.kind;
    final picks = _turn.picks;
    return picks.isEmpty
        // A board built with its choose already on its way.
        ? NightCopy.chooseNone
        : picks.length == 1 && picks.single is SelfPick
        ? kind.pass
        : kind.go.fill({'cards': picks.map(_caption).join(', ')});
  }

  Widget _button() {
    final roomFor = _turn.picks.isEmpty ? null : _asks;
    if (widget.onward case (:final button, title: _)) {
      return _opened
          ? PrimaryButton(
              label: button,
              againNames: true,
              roomFor: roomFor,
              onPressed: _putAway,
            )
          // Touched: the board is on its way out, and asks nothing more.
          : PrimaryButton.done(
              label: button,
              againNames: true,
              roomFor: roomFor,
            );
    }
    if (widget.prompt.sleeps) {
      return const PrimaryButton.done(
        label: NightCopy.nothingToDo,
        againNames: true,
      );
    }
    return switch (_turn.step) {
      TurnStep.chosen => PrimaryButton.done(
        label: NightCopy.chosen,
        againNames: true,
        roomFor: roomFor,
      ),
      TurnStep.idle ||
      TurnStep.picking when !_turn.complete => PrimaryButton.locked(
        label: _turn.picks.isEmpty
            ? NightCopy.chooseNone
            : NightCopy.chooseMore,
        onLockedTap: _replay.replay,
        slot: true,
        againNames: true,
      ),
      final step => PrimaryButton(
        label: _asks,
        againNames: true,
        tap: switch (step) {
          TurnStep.lost => ButtonTap.lost,
          TurnStep.sending when _turn.again => ButtonTap.sendingAgain,
          TurnStep.sending => ButtonTap.sending,
          _ => ButtonTap.rest,
        },
        onPressed: () => unawaited(
          _send(step == TurnStep.lost ? _turn.tryAgain() : _turn.choose()),
        ),
        rises: true,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    _tellKeep();
    final board = DressScope(
      dress: widget.dress ?? NightBoard.defaultDress,
      child: Builder(builder: _screen),
    );
    return Listener(
      onPointerDown: (_) => _fingerDown(),
      onPointerUp: (_) => _fingerUp(),
      onPointerCancel: (_) => _fingerUp(),
      child: _withResult(board),
    );
  }

  Widget _screen(BuildContext context) {
    final skin = context.skin;
    final dressed = context.dress.isPaper;
    final type = skin.typography;
    final names = [for (final seat in widget.seats) seat.name];
    final captions = [for (var i = 0; i < 3; i++) centerName(i)];
    final tilt = [
      for (var i = 0; i < 3; i++) skin.tilt.angle(Tilt.scatter(i)).abs(),
    ].reduce(math.max);

    return TeachOnce(
      cue: Cue.nightChoose,
      replay: _replay,
      builder: (context, teaching) {
        var index = 0;
        // A sleeper is not taught to pick: nothing waves at it.
        Widget wave(Widget card) => CueWave(
          play: teaching && !widget.prompt.sleeps,
          index: index++,
          distance: CueWave.boardLift,
          child: card,
        );
        // The board is the screen: under the clock banner, the other
        // seats in balanced rows, and in front of the player their own card
        // on its paper place beside the table's three on their strip.
        return NightFrame(
          clock: _clock,
          title: widget.onward?.title ?? widget.prompt.kind.title,
          titleAtZero: _titleAtZero,
          countdown: widget.countdown,
          stripExtra: _stripExtra(context),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, room) {
                    // The wave runs left to right, top to bottom, from 0
                    // each time the board is laid out.
                    index = 0;
                    final layout = _layoutFor(
                      _LayoutKey(
                        names: names,
                        room: room.biggest,
                        scale: MediaQuery.textScalerOf(context).scale(1),
                        type: type,
                        tilt: tilt,
                        plate: dressed ? 2 * FaceDownCard.nameBleed : 0,
                      ),
                      () => BoardLayout.solve(
                        others: widget.seats.length - 1,
                        names: names,
                        you: NightCopy.you,
                        captions: captions,
                        room: room.biggest,
                        nameStyle: type.nameSmall,
                        captionStyle: type.caption,
                        scaler: MediaQuery.textScalerOf(context),
                        tilt: tilt,
                        plate: dressed ? 2 * FaceDownCard.nameBleed : 0,
                        labelBleed: dressed
                            ? context.skin.parts.backingBleed.dy
                            : 0,
                      ),
                    );
                    return _board(layout, room.biggest, wave);
                  },
                ),
              ),
            ],
          ),
          actions: [KeyedSubtree(key: _foot, child: _button())],
        );
      },
    );
  }

  /// A table of three has two cards a row as wide as the phone allows, and on a
  /// tall phone air to spare: the village strip takes some of it (it is only a
  /// picture; nothing a neighbour could read moves).
  double _stripExtra(BuildContext context) {
    if (widget.seats.length != NightBoard.smallTable) return 0;
    final height = MediaQuery.sizeOf(context).height;
    return ((height - NightBoard.tallPhone) * NightBoard.stripShare).clamp(
      0.0,
      NightBoard.stripMost,
    );
  }
}

/// Where the touch that puts an open card away leads: the words on the button,
/// and the title of the stage running there, whose clock the board counts.
typedef BoardOnward = ({Words button, String title});

/// What a night board has for its player past its turn's window.
enum BoardKeep {
  nothing,

  /// Choose was pressed and its result has not come, or the tapped cards are
  /// played as they lie. The view of the window's close brings it, or shows
  /// that there is none (a pass).
  coming,

  /// A card is open, or the finger that put it away is still down.
  open,
}
