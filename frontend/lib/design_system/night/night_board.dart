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
import '../feel/phase_change.dart';
import '../feel/press.dart';
import '../layout/space.dart';
import '../primitives/clock_banner.dart';
import '../primitives/face_down_card.dart';
import '../primitives/fit_line.dart';
import '../primitives/notice.dart';
import '../primitives/paper_card.dart';
import '../primitives/paper_piece.dart';
import '../skin/dress_style.dart';
import '../primitives/primary_button.dart';
import '../primitives/until_touched.dart';
import '../primitives/screen_frame.dart';
import '../primitives/text_backing.dart';
import '../skin/art_set.dart' show LayeredSceneId;
import '../skin/dress.dart';
import '../skin/ground.dart';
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
import 'night_pick.dart';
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
///   card" for "You" alone; "Chosen" from the moment it is pressed.
/// - A board with nothing to choose ([ChoosePrompt.sleeps]) asks nothing: no
///   button, "Nothing to do" quiet in its place; a tap on a card bobs it
///   (a fidget, cover for anyone who wants it) and picks or sends nothing.
/// - One Choose per turn. The board re-arms only when [prompt]'s stage or
///   turn changes ([ChoosePrompt.turn]: the Doppelganger's look giving way
///   to her follow-up), never on the prompt's counts.
/// - What the board shows of its choose is [choose] alone: on its way or
///   landed it is "Chosen"; lost, "Chosen" with "Not sent." and "Try again";
///   refused, the board is armed again, the picks still lifted. What the
///   server sends back belongs on a held face.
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
    required this.countdown,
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
  /// A sleeper's own card, open: as tall whatever it is.
  static const sheet = 0.8;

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

  /// Sends the picks, in tap order, with the prompt's stage; again for "Try
  /// again". It turns [choose] to [ChooseState.sending] at once, so the board
  /// never waits. Its answer teaches the board's cue when
  /// [ChooseAnswer.taken], and nothing else.
  final Future<ChooseAnswer> Function(String stage, List<NightPick> picks)
  onChoose;

  /// How far this turn's choose has come, as the caller holds it.
  final ChooseState choose;

  /// The board's words (the title, the seconds, the names and captions)
  /// grow with the text size up to this: the cards are what the board
  /// shows, and larger words would leave no room for them.
  static const labelScale = 1.3;

  /// The button's words grow further, as far as a held face's.
  static const buttonScale = 1.6;

  /// The strip of the night village behind the title shows the picture from
  /// this row of pixels down: its roofs and spire, clear of the moon above,
  /// which would sit under the seconds.
  static const villageFrom = 360.0;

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
  var _picks = <NightPick>[];

  /// A sleeper's idle taps: each card's latest one, which bobs it once.
  final _fidgets = <NightPick, int>{};
  var _taps = 0;

  /// Choose was pressed on this board this turn and the result it may bring
  /// has not come: the answer can bring it, or the view of the window's close.
  var _awaiting = false;

  bool get _chosen => widget.choose != ChooseState.none || widget.prompt.used;

  /// What [NightBoard.onKeep] was last told.
  var _kept = BoardKeep.nothing;

  /// The result is up by itself, until a touch.
  @override
  var _opened = false;

  /// A sleeper looks at their own card after a tap on it or on the button:
  /// it covers by itself once it was read ([ReadingTime]) or at a tap; a
  /// finger resting on it keeps it. It keeps no board up, and nobody waits
  /// for it.
  @override
  var _peeked = false;
  Timer? _covers;
  var _resting = false;

  /// The card shows, in whatever way.
  var _showing = false;

  /// The player looked at their card on this board: it asks no more.
  @override
  var _looked = false;

  @override
  void _looks() {
    if (!_looked) setState(() => _looked = true);
  }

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

  void _peek() {
    setState(() => _peeked = _looked = true);
    _covers?.cancel();
    if (MediaQuery.accessibleNavigationOf(context)) return;
    _covers = Timer(
      widget.face.readingTime(MediaQuery.textScalerOf(context)),
      () {
        if (!_resting) _putAway();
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
      _picks = [];
      _awaiting = false;
      // Her look's answer and her follow-up's turn come one after the other:
      // the new turn arms the board under the face she is reading.
      if (old.prompt.stage != widget.prompt.stage) _opened = false;
    } else if (widget.told && !old.told) {
      _opened = true;
      _awaiting = false;
    }
    if (widget.became && !old.became) {
      _opened = true;
      _awaiting = false;
    }
  }

  void _tellKeep() {
    final keep = _opened || _lifting
        ? BoardKeep.open
        : _awaiting && _chosen && widget.choose != ChooseState.lost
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
    if (_lifting) setState(() => _lifting = false);
    if (_resting) {
      _resting = false;
      _putAway();
    }
  }

  @override
  void dispose() {
    widget.link?.taken.removeListener(_putAway);
    _covers?.cancel();
    _replay.dispose();
    super.dispose();
  }

  @override
  void _tap(NightPick pick) {
    if (widget.prompt.sleeps) {
      if (pick is SelfPick) return _peek();
      setState(() => _fidgets[pick] = ++_taps);
      return;
    }
    if (_chosen) return;
    setState(() => _picks = widget.prompt.rule.tap(_picks, pick));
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

  Future<void> _send() async {
    setState(() => _awaiting = true);
    final answer = await widget.onChoose(widget.prompt.stage, _picks);
    if (answer != ChooseAnswer.taken || !mounted) return;
    unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.nightChoose));
  }

  String _caption(NightPick pick) => switch (pick) {
    SelfPick() => NightCopy.you,
    CenterPick(:final index) => centerName(index),
    PlayerPick(:final playerId) =>
      widget.seats.firstWhere((s) => s.id == playerId).name,
  };

  Widget _button() {
    if (widget.prompt.sleeps) {
      if (!_looked) {
        return PrimaryButton(label: NightCopy.seeWhoIsAwake, onPressed: _peek);
      }
      // Nothing is said under the open card: it may say something to do.
      return Visibility.maintain(
        visible: !_showing && !_peeked,
        child: const PrimaryButton.done(label: NightCopy.nothingToDo),
      );
    }
    if (_chosen) return const PrimaryButton.done(label: NightCopy.chosen);
    if (!widget.prompt.rule.fits(_picks)) {
      return PrimaryButton.locked(
        label: _picks.isEmpty ? NightCopy.chooseNone : NightCopy.chooseMore,
        onLockedTap: _replay.replay,
        slot: true,
      );
    }
    final kind = widget.prompt.kind;
    final label = _picks.length == 1 && _picks.single is SelfPick
        ? kind.pass
        : kind.go.fill({'cards': _picks.map(_caption).join(', ')});
    return PrimaryButton(label: label, onPressed: _send, rises: true);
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
        return MediaQuery.withClampedTextScaling(
          maxScaleFactor: NightBoard.buttonScale,
          child: ScreenFrame(
            ground: GroundKind.night,
            fitsHeight: true,
            // Dressed up the village is the mood behind the whole screen.
            topScene: dressed ? null : LayeredSceneId.nightVillage,
            topSceneFrom: dressed ? null : NightBoard.villageFrom,
            topArtExtra: dressed ? 0 : _stripExtra(context),
            topArtLayout: dressed ? TopArtLayout.scene : TopArtLayout.strip,
            topSlot: ClockBanner(
              key: _clock,
              title: widget.prompt.kind.title,
              countdown: widget.countdown,
            ),
            body: MediaQuery.withClampedTextScaling(
              maxScaleFactor: NightBoard.labelScale,
              child: Column(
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
            ),
            actions: [
              if (widget.choose == ChooseState.lost)
                Notice(
                  message: BannerCopy.notSent,
                  action: BannerCopy.tryAgain,
                  onAction: _send,
                ),
              _button(),
            ],
          ),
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

/// What a night board has for its player past its turn's window.
enum BoardKeep {
  nothing,

  /// Choose was pressed and its result has not come. The view of the window's
  /// close brings it, or shows that there is none (a pass).
  coming,

  /// A card is open, or the finger that put it away is still down.
  open,
}

/// What a [BoardLayout] is worked out from.
@immutable
class _LayoutKey {
  const _LayoutKey({
    required this.names,
    required this.room,
    required this.scale,
    required this.type,
    required this.tilt,
    required this.plate,
  });

  final List<String> names;
  final Size room;
  final double scale;
  final SkinType type;
  final double tilt;
  final double plate;

  @override
  bool operator ==(Object other) =>
      other is _LayoutKey &&
      other.plate == plate &&
      listEquals(other.names, names) &&
      other.room == room &&
      other.scale == scale &&
      identical(other.type, type) &&
      other.tilt == tilt;

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(names), room, scale, tilt, plate);
}
