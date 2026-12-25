part of 'night_board.dart';

/// The night board's one button: a sleeper's look at their own card, or what
/// a night's pick asks, sends and has sent.
mixin _NightBoardButton
    on ConsumerState<NightBoard>, _NightBoardPieces, SentTap<NightBoard> {
  // What this part uses of the rest, defined in [_NightBoardState].
  CueReplay get _replay;
  bool get _chosen;
  bool get _onItsWay;
  bool get _showing;
  void _peek();
  void _coverItself();
  abstract Timer? _covers;
  Future<void> _send();

  /// The player looked at their card since the night told who is with them
  /// (window 2's opening): it asks no more.
  var _looked = false;

  @override
  bool get _asksToLook =>
      widget.prompt.sleeps && widget.prompt.window == 2 && !_looked;

  /// The taps on the own card that open and pick nothing.
  @override
  var _lifts = 0;

  @override
  void _looks() {
    if (!_looked) setState(() => _looked = true);
  }

  /// The Doppelganger's new role asks her for a choice of its own.
  bool get _asksAgain =>
      widget.became && !widget.prompt.sleeps && !widget.prompt.used;

  Duration get _reading =>
      widget.face.readingTime(MediaQuery.textScalerOf(context));

  /// The card that says who she is now lies over that question: read, it
  /// makes way. With no question under it, it stays until a touch.
  void _giveWay() {
    if (_opened && _asksAgain) _coverItself();
  }

  /// The question has come under the card. It comes first where the card was
  /// read, or no longer can be; else at least half of what is left is its own.
  void _shareTheClock() {
    if (!_opened || !_asksAgain) return;
    final left = widget.countdown?.left;
    final read = !(_covers?.isActive ?? false);
    if (read || left != null && left < _reading) return _coverItself();
    if (left == null || left ~/ 2 >= _reading) return;
    _covers?.cancel();
    _covers = Timer(left ~/ 2, _giveWay);
  }

  void _lift() => setState(() => _lifts++);

  /// What the button and the line at 0 ask for with nothing picked.
  ({Words button, Words line}) get _asked => switch (widget.prompt.rule.count) {
    1 => (button: NightCopy.chooseNone, line: NightCopy.momentNone),
    2 => (button: NightCopy.chooseTwo, line: NightCopy.momentTwo),
    _ => (button: NightCopy.chooseCards, line: NightCopy.momentCards),
  };

  /// What Choose says it does with the picks.
  Words get _asks {
    final kind = widget.prompt.kind;
    return _picks.isEmpty
        // A board built with its choose already on its way.
        ? _asked.button
        : _picks.length == 1 && _picks.single is SelfPick
        ? kind.pass
        : kind.go.fill({'cards': _picks.map(_caption).join(', ')});
  }

  String get _title => widget.prompt.sleeps && widget.prompt.window == 1
      ? NightCopy.nightFalls
      : widget.prompt.kind.title;

  /// The title once the clock stands at 0, on a phone that still owes a
  /// choice; null: the turn's own stays. A choose on its way is a choice
  /// made; one the player was told is lost is owed until it lands, as its
  /// button says "Try again"; a board kept past its turn ([Countdown.over])
  /// owes nothing any more.
  String? get _titleAtZero {
    if (widget.extraSeconds == 0 || !widget.prompt.mayFinishLate) return null;
    if (_chosen || widget.countdown == Countdown.over) return null;
    if (_onItsWay && !_sentTap.again) return null;
    if (widget.prompt.rule.fits(_picks)) return NightCopy.momentLeft;
    return [
      NightCopy.momentLeft,
      _picks.isEmpty ? _asked.line : NightCopy.momentMore,
    ].join(' ');
  }

  ButtonTap get _sentTap => sentTap(
    (widget.prompt.stage, widget.prompt.turn),
    sending: widget.choose == ChooseState.sending,
    lost: widget.choose == ChooseState.lost,
    notStored: widget.choose == ChooseState.notStored,
  );

  Widget _button() {
    if (widget.prompt.sleeps) {
      if (_asksToLook) {
        return PrimaryButton(
          label: NightCopy.whoIsWithYou,
          againNames: true,
          onPressed: _peek,
        );
      }
      // Nothing is said under the open card: it may say something to do.
      return Visibility.maintain(
        visible: !_showing && !_peeked,
        child: widget.prompt.window == 1
            ? _NotYet(onTap: _lift)
            : const PrimaryButton.done(
                label: NightCopy.nothingToDo,
                againNames: true,
              ),
      );
    }
    if (_chosen) {
      return PrimaryButton.done(
        label: NightCopy.chosen,
        againNames: true,
        roomFor: _picks.isEmpty ? null : _asks,
      );
    }
    final tap = _sentTap;
    if (!_onItsWay && !widget.prompt.rule.fits(_picks)) {
      return PrimaryButton.locked(
        label: _picks.isEmpty ? _asked.button : NightCopy.chooseMore,
        onLockedTap: _replay.replay,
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
