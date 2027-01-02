part of 'deck_screen.dart';

// 03's view (`DeckView`): the set-up page as drawn, with no providers.
// Part of deck_screen.dart.

/// The deck as the server's names to counts; [seats] the number a deck
/// started at an open table is for.
typedef DeckChanged = void Function(Map<String, int> roles, {int? seats});

/// 03 drawn from the lobby (the component sheet and the gallery draw it
/// too).
class DeckView extends StatefulWidget {
  const DeckView({
    super.key,
    required this.lobby,
    this.now,
    required this.onSeats,
    required this.onChip,
    required this.onDeck,
    required this.onLength,
    required this.onUse,
    this.onPracticeSwitch,
    this.onPractice,
    this.onRetry,
    this.dress,
  });

  /// How the screen is dressed (null: as the live screen, [defaultDress]).
  final Dress? dress;

  /// The dress the live screen has: the host steps from the table (paper) to
  /// here, so it is paper too (the owner, 23 November 2026: "some are paper,
  /// some are not").
  static const defaultDress = Dress.paper;

  final LobbyState lobby;

  /// The lobby at this instant: a card tapped before the frame that shows the
  /// tap before it changes that deck, not the one drawn (null: [lobby]).
  final ValueGetter<LobbyState>? now;
  final ValueChanged<int?> onSeats;
  final ValueChanged<DeckChip> onChip;
  final DeckChanged onDeck;
  final void Function(Length length, int seconds) onLength;
  final VoidCallback onUse;

  /// A hold on "Players": practice players on or off for this table (the
  /// hidden switch; nothing on screen offers it).
  final VoidCallback? onPracticeSwitch;

  /// How many practice players sit at the table.
  final ValueChanged<int>? onPractice;
  final VoidCallback? onRetry;

  @override
  State<DeckView> createState() => DeckViewState();
}

/// 03's state: the count's nudge, for the leave that shows it.
class DeckViewState extends State<DeckView> {
  final _nudge = GlobalKey<NudgeState>();

  /// "Try again" keeps its lantern when the text size moves it from beside the
  /// count to over it.
  final _sign = GlobalKey();

  /// The wrong count the host has been shown (by "Done" or Back): leaving
  /// with that same count again goes. Null while the count is right.
  int? _shownAt;

  // The grid reads one projection per update, not a new map of every role
  // for each card. Actions still read the live deck in _change.
  late Map<RoleId, int> _displayCards = lobby.tableCards;

  /// The deck has held a Doppelganger since the page was opened: its length
  /// has a row.
  late bool _doppelganger = _holdsDoppelganger;
  bool get _holdsDoppelganger => _displayCards.containsKey(RoleId.doppelganger);

  @override
  void didUpdateWidget(DeckView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _displayCards = lobby.tableCards;
    _doppelganger |= _holdsDoppelganger;
    if ((lobby.deckOff ?? 0) == 0) _shownAt = null;
  }

  LobbyState get lobby => widget.lobby;
  // Draw the snapshot above. Act on the latest state at the lift, even when
  // two steps or a socket message arrive before another frame is drawn.
  LobbyState get _current => widget.now?.call() ?? widget.lobby;
  DeckChanged get onDeck => widget.onDeck;

  /// "Done", and Back: with the right number of cards it leaves. With the
  /// wrong number the first one stays and nudges the count over it
  /// (the count says what to add or remove); the second leaves, so the
  /// host is never trapped (the table's code, to let friends in, is on 02,
  /// and 02's button is the way back here).
  void leave() {
    final off = lobby.deckOff;
    if (off == null || off == 0 || _shownAt == off) {
      widget.onUse();
      return;
    }
    _shownAt = off;
    _nudge.currentState?.nudge();
  }

  /// The number of players the table of [lobby] may be set to (the server's;
  /// before a server that sends none: who is here, at least 3, to 10).
  static (int, int) _seatsRange(LobbyState lobby) => switch (lobby.seatsRange) {
    [final least, final most] => (least, most),
    _ => (math.max(minSeats, lobby.seatedCount), 10),
  };

  /// A card in or out: the deck as it now stands, sent whole. All of it is
  /// read from the one lobby of this instant, never from the page's.
  void _change(RoleId role, int by) {
    final lobby = _current;
    final deck = {...lobby.tableCards};
    final next = (deck[role] ?? 0) + by;
    if (next < 0 || next > RoleConfig.maxCount(role)) return;
    deck[role] = next;
    onDeck(
      {
        for (final role in deckOrder)
          if ((deck[role] ?? 0) case final count when count > 0)
            role.displayName: count,
      },
      // A deck of one's own is for a number: an open table takes who is here.
      seats: lobby.table.seats == null ? _seatsRange(lobby).$1 : null,
    );
  }

  void _stepSeats({required bool higher}) {
    final step = _Players.nextSeats(_current, higher: higher);
    if (step != null) widget.onSeats(step.seats);
  }

  void _stepPractice({required bool higher}) {
    final lobby = _current;
    if (!lobby.practiceOn) return;
    final count = lobby.practiceCount;
    if (higher ? count >= lobby.practiceLimit : count <= 0) return;
    widget.onPractice?.call(higher ? count + 1 : count - 1);
  }

  void _stepLength(Length length, {required bool higher}) {
    final lobby = _current;
    final seconds = lobby.secondsOf(length);
    if (seconds == null) return;
    final (least, most) = lobby.rangeOf(length);
    if (higher ? seconds >= most : seconds <= least) return;
    widget.onLength(
      length,
      higher ? Length.up(seconds, most) : Length.down(seconds, least),
    );
  }

  @override
  Widget build(BuildContext context) => DressScope(
    dress: widget.dress ?? DeckView.defaultDress,
    // Everything the page reads or opens (the type, a card's sheet) is read
    // from a context UNDER the dress: this State's own is above it.
    child: _PageScope(view: widget, state: this, child: _page),
  );

