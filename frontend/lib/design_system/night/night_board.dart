import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/router/back_policy.dart';
import '../copy/copy.dart';
import '../faces/face_content.dart';
import '../faces/reading_time.dart';
import '../feel/foot_guard.dart';
import '../feel/phase_change.dart';
import '../feel/press.dart';
import '../layout/space.dart';
import '../primitives/clock_banner.dart';
import '../primitives/face_down_card.dart';
import '../primitives/fit_line.dart';
import '../primitives/sent_tap.dart';
import '../primitives/paper_card.dart';
import '../primitives/paper_mark.dart';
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
import 'night_card.dart';
import 'night_frame.dart';
import 'night_pick.dart';
import 'own_night_card.dart';

part 'night_board_button.dart';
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
///   a tap on "You" picks it at once, or shows it to a phone that has nothing
///   (more) to choose.
/// - A tap selects a card the prompt's rule can take (lift plus the
///   selection's outline) and unselects a chosen one; a card it cannot take
///   does not select. "You" alone (do nothing) is always a choice. The picks
///   are always that, one of the rule's shapes or the start of one, so a
///   slip cannot waste the turn.
/// - The button: "Choose a card" ("Choose 2 cards", "Choose cards") and
///   "Choose 1 more" are locked (a tap replays the wave over the cards), then
///   "Choose {cards}", or "Keep my card" for "You" alone; pressed, it stays
///   down under those words, the picks lifted, and is "Chosen" once the
///   server has them.
/// - A board with nothing to choose ([ChoosePrompt.sleeps]) asks nothing: no
///   button, "Nothing to do" quiet in its place; a tap on a card bobs it
///   (a fidget, cover for anyone who wants it) and picks or sends nothing.
/// - At 0 in the night's second turn, a phone that still owes a choice reads
///   in the title that a moment is left and what is missing; the cards and
///   the button work on until the server ends the turn.
/// - A tapped card counts without Choose: every change of the picks goes to
///   the server ([onPick]), with no sign here. At 0 the title says of a whole
///   pick the server has ([held]) that it counts, and its result opens as
///   after Choose.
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
    this.onPick,
    this.held = false,
    required this.onChoose,
    this.choose = ChooseState.none,
    this.onKeep,
    this.link,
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

  /// Where its open card is, and whether the talk has taken it over: this
  /// board, on its way out, then draws it no more.
  final NightCardLink? link;

  /// The stage's countdown, as the server gives it, for the clock banner
  /// (only the clock reads it: a second going by redraws the clock, not the
  /// board); null in a window with no deadline (no number).
  final Countdown? countdown;

  /// `GameMe.nightExtraSeconds`; 0: nothing, and no word of it.
  final int extraSeconds;

  /// Hears the picks each time a tap changes them, whole or not. What the
  /// server has of them comes back as [ChoosePrompt.picks]: until the first
  /// tap here (a page opened again) those lie on the board.
  final void Function(String stage, List<NightPick> picks)? onPick;

  /// The server has [ChoosePrompt.picks] as they stand.
  final bool held;

  /// Sends the picks, in tap order, with the prompt's stage; again for "Try
  /// again". It turns [choose] to [ChooseState.sending] at once. Its answer
  /// teaches the board's cue when [ChooseAnswer.taken], and nothing else.
  final Future<ChooseAnswer> Function(String stage, List<NightPick> picks)
  onChoose;

  /// How far this turn's choose has come, as the caller holds it.
  final ChooseState choose;

  /// The strip behind the title grows by [stripShare] of the height beyond
  /// [tallPhone], to at most [stripMost], at a table of [smallTable] seats.
  static const smallTable = 3;
  static const tallPhone = 700.0;
  static const stripShare = 0.45;
  static const stripMost = 72.0;

  @override
  ConsumerState<NightBoard> createState() => _NightBoardState();
}

