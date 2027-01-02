part of 'night_board.dart';

/// The night board's one button: a sleeper's look at their own card, or what
/// a night's pick asks, sends and has sent.
mixin _NightBoardButton
    on ConsumerState<NightBoard>, _NightBoardPieces, SentTap<NightBoard> {
  // What this part uses of the rest, defined in [_NightBoardState].
  CueReplay get _replay;
  bool get _counts;
  bool get _showing;
  @override
  abstract bool _opened;
  @override
  abstract bool _peeked;
  abstract bool _awaiting;
  void _peek();
  void _coverItself();
  void _passes();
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
  @override
  bool get _asksAgain =>
      widget.became &&
      !widget.prompt.sleeps &&
      widget.prompt.kind != NightPrompt.doppelgangerLook &&
      !widget.prompt.used &&
      !_chosen;

  /// It asks, or is about to: her look's answer names the role before `/me/`
  /// brings its question.
  bool get _willAsk =>
      _asksAgain ||
      widget.became &&
          widget.prompt.kind == NightPrompt.doppelgangerLook &&
          NightPrompt.asksCopy(widget.face.pages.first.steps?.role);

  Duration get _reading =>
      widget.face.readingTime(MediaQuery.textScalerOf(context));

  /// Reading the card leaves a third of the time for the question under it.
  bool get _timeToRead {
    final left = widget.countdown?.left;
    return left == null || _reading * 3 <= left * 2;
  }

  /// Her title is said as the card over it goes, and not again once she chose.
  bool? get _hears =>
      widget.became && !widget.prompt.sleeps ? _asksAgain && !_opened : null;

  final _fingers = <int>{};

  /// One came down on the result while it was up: the board keeps until it
  /// lifts, so the dawn comes after the touch, not under the finger.
  var _lifting = false;

  /// One came down on a card looked at: the card goes as it lifts.
  var _resting = false;

  /// The card should have made way ([_giveWay]) under a finger.
  var _due = false;

  /// The fingers down before her question came: their lift chooses nothing.
  var _older = <int>{};

  void _fingerDown(PointerDownEvent event) {
    _touches(event);
    _fingers.add(event.pointer);
    if (_opened) _lifting = true;
    if (_peeked) _resting = true;
  }

  void _fingerUp(PointerEvent event) {
    _leaves(event);
    _fingers.remove(event.pointer);
    final older = _older.remove(event.pointer);
    if (!mounted) return;
    final away = _resting || _lifting && _asksAgain;
    _resting = false;
    if (_lifting) setState(() => _lifting = false);
    if (older) _passes();
    if (away) return _putAway();
    if (_due) _giveWay();
  }

  /// Her card did not open, for a question that has not come yet.
  var _heldBack = false;

  /// Her own turn has moved her card: the face names no role as hers.
  static bool _moved(NightBoard board) =>
      board.became && board.face.pages.first.name == null;

  /// The cards tapped in [old]'s turn were its choice as it ended.
  bool _played(NightBoard old);

  /// The board has news to open by itself since [old]. As a turn changes, only
  /// a result still awaited, or the card the server moved for her; a team told
  /// at waking is looked at on a tap.
  bool _brings(NightBoard old, {required bool turned}) =>
      widget.became && !old.became ||
      widget.told && !old.told && (!turned || _awaiting || _played(old)) ||
      turned && _moved(widget) && !_moved(old);

  /// News opens, unless her question would be left too little time: then the
  /// question comes first, and she finds the card under "You". If it never
  /// comes, the card opens on the turn that did.
  void _tells({required bool opens, required bool turned}) {
    if (turned && _asksAgain) _older = {..._fingers};
    if (opens || turned && _heldBack && !_asksAgain) {
      _heldBack = _willAsk && !_timeToRead;
      if (!_heldBack) return _open();
      _peeked = _awaiting = false;
    }
    if (!turned || !_asksAgain) return;
    _heldBack = false;
    if (_opened && _read) _giveWay();
  }

  /// The open card was up for its reading time.
  var _read = false;

  void _open() {
    _peeked = _awaiting = _due = _read = false;
    _opened = true;
    widget.link?.finger.told();
    _covers?.cancel();
    if (MediaQuery.accessibleNavigationOf(context)) return;
    _covers = Timer(_reading, () {
      _read = true;
      _giveWay();
    });
  }

  /// The card that says who she is now lies over that question: read, it
  /// makes way, under a finger only as that lifts. With no question under it,
  /// it stays until a touch.
  void _giveWay() {
    if (!_opened || !_asksAgain) return;
    if (_fingers.isNotEmpty) {
      _due = true;
    } else {
      _coverItself();
    }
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

  String get _title => widget.prompt.title;

  /// The title once the clock stands at 0, on a phone that still owes a
  /// choice; null: the turn's own stays. A choose on its way is a choice
  /// made; a whole pick the server has counts as it lies, and is told so;
  /// one the player was told is lost is owed until it lands, as its
  /// button says "Try again"; a board kept past its turn ([Countdown.over])
  /// owes nothing any more.
  String? get _titleAtZero {
    if (widget.extraSeconds == 0 || !widget.prompt.mayFinishLate) return null;
    if (_chosen || widget.countdown == Countdown.over) return null;
    if (_onItsWay && !_sentTap.again) return null;
    if (widget.prompt.rule.fits(_picks)) {
      final counted =
          _counts && widget.held && listEquals(widget.prompt.picks, _picks);
      if (!counted) return NightCopy.momentLeft;
      return _picks.length == 1 ? NightCopy.cardCounts : NightCopy.cardsCount;
    }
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
          label: TalkCopy.myNight,
          againNames: true,
          onPressed: _peek,
        );
      }
      // Nothing is said under the open card: it may say something to do.
      return Visibility.maintain(
        visible: !_showing && !_peeked,
        child: widget.prompt.notYet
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
