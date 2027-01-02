import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../copy/copy.dart';
import '../faces/face_content.dart';
import '../feel/press.dart';
import '../primitives/countdown.dart';
import '../primitives/paper_mark.dart';
import '../primitives/primary_button.dart';
import '../primitives/sent_tap.dart';
import '../teach/cue_wave.dart';
import '../teach/learned_store.dart';
import '../teach/teach_once.dart';
import 'choose_prompt.dart';
import 'night_pick.dart';

/// What a board of the night is given of this phone's turn.
abstract class NightTurnBoard extends ConsumerStatefulWidget {
  const NightTurnBoard({super.key});

  List<NightSeat> get seats;

  /// This phone's prompt, read from `/me/`; null: not here yet.
  ChoosePrompt? get prompt;

  /// The own card holds a result to read (`NightReport.toldOn`).
  bool get told;

  /// It is the role the Doppelganger copied (`NightReport.became`).
  bool get became;

  /// The cards the server says this turn took (`NightReport.tookOn`), read as
  /// a pressed turn's result comes ([told], [became]): where they are not the
  /// picks, the choose came too late, and the board lifts these instead. Null:
  /// not known, the picks stand.
  Set<NightPick>? get took;

  /// The stage's countdown, as the server gives it, for the title (only the
  /// clock reads it: a second going by redraws the clock, not the board); null
  /// in a window with no deadline (no number).
  Countdown? get countdown;

  /// `GameMe.nightExtraSeconds`; 0: nothing, and no word of it.
  int get extraSeconds;

  /// Hears the picks each time a tap changes them, whole or not. What the
  /// server has of them comes back as [ChoosePrompt.picks]: until the first
  /// tap here (a page opened again) those lie on the board.
  void Function(String stage, List<NightPick> picks)? get onPick;

  /// The server has [ChoosePrompt.picks] as they stand.
  bool get held;

  /// Sends the picks, in tap order, with the prompt's stage; again for "Try
  /// again". It turns [choose] to [ChooseState.sending] at once. Its answer
  /// teaches the board's cue when [ChooseAnswer.taken], and nothing else.
  Future<ChooseAnswer> Function(String stage, List<NightPick> picks)?
  get onChoose;

  /// How far this turn's choose has come, as the caller holds it.
  ChooseState get choose;
}