class _NightBoardState extends ConsumerState<NightBoard>
    with _NightBoardPieces, SentTap, _NightBoardButton {
  @override
  final _replay = CueReplay();

  /// The clock banner, which a team told at waking and the card a
  /// Doppelganger became never cover.
  @override
  final _clock = GlobalKey();
  @override
  var _picks = <NightPick>[];

  /// A sleeper's idle taps: each card's latest one, which bobs it once.
  final _fidgets = <NightPick, int>{};
  var _taps = 0;

  /// A tap or Choose was made here this turn: the picks are this board's.
  var _touched = false;

  /// Choose was pressed here this turn, its result still to come.
  var _awaiting = false;

  /// This turn's result has come.
  var _heard = false;

  @override
  bool get _counts => _picking && widget.prompt.picks != null;

  /// A whole pick lies here unconfirmed: the turn's end may play it.
  bool get _mayPlay => _counts && !_heard && widget.prompt.rule.fits(_picks);

  /// Whether the server did something for this turn, as its result says.
  bool? _done;

  /// The server has this turn's choose, as far as this phone knows.
  @override
  bool get _chosen => switch (widget.choose) {
    ChooseState.landed => true,
    ChooseState.none => _done ?? widget.prompt.used,
    ChooseState.sending || ChooseState.lost || ChooseState.notStored => false,
  };

  /// Pressed, and not settled yet: the picks stand.
  @override
  bool get _onItsWay => switch (widget.choose) {
    ChooseState.sending || ChooseState.lost || ChooseState.notStored => true,
    ChooseState.none || ChooseState.landed => false,
  };

  /// What [NightBoard.onKeep] was last told.
  var _kept = BoardKeep.nothing;

  /// The result is up by itself, until a touch.
  @override
  var _opened = false;

  /// A sleeper, or who has chosen, looks at their own card after a tap on it
  /// (a sleeper's button does it too):
  /// it covers by itself once it was read ([ReadingTime]) or at a tap; a
  /// finger resting on it keeps it. It keeps no board up, and nobody waits
  /// for it: the talk takes it over ([BoardKeep.looks]).
  @override
  var _peeked = false;
  Timer? _covers;

  /// Runs while a touch is still meant for the card that covered itself.
  Timer? _late;
  var _resting = false;

  /// The card shows, in whatever way.
  @override
  var _showing = false;

  @override
  void _shows(bool shown) {
    if (!shown) _putAway();
    void show() {
      if (mounted && shown != _showing) setState(() => _showing = shown);
    }

    // The face hides in a build when the board takes it away.
    SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks
        ? SchedulerBinding.instance.addPostFrameCallback((_) => show())
        : show();
  }

  @override
  bool _slowTap() {
    if (widget.prompt.sleeps || _chosen) _peek();
    return _peeked;
  }

  @override
  void _peek() {
    if (_late?.isActive ?? false) return;
    setState(() => _peeked = _looked = true);
    _covers?.cancel();
    if (MediaQuery.accessibleNavigationOf(context)) return;
    _covers = Timer(
      widget.face.readingTime(MediaQuery.textScalerOf(context)),
      () {
        if (_resting) return;
        _putAway();
        _late = Timer(lateTouch, () {});
      },
    );
  }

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

  @override
  void initState() {
    super.initState();
    _picks = _given;
    widget.link?.taken.addListener(_putAway);
  }

  @override
  void didUpdateWidget(NightBoard old) {
    super.didUpdateWidget(old);
    if (widget.link != old.link) {
      old.link?.taken.removeListener(_putAway);
      widget.link?.taken.addListener(_putAway);
    }
    if (old.prompt.stage != widget.prompt.stage ||
        old.prompt.turn != widget.prompt.turn) {
      _done = null;
      _picks = _given;
      _looked = _touched = _awaiting = _heard = false;
      // Her look's answer and her follow-up's turn come one after the other:
      // the new turn arms the board under the face she is reading.
      if (old.prompt.stage != widget.prompt.stage) _opened = false;
    } else {
      final told = widget.told && !old.told;
      if (told || (widget.became && !old.became)) _follow();
      if (told) {
        _covers?.cancel();
        _peeked = false;
        _opened = _heard = true;
        _awaiting = false;
      } else if (!_touched && _counts) {
        _picks = _given;
      }
    }
    if (widget.became && !old.became) {
      _covers?.cancel();
      _peeked = false;
      _opened = _heard = true;
      _awaiting = false;
    }
  }

  /// The cards tapped before, as the server gives them back.
  List<NightPick> get _given => [if (_counts) ...?widget.prompt.picks];

  /// This turn's result is here: the picks and the button are what the
  /// server did, whatever was tapped. "You" alone takes no card, so a result
  /// that names none agrees with it.
  void _follow() {
    final took = widget.took;
    if (took == null || !(_awaiting || _counts) || _onItsWay) return;
    final kept = _picks.length == 1 && _picks.single is SelfPick;
    _done = took.isNotEmpty || kept;
    if (took.isEmpty ? !kept : !took.containsAll(_picks)) _picks = [...took];
  }

  void _tellKeep() {
    final coming =
        _mayPlay ||
        _awaiting &&
            widget.choose != ChooseState.lost &&
            (_chosen || _onItsWay);
    final keep = _opened
        ? BoardKeep.open
        : _lifting
        ? BoardKeep.lifting
        : _peeked
        ? (coming ? BoardKeep.looksComing : BoardKeep.looks)
        : coming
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
    _covers?.cancel();
    if (mounted && (_opened || _peeked)) {
      setState(() => _opened = _peeked = false);
    }
  }

  void _fingerDown() {
    if (_opened) _lifting = true;
    if (_peeked) _resting = true;
  }

  void _fingerUp() {
    if (_lifting && mounted) setState(() => _lifting = false);
    if (_resting) {
      _resting = false;
      _putAway();
    }
  }

  @override
  void dispose() {
    widget.link?.taken.removeListener(_putAway);
    _covers?.cancel();
    _late?.cancel();
    _replay.dispose();
    super.dispose();
  }

  @override
  void _tap(NightPick pick) {
    // Its finger came down before the result opened: it was meant for the
    // board, and must not take the result away.
    if (_opened) return;
    if (_late?.isActive ?? false) return;
    if (widget.prompt.sleeps) {
      if (pick is SelfPick) return _peek();
      setState(() => _fidgets[pick] = ++_taps);
      return;
    }
    if (_chosen || _onItsWay) {
      if (pick is SelfPick) _chosen ? _peek() : _lift();
      return;
    }
    final picks = widget.prompt.rule.tap(_picks, pick);
    if (listEquals(picks, _picks)) return;
    setState(() {
      _picks = picks;
      _touched = true;
    });
    widget.onPick?.call(widget.prompt.stage, picks);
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

  @override
  Future<void> _send() async {
    setState(() => _awaiting = _touched = true);
    final answer = await widget.onChoose(widget.prompt.stage, _picks);
    if (answer != ChooseAnswer.taken || !mounted) return;
    unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.nightChoose));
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
          title: _title,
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
          actions: [_button()],
        );
      },
    );
  }
}

/// What a night board has for its player past its turn's window.
enum BoardKeep {
  nothing,

  /// Choose was pressed and its result has not come. The view of the window's
  /// close brings it, or shows that there is none (a pass).
  coming,

  /// A card is open.
  open,

  /// The finger that put the card away is still down.
  lifting,

  /// The player looks at their own card after a tap: the board does not wait
  /// for it, the talk takes it over.
  looks,

  /// The same, and [coming].
  looksComing;

  /// A card is up, for the talk to take over.
  bool get shows => this == open || this == looks || this == looksComing;
}