  /// A change of the lobby reaches the [_Part]s that show it and nothing else;
  /// only "Not sent" coming or going builds the whole page again.
  late final Widget _page = _Part(
    read: (page) => page.lobby.changesNotSent,
    build: (context, notSent) => ScreenFrame(
      ground: GroundKind.night,
      // Practice players and a length's row come and go: what is under them
      // makes room, never jumps.
      body: GlideGround(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Space.lg,
          // Each on its own layer (a Glide is one): one that changes does not
          // paint the others.
          children: [
            RepaintBoundary(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Semantics(
                  header: true,
                  child: FitLine(
                    DeckCopy.headline,
                    style: context.skin.typography.headline,
                  ),
                ),
              ),
            ),
            RepaintBoundary(
              child: _Part(read: _Players.read, build: _players),
            ),
            Glide(
              id: 'chips',
              child: _Part(
                read: (page) => switch (page.lobby.table) {
                  final table when table.autoDeck => table.deckChip?.index,
                  _ => null,
                },
                build: (context, selected) => _Chips(
                  labels: DeckCopy.chips,
                  selected: selected,
                  onTap: (i) => widget.onChip(DeckChip.values[i]),
                ),
              ),
            ),
            Glide(
              id: 'cards',
              child: _Grid(
                onAdd: (role) => _change(role, RoleConfig.stepSize(role)),
                onRemove: (role) => _change(role, -RoleConfig.stepSize(role)),
              ),
            ),
            Glide(
              id: 'lengths',
              child: _Part(
                read: _Lengths.read,
                build: (context, rows) =>
                    _Lengths(rows: rows, onStep: _stepLength),
              ),
            ),
            Glide(
              id: 'notes',
              child: const Center(child: NotesLine()),
            ),
          ],
        ),
      ),
      // Always there, over "Done": a count that came with the first card
      // changed moved the cards from under the next tap. As wide as the cards.
      overFoot: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.gutter - FootRow.edge,
        ),
        child: Nudge(
          key: _nudge,
          child: _Part(
            read: (page) => (
              picked: page.lobby.pickedCards,
              // An open table's own deck fits whoever is here.
              need: page.lobby.cardsNeeded ?? page.lobby.pickedCards,
            ),
            build: (context, count) => DeckCount(
              picked: count.picked,
              need: count.need,
              sign: notSent ? KeyedSubtree(key: _sign, child: _notSent) : null,
            ),
          ),
        ),
      ),
      actions: [
        // An action, always "Done": a host who only changed a timer leaves
        // at once. With the wrong number of cards the first tap shows the
        // count (the page is not left to a table that cannot start by
        // accident), the second leaves.
        PrimaryButton(label: DeckCopy.done, onPressed: leave),
      ],
    ),
  );

  Widget get _notSent => Notice(
    message: BannerCopy.notSent,
    action: BannerCopy.tryAgain,
    onAction: () => widget.onRetry?.call(),
  );

  Widget _players(BuildContext context, _PlayersRead shows) => _Players(
    seats: shows.seats,
    present: shows.present,
    onLower: shows.canLower ? () => _stepSeats(higher: false) : null,
    onHigher: shows.canRaise ? () => _stepSeats(higher: true) : null,
    practice: shows.practice,
    onPracticeSwitch: shows.canSwitch
        ? () => widget.onPracticeSwitch?.call()
        : null,
    onPracticeStep: shows.canPractise ? _stepPractice : null,
  );
}

/// The [DeckView] as it is now, for the [_Part]s of its page.
class _PageScope extends InheritedModel<Length> {
  const _PageScope({
    required this.view,
    required this.state,
    required super.child,
  });

  final DeckView view;
  final DeckViewState state;

  @override
  bool updateShouldNotify(_PageScope old) => !identical(view, old.view);

  // Below a LayoutBuilder, even a notification that returns the same child
  // schedules layout. Only notify a timer row when its own seconds change.
  // The surrounding _Part still observes the list of lengths and ranges.
  static int? secondsOf(BuildContext context, Length length) =>
      InheritedModel.inheritFrom<_PageScope>(
        context,
        aspect: length,
      )!.view.lobby.secondsOf(length);

  @override
  bool updateShouldNotifyDependent(_PageScope old, Set<Length> lengths) =>
      lengths.any(
        (length) =>
            old.view.lobby.secondsOf(length) != view.lobby.secondsOf(length),
      );
}

/// A part of 03 that is built again only when what it shows changes: [read]
/// says what that is (compared by value, a list item by item), and [build]
/// draws it from that and nothing else of the lobby.
class _Part<T> extends StatefulWidget {
  const _Part({required this.read, required this.build});

  final T Function(DeckViewState page) read;
  final Widget Function(BuildContext context, T shows) build;

  @override
  State<_Part<T>> createState() => _PartState<T>();
}

class _PartState<T> extends State<_Part<T>> {
  (T,)? _shows;
  late Widget _drawn;

  static bool _same(Object? a, Object? b) =>
      a is List && b is List ? listEquals(a, b) : a == b;

  @override
  void didUpdateWidget(_Part<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _shows = null;
  }

  @override
  void reassemble() {
    super.reassemble();
    _shows = null;
  }

  @override
  Widget build(BuildContext context) {
    final page = context.dependOnInheritedWidgetOfExactType<_PageScope>()!;
    final now = widget.read(page.state);
    if (_shows case (final before,) when _same(before, now)) return _drawn;
    _shows = (now,);
    final build = widget.build;
    // The same widget is not built again; its own context keeps it true to
    // the skin and the text size.
    return _drawn = Builder(builder: (context) => build(context, now));
  }
}
