part of 'talk_screen.dart';

/// My night on the talk: shown while its note is held, or after a tap on it
/// for its reading time, and what the fingers do to it meanwhile.
mixin _MyNight on ConsumerState<TalkView> {
  /// The note is held (or shown to a screen reader).
  var _held = false;

  /// The night's card is out of the envelope.
  late var _out = widget.card?.place != null;

  /// How often a tap on the envelope called the card in.
  var _calls = 0;

  /// A tap opened My night: it covers itself after its reading time, or at
  /// the next touch anywhere. A finger that slides a night taller than its room
  /// leaves it where it was slid to, with its reading time over again.
  var _tapped = false;
  Timer? _covers;

  /// The touch that is down put it away: its tap on the note opens nothing.
  var _putAway = false;

  void _tap() {
    if (_tapped || _putAway) return;
    // The card is still out: the tap on its envelope puts it in.
    if (_out) return setState(() => _calls++);
    setState(() => _tapped = true);
    unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.myNight));
    _readOn();
  }

  /// It covers itself once its reading time from now is over.
  void _readOn() {
    _covers?.cancel();
    if (MediaQuery.accessibleNavigationOf(context)) return;
    _covers = Timer(
      NightStory.of(
        widget.me.report,
      ).spoken.readingTime(MediaQuery.textScalerOf(context)),
      () {
        _cover();
        _late(true);
        _lets = Timer(lateTouch, () => _late(false));
      },
    );
  }

  /// It has just covered itself: a touch on the board now was meant for it
  /// ([lateTouch]).
  var _justCovered = false;
  Timer? _lets;

  void _late(bool late) {
    if (mounted) setState(() => _justCovered = late);
  }

  bool _slowTap() {
    if (!_out) _tap();
    return _tapped;
  }

  void _cover() {
    _covers?.cancel();
    if (mounted && _tapped) setState(() => _tapped = _held = false);
  }

  /// Slides a night taller than its room: by the finger that holds the note, or
  /// by one on the night a tap opened.
  final _slide = HoldSlide();
  final _panelKey = GlobalKey();

  /// The finger on the open night, and where it came down.
  int? _finger;
  var _from = 0.0;

  void _fingerDown(PointerDownEvent event) {
    _putAway = _tapped;
    if (!_tapped || !_slide.slides || !_onNight(event.position)) {
      return _cover();
    }
    if (_finger != null) return;
    _finger = event.pointer;
    _from = event.position.dy;
    _slide.start();
    _covers?.cancel();
  }

  void _fingerMove(PointerMoveEvent event) {
    if (!mounted || event.pointer != _finger) return;
    _slide.follow(event.position.dy - _from);
  }

  void _fingerUp(PointerEvent event) {
    // The vote can come while the finger is still down.
    if (!mounted || event.pointer != _finger) return;
    _finger = null;
    if (!_tapped) return;
    _slide.slid || event is PointerCancelEvent ? _readOn() : _cover();
  }

  bool _onNight(Offset at) {
    final box = _panelKey.currentContext?.findRenderObject();
    return box is RenderBox &&
        box.hasSize &&
        (Offset.zero & box.size).contains(box.globalToLocal(at));
  }

  void _shown(bool shown) {
    if (shown == _held) return;
    setState(() => _held = shown);
    if (!shown) _cover();
    if (shown) widget.onMyNightSeen?.call();
  }

  /// The held night's panel, kept while the night is the same: a new `/me/`
  /// rebuilds this screen, and the very same widget is not built again (nor
  /// its picture laid out, nor repainted).
  MyNightPanel? _panel;

  Widget _panelOf(GameMe me) {
    final story = NightStory.of(me.report);
    if (_panel?.story != story) {
      _panel = MyNightPanel(key: _panelKey, story: story, slide: _slide);
    }
    return _panel!;
  }

  @override
  void dispose() {
    _covers?.cancel();
    _lets?.cancel();
    _slide.dispose();
    super.dispose();
  }
}