/// One turn of the night on a board, whatever the board looks like: what lies
/// picked, what a tap on a card does, what the button says and sends, and what
/// the title says at 0. Every look of the night plays by this one.
mixin NightTurn<W extends NightTurnBoard> on ConsumerState<W>, SentTap<W> {
  /// The own card is up, in whatever way.
  @protected
  bool get showing;

  /// Shows the own card, as a tap on it does.
  @protected
  void peek();

  /// A tap that was meant for something that has just gone, or for the board
  /// under a card that has just opened.
  @protected
  bool get strayTap;

  @protected
  final replay = CueReplay();

  var picks = <NightPick>[];

  /// A sleeper's idle taps: each card's latest one, which bobs it once.
  final _fidgets = <NightPick, int>{};
  var _taps = 0;

  /// A tap or Choose was made here this turn: the picks are this board's.
  var _picked = false;

  /// Choose was pressed here this turn, its result still to come.
  var _awaiting = false;

  /// This turn's result has come.
  var _heard = false;

  /// Whether the server did something for this turn, as its result says.
  bool? _done;

  /// The player looked at their card since the night told who is with them
  /// (window 2's opening): it asks no more.
  var _looked = false;

  /// The taps on the own card that open and pick nothing.
  @protected
  var lifts = 0;

  ChoosePrompt get _prompt => widget.prompt!;

  bool get _counts => picking && _prompt.picks != null;

  /// A whole pick lies here unconfirmed: the turn's end may play it.
  bool get _mayPlay => _counts && !_heard && _prompt.rule.fits(picks);

  /// The server has this turn's choose, as far as this phone knows.
  @protected
  bool get chosen => switch (widget.choose) {
    ChooseState.landed => true,
    ChooseState.none => _done ?? _prompt.used,
    ChooseState.sending || ChooseState.lost || ChooseState.notStored => false,
  };

  /// Pressed, and not settled yet: the picks stand.
  @protected
  bool get onItsWay => switch (widget.choose) {
    ChooseState.sending || ChooseState.lost || ChooseState.notStored => true,
    ChooseState.none || ChooseState.landed => false,
  };

  /// The picks are still the player's to change.
  bool get picking => !_prompt.sleeps && !chosen && !onItsWay;

  /// A result may still come for this turn.
  @protected
  bool get resultComing =>
      _mayPlay ||
      _awaiting && widget.choose != ChooseState.lost && (chosen || onItsWay);

  /// A card that cannot join the pick being made sits dimmed (a sleeper's
  /// board has no pick to make: nothing dims).
  bool dims(NightPick pick) =>
      !_prompt.sleeps && _prompt.rule.dims(pick, picks);

  /// A dimmed card says to a screen reader that a tap still switches the
  /// pick: dimmed here is not switched off. After Choose it does not.
  String? hintOf(NightPick pick) =>
      picking && dims(pick) ? NightCopy.switchesPick : null;

  @protected
  bool get asksToLook => _prompt.sleeps && _prompt.window == 2 && !_looked;

  @protected
  void looked() {
    if (_looked) return;
    final asked = asksToLook;
    _looked = true;
    if (asked) setState(() {});
  }

  @protected
  void liftOwn() => setState(() => lifts++);

  /// Another value whenever a card on the board looks or answers differently.
  @protected
  Object get lookOfPicks => (picks, picking, _taps);

  /// Another value whenever [turnButton] is another button.
  @protected
  Object get lookOfButton => (
    (_prompt.sleeps, asksToLook, _prompt.notYet),
    (chosen, onItsWay, _sentTap),
    (_prompt.rule.fits(picks), picks.isEmpty, _asks),
  );

  /// The cards tapped before, as the server gives them back.
  List<NightPick> get _given => [if (_counts) ...?_prompt.picks];

  @override
  void initState() {
    super.initState();
    if (widget.prompt != null) picks = _given;
  }

  @override
  void dispose() {
    replay.dispose();
    super.dispose();
  }

  /// Takes what the server says over what [old] had; true: something has just
  /// been told on the own card.
  @protected
  bool followTurn(W old) {
    if (widget.prompt == null) return false;
    final became = widget.became && !old.became;
    final told = widget.told && !old.told;
    final newTurn =
        old.prompt?.stage != _prompt.stage || old.prompt?.turn != _prompt.turn;
    if (newTurn) {
      _done = null;
      picks = _given;
      _looked = _picked = _awaiting = _heard = false;
      // Come with her follow-up's turn: that turn has no result yet.
      return became;
    }
    if (told || became) _agree();
    if (!told && !_picked && _counts && !listEquals(picks, _given)) {
      picks = _given;
    }
    if (!told && !became) return false;
    _heard = true;
    _awaiting = false;
    return true;
  }

  /// This turn's result is here: the picks and the button are what the
  /// server did, whatever was tapped. "You" alone takes no card, so a result
  /// that names none agrees with it.
  void _agree() {
    final took = widget.took;
    if (took == null || !(_awaiting || _counts) || onItsWay) return;
    final kept = picks.length == 1 && picks.single is SelfPick;
    _done = took.isNotEmpty || kept;
    if (took.isEmpty ? !kept : !took.containsAll(picks)) picks = [...took];
  }

  @protected
  void tapCard(NightPick pick) {
    if (strayTap) return;
    if (_prompt.sleeps) {
      if (pick is SelfPick) return peek();
      setState(() => _fidgets[pick] = ++_taps);
      return;
    }
    if (chosen || onItsWay) {
      if (pick is SelfPick) chosen ? peek() : liftOwn();
      return;
    }
    final next = _prompt.rule.tap(picks, pick);
    if (listEquals(next, picks)) return;
    setState(() {
      picks = next;
      _picked = true;
    });
    widget.onPick?.call(_prompt.stage, next);
  }

  /// [card] bobbing once for its latest idle tap.
  Widget fidget(NightPick pick, Widget card) => switch (_fidgets[pick]) {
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
    setState(() => _awaiting = _picked = true);
    final answer = await widget.onChoose!(_prompt.stage, picks);
    if (answer != ChooseAnswer.taken || !mounted) return;
    unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.nightChoose));
  }

  /// What the button and the line at 0 ask for with nothing picked.
  ({Words button, Words line}) get _asked => switch (_prompt.rule.count) {
    1 => (button: NightCopy.chooseNone, line: NightCopy.momentNone),
    2 => (button: NightCopy.chooseTwo, line: NightCopy.momentTwo),
    _ => (button: NightCopy.chooseCards, line: NightCopy.momentCards),
  };

  /// What Choose says it does with the picks.
  Words get _asks {
    final kind = _prompt.kind;
    return picks.isEmpty
        // A board built with its choose already on its way.
        ? _asked.button
        : picks.length == 1 && picks.single is SelfPick
        ? kind.pass
        : kind.go.fill({'cards': picks.map(_caption).join(', ')});
  }

  /// The title once the clock stands at 0, on a phone that still owes a
  /// choice; null: the turn's own stays. A choose on its way is a choice
  /// made; a whole pick the server has counts as it lies, and is told so;
  /// one the player was told is lost is owed until it lands, as its
  /// button says "Try again"; a board kept past its turn ([Countdown.over])
  /// owes nothing any more.
  @protected
  String? get titleAtZero {
    if (widget.extraSeconds == 0 || !_prompt.mayFinishLate) return null;
    if (chosen || widget.countdown == Countdown.over) return null;
    if (onItsWay && !_sentTap.again) return null;
    if (_prompt.rule.fits(picks)) {
      final counted =
          _counts && widget.held && listEquals(_prompt.picks, picks);
      if (!counted) return NightCopy.momentLeft;
      return picks.length == 1 ? NightCopy.cardCounts : NightCopy.cardsCount;
    }
    return [
      NightCopy.momentLeft,
      picks.isEmpty ? _asked.line : NightCopy.momentMore,
    ].join(' ');
  }

  ButtonTap get _sentTap => sentTap(
    (_prompt.stage, _prompt.turn),
    sending: widget.choose == ChooseState.sending,
    lost: widget.choose == ChooseState.lost,
    notStored: widget.choose == ChooseState.notStored,
  );

  @protected
  Widget turnButton() {
    if (_prompt.sleeps) {
      if (asksToLook) {
        return PrimaryButton(
          label: TalkCopy.myNight,
          againNames: true,
          onPressed: peek,
        );
      }
      // Nothing is said under the open card: it may say something to do.
      return Visibility.maintain(
        visible: !showing,
        child: _prompt.notYet
            ? _NotYet(onTap: liftOwn)
            : const PrimaryButton.done(
                label: NightCopy.nothingToDo,
                againNames: true,
              ),
      );
    }
    if (chosen) {
      return PrimaryButton.done(
        label: NightCopy.chosen,
        againNames: true,
        roomFor: picks.isEmpty ? null : _asks,
      );
    }
    final tap = _sentTap;
    if (!onItsWay && !_prompt.rule.fits(picks)) {
      return PrimaryButton.locked(
        label: picks.isEmpty ? _asked.button : NightCopy.chooseMore,
        onLockedTap: replay.replay,
        slot: true,
        againNames: true,
      );
    }
    return PrimaryButton(
      label: _asks,
      againNames: true,
      tap: tap,
      onPressed: () => unawaited(tap.again ? tryAgain(_send) : _send()),
      rises: true,
    );
  }

  String _caption(NightPick pick) => switch (pick) {
    SelfPick() => NightCopy.you,
    CenterPick(:final index) => centerName(index),
    PlayerPick(:final playerId) =>
      widget.seats.firstWhere((s) => s.id == playerId).name,
  };
}

/// In the button's place while the Doppelganger looks, on every other phone:
/// the night has told nobody yet who is with them, and those who act act
/// later. The hourglass alone, on no paper: two of five readers took "Not
/// yet" in a button's place for something to press.
class _NotYet extends StatelessWidget {
  const _NotYet({required this.onTap});

  /// Taken for a button all the same: the own card answers, it can be opened.
  final VoidCallback onTap;

  static const _size = 40.0;
  static const _target = 48.0;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    fit: StackFit.passthrough,
    children: [
      // As tall as the button that comes: the board does not move.
      const Visibility(
        visible: false,
        maintainState: true,
        maintainAnimation: true,
        maintainSize: true,
        child: PrimaryButton.done(
          label: NightCopy.nothingToDo,
          againNames: true,
        ),
      ),
      Center(
        child: Semantics(
          button: true,
          label: SpokenCopy.wait,
          onTap: onTap,
          child: Pressable(
            builder: (context, press, child) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: onTap,
              child: PressFade(press: press, to: 0.5, child: child),
            ),
            child: const SizedBox.square(
              dimension: _target,
              child: Center(child: WaitingMark(size: _size)),
            ),
          ),
        ),
      ),
    ],
  );
}
