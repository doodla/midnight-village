part of 'night_board.dart';

/// What the board is laid out from: nothing here changes with a tap.
typedef _Table = ({
  List<NightSeat> seats,
  int selfId,
  String? seatsLabel,
  String? stripLabel,
});

/// Where a card stands: in [layout], and as the [wave]th of the cue's wave.
typedef _Place = ({BoardLayout layout, int wave, bool teaching});

/// What the taps have made of a card; [fidget]: a sleeper's latest on it.
typedef _Card = ({
  NightPick pick,
  _Place at,
  bool selected,
  bool dimmed,
  bool waves,
  int? fidget,
});

/// What the button shows: [done] at rest, or [locked], or what it [asks].
typedef _Choose = ({Words? done, Words? locked, Words? asks, ButtonTap? tap});

/// The pieces the night board is put together from (the board itself, its
/// labels and rule, the players' band, the strip, a player's card, a centre
/// card, "You"): the half of [_NightBoardState] that draws. The other half,
/// in night_board.dart, holds the picks, the fidgets and the screen around
/// the board. One class in two files, so each can be read whole.
///
/// Each piece is built again only when what it shows changes ([PartOf]): a pick
/// builds the cards it lifts, dims or lets down, not the board.
mixin _NightBoardPieces on ConsumerState<NightBoard> {
  // What this half uses of the other, defined in [_NightBoardState].
  bool get _opened;
  GlobalKey get _clock;
  void _putAway();
  void _tap(NightPick pick);

  /// The board with, over it while a result is up by itself, the layer that
  /// takes the first touch (and Back) and puts it away. The board keeps its
  /// place in the tree either way, so opening rebuilds nothing of it.
  Widget _withResult(Widget board) => BackHandler(
    open: _opened,
    onBack: _putAway,
    child: Stack(
      fit: StackFit.expand,
      children: [
        board,
        if (_opened)
          Positioned.fill(
            child: UntilTouched(
              child: Semantics(
                button: true,
                label: RoleSheetCopy.close,
                onTap: _putAway,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTapDown: (_) => _putAway(),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  /// The other seats in [layout]'s rows, then the band in front of the
  /// player; what is to spare (little: the cards grew to the room) goes in
  /// equal shares above the seats, between the rows, between them and the
  /// band and under the band, so no one gap is a dead band.
  Widget _board(
    _Table table,
    BoardLayout layout,
    Size room, {
    required bool teaching,
  }) {
    final spare = math.max(0.0, room.height - layout.used);
    // The board stands in the middle of the room: a share under the band
    // too, and the frame's gap under the clock banner counted in the first.
    final first = math.max(
      0.0,
      (spare + ScreenFrame.underSlot) / (layout.rows.length + 2) -
          ScreenFrame.underSlot,
    );
    final share = (spare - first) / (layout.rows.length + 1);
    final others = [
      for (final seat in table.seats)
        if (seat.id != table.selfId) seat,
    ];
    final me = table.seats.firstWhere((s) => s.id == table.selfId);
    var at = 0;
    final rows = [
      for (final count in layout.rows)
        [for (var i = 0; i < count; i++) (others[at], at++)],
    ];
    // The wave runs over the seats, left to right and top to bottom, then the
    // table's three, then "You".
    _Place place(int wave) => (layout: layout, wave: wave, teaching: teaching);
    Widget seat((NightSeat, int) of, int row) => ChangePart(
      name: ScreenPart.row(row),
      child: SizedBox(
        width: layout.column,
        child: _player(of.$1, place(of.$2)),
      ),
    );
    // Below the board's own DressScope: `context` here is the dressed one (the
    // State's own context is above it and always reads the plain dress).
    return Builder(
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: first),
          // Room for the Seer's "1 player", empty on every other board.
          SizedBox(
            height: layout.seatLabelRoom,
            child: switch (table.seatsLabel) {
              null => null,
              final label => Align(
                alignment: Alignment.topCenter,
                child: _label(label),
              ),
            },
          ),
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) SizedBox(height: BoardLayout.rowGap + share),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: BoardLayout.columnGap,
              children: [for (final s in row) seat(s, i)],
            ),
          ],
          SizedBox(height: share / 2),
          // The gap above the band: her rule with "or" on it, empty on every
          // other board, in the middle of it.
          SizedBox(
            height: layout.ruleRoom,
            child: table.seatsLabel == null ? null : _rule(context),
          ),
          SizedBox(height: share / 2),
          _band(context, table, me, [
            for (var i = 0; i < 4; i++) place(others.length + i),
          ]),
          SizedBox(height: share),
        ],
      ),
    );
  }

  /// A label on the board: a caption line in full ink, like the captions
  /// under the cards.
  Widget _label(String text) => Builder(
    // Read the ground where the label is drawn (the screen's own scope), for
    // the ink of its plate.
    builder: (context) => TextBacking(
      id: text,
      child: FitWords(
        text,
        textAlign: TextAlign.center,
        maxLines: 1,
        style: context.skin.typography.caption.copyWith(
          color: TextBacking.inkOf(context),
        ),
      ),
    ),
  );

  /// The Seer's thin rule with "or" on it, between her seats and the table's
  /// cards.
  Widget _rule(BuildContext context) {
    // Dressed up the word stands alone on its tag: no line either side.
    if (context.dress.isPaper) return Center(child: _label(NightCopy.seerOr));
    final line = Expanded(
      child: Container(height: 1, color: context.ground.hairline),
    );
    return Row(
      spacing: Space.md,
      children: [
        const SizedBox(width: Space.sm),
        line,
        _label(NightCopy.seerOr),
        line,
        const SizedBox(width: Space.sm),
      ],
    );
  }

  /// In front of the player: their own card on its paper place, and the
  /// table's three cards, dropped at a slant on a strip of the table.
  /// [places]: the three's, then "You"'s.
  Widget _band(
    BuildContext context,
    _Table table,
    NightSeat me,
    List<_Place> places,
  ) {
    final layout = places.first.layout;
    final skin = context.skin;
    const padding = EdgeInsets.symmetric(
      horizontal: BoardLayout.bandPaddingSide,
      vertical: BoardLayout.bandPadding,
    );
    return Center(
      child: SizedBox(
        height: layout.bandHeight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: BoardLayout.placeGap,
          children: [
            _you(me, places.last, padding),
            _strip(
              context,
              part: _bandPart(layout),
              // No padding under the cards: their cells reach into it
              // (`tapExtra`), so a tap is a thumb's height on a small card.
              padding: padding.copyWith(bottom: 0),
              plain: BoxDecoration(
                color: context.ground.panel,
                borderRadius: BorderRadius.circular(skin.shape.radius),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 3 * layout.bandCell + 2 * BoardLayout.tableCardGap,
                    height: layout.labelRoom,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: _label(table.stripLabel ?? NightCopy.centerLabel),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: BoardLayout.tableCardGap,
                    children: [
                      for (var i = 0; i < 3; i++)
                        SizedBox(
                          width: layout.bandCell,
                          child: _center(i, places[i]),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The band's part in a change: the row under the seats' rows.
  Object _bandPart(BoardLayout layout) => ScreenPart.row(layout.rows.length);

  /// The strip of the table the centre cards lie on: plain, a panel colour;
  /// dressed up, a panel of paper (a [PaperPiece]) with its shadow.
  Widget _strip(
    BuildContext context, {
    required Object part,
    required EdgeInsets padding,
    required BoxDecoration plain,
    required Widget child,
  }) => ChangePart(
    name: part,
    child: context.dress.isPaper
        ? PaperPiece(
            part: PaperPart.panel,
            id: #strip,
            child: Padding(padding: padding, child: child),
          )
        : Container(padding: padding, decoration: plain, child: child),
  );

  /// [face] as [card] stands: waving with the cue, and bobbing once for its
  /// latest idle tap.
  Widget _moving(_Card card, Widget face) => CueWave(
    play: card.waves,
    index: card.at.wave,
    distance: CueWave.boardLift,
    child: switch (card.fidget) {
      final tap? => CueWave(
        key: ValueKey(tap),
        play: true,
        index: 0,
        distance: CueWave.boardLift,
        child: face,
      ),
      null => face,
    },
  );

  /// A dimmed card says to a screen reader that a tap still switches the
  /// pick: dimmed here is not switched off.
  static String? _hint(_Card card) =>
      card.dimmed ? NightCopy.switchesPick : null;

  Widget _player(NightSeat seat, _Place at) => PartOf(
    read: (_NightBoardState board) => (
      name: seat.name,
      token: seat.token,
      card: board._cardOf(PlayerPick(seat.id), at),
    ),
    build: _playerCard,
  );

  Widget _playerCard(
    BuildContext context,
    ({String name, TokenId? token, _Card card}) shows,
  ) {
    final (:name, :token, :card) = shows;
    final layout = card.at.layout;
    return _moving(
      card,
      FaceDownCard(
        size: FaceDownSize.board,
        cardWidth: layout.cardWidth,
        nameSize: layout.nameSize,
        nameHeight: layout.nameHeight,
        owner: token,
        ownerName: name,
        selected: card.selected,
        dimmed: card.dimmed,
        semanticLabel: name,
        semanticHint: _hint(card),
        onTap: () => _tap(card.pick),
      ),
    );
  }

  Widget _center(int index, _Place at) => PartOf(
    read: (_NightBoardState board) =>
        (index: index, card: board._cardOf(CenterPick(index), at)),
    build: _centerCard,
  );

  Widget _centerCard(BuildContext context, ({int index, _Card card}) shows) {
    final (:index, :card) = shows;
    return _moving(
      card,
      FaceDownCard(
        size: FaceDownSize.board,
        cardWidth: card.at.layout.bandCard,
        caption: centerName(index),
        tilt: Tilt.scatter(index),
        selected: card.selected,
        dimmed: card.dimmed,
        tapExtra: BoardLayout.bandPadding,
        semanticLabel: centerName(index),
        semanticHint: _hint(card),
        onTap: () => _tap(card.pick),
      ),
    );
  }

  /// The player's own card on its paper place, face down ([OwnNightCard]):
  /// a tap anywhere on the place picks it, a hold anywhere on it shows
  /// [NightBoard.face].
  Widget _you(NightSeat seat, _Place at, EdgeInsets padding) => ChangePart(
    name: _bandPart(at.layout),
    child: PartOf(
      read: (_NightBoardState board) => (
        token: seat.token,
        face: board.widget.face,
        became: board.widget.became,
        opened: board._opened,
        padding: padding,
        card: board._cardOf(const SelfPick(), at),
      ),
      build: _yourCard,
    ),
  );

  Widget _yourCard(
    BuildContext context,
    ({
      TokenId? token,
      FaceContent face,
      bool became,
      bool opened,
      EdgeInsets padding,
      _Card card,
    })
    shows,
  ) {
    final (:token, :face, :became, :opened, :padding, :card) = shows;
    final layout = card.at.layout;
    void pick() => _tap(card.pick);
    return TeachingHold(
      target: NightCopy.you,
      face: face,
      clearOf: became || face.pages.first.steps != null ? _clock : null,
      open: opened,
      onRevealChanged: (shown) {
        if (!shown) _putAway();
      },
      // The place presses under a finger on it; on the card, the card alone.
      cover: (teaching) => Pressable(
        builder: (context, press, child) => GestureDetector(
          onTap: pick,
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          child: PaperCard(
            // Level with the strip's cards, which sit under its label.
            padding: padding.copyWith(
              top: padding.top + layout.labelRoom,
              bottom: 0,
            ),
            press: press,
            child: child!,
          ),
        ),
        child: SizedBox(
          width: layout.bandCell,
          child: _moving(
            card,
            OwnNightCard(
              cardWidth: layout.bandCard,
              nameSize: layout.nameSize,
              nameHeight: layout.youNameHeight,
              tapExtra: BoardLayout.bandPadding,
              owner: token,
              selected: card.selected,
              teaching: teaching,
              onTap: pick,
            ),
          ),
        ),
      ),
    );
  }
}
