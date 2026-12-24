part of 'night_board.dart';

/// The pieces the night board is put together from (the board itself, its
/// labels and rule, the players' band, the strip, a player's card, a centre
/// card, "You"): the half of [_NightBoardState] that draws. The other half,
/// in night_board.dart, holds the picks, the fidgets and the screen around
/// the board. One class in two files, so each can be read whole.
mixin _NightBoardPieces on ConsumerState<NightBoard> {
  // What this half uses of the other, defined in [_NightBoardState].
  abstract List<NightPick> _picks;
  bool get _opened;
  GlobalKey get _clock;
  void _putAway();
  void _tap(NightPick pick);
  Widget _fidget(NightPick pick, Widget card);

  final _foot = GlobalKey();

  /// The foot keeps a finger meant for its last button off the card that came
  /// up ([cameUp], by the player's own Choose: the second half of a double
  /// tap) and off the button the table's move brought ([cameOnward]).
  void _guardFoot({required bool cameOnward, required bool cameUp}) {
    final guard = FootGuardScope.of(context);
    if (cameOnward && widget.onward != null) {
      guard?.arrive(byHand: false);
    } else if (cameUp && _opened) {
      guard?.arrive(byHand: true);
    }
  }

  /// The button, while a touch on it is its own and not the layer's: it leads
  /// onward, or it lets the touch go.
  RenderBox? _footTakes() {
    final takes =
        widget.onward != null || (FootGuardScope.of(context)?.asleep ?? false);
    final foot = takes ? _foot.currentContext?.findRenderObject() : null;
    return foot is RenderBox ? foot : null;
  }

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
              except: _footTakes,
              child: ExcludeSemantics(
                excluding: widget.onward != null,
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
          ),
      ],
    ),
  );

  /// The other seats in [layout]'s rows, then the band in front of the
  /// player; what is to spare (little: the cards grew to the room) goes in
  /// equal shares above the seats, between the rows, between them and the
  /// band and under the band, so no one gap is a dead band.
  Widget _board(
    BoardLayout layout,
    Size room,
    Widget Function(Widget card) wave,
  ) {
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
      for (final seat in widget.seats)
        if (seat.id != widget.selfId) seat,
    ];
    final me = widget.seats.firstWhere((s) => s.id == widget.selfId);
    var at = 0;
    final rows = [
      for (final count in layout.rows)
        [for (var i = 0; i < count; i++) others[at++]],
    ];
    Widget seat(NightSeat seat, int row) => ChangePart(
      name: ScreenPart.row(row),
      child: SizedBox(width: layout.column, child: wave(_player(seat, layout))),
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
            child: widget.prompt.kind.seats == null
                ? null
                : Align(
                    alignment: Alignment.topCenter,
                    child: _label(widget.prompt.kind.seats!),
                  ),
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
            child: widget.prompt.kind.seats == null ? null : _rule(context),
          ),
          SizedBox(height: share / 2),
          _band(context, me, layout, wave),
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
  Widget _band(
    BuildContext context,
    NightSeat me,
    BoardLayout layout,
    Widget Function(Widget card) wave,
  ) {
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
            _you(me, layout, wave, padding),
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
                      child: _label(
                        widget.prompt.kind.strip ?? NightCopy.centerLabel,
                      ),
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
                          child: wave(_center(i, layout)),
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

  /// A card that cannot join the pick being made sits dimmed (a sleeper's
  /// board has no pick to make: nothing dims).
  bool _dims(NightPick pick) =>
      !widget.prompt.sleeps && widget.prompt.rule.dims(pick, _picks);

  /// A dimmed card says to a screen reader that a tap still switches the
  /// pick: dimmed here is not switched off.
  String? _hint(NightPick pick) => _dims(pick) ? NightCopy.switchesPick : null;

  Widget _player(NightSeat seat, BoardLayout layout) {
    final pick = PlayerPick(seat.id);
    return _fidget(
      pick,
      FaceDownCard(
        size: FaceDownSize.board,
        cardWidth: layout.cardWidth,
        nameSize: layout.nameSize,
        nameHeight: layout.nameHeight,
        owner: seat.token,
        ownerName: seat.name,
        selected: _picks.contains(pick),
        dimmed: _dims(pick),
        semanticLabel: seat.name,
        semanticHint: _hint(pick),
        onTap: () => _tap(pick),
      ),
    );
  }

  Widget _center(int index, BoardLayout layout) {
    final pick = CenterPick(index);
    return _fidget(
      pick,
      FaceDownCard(
        size: FaceDownSize.board,
        cardWidth: layout.bandCard,
        caption: centerName(index),
        tilt: Tilt.scatter(index),
        selected: _picks.contains(pick),
        dimmed: _dims(pick),
        tapExtra: BoardLayout.bandPadding,
        semanticLabel: centerName(index),
        semanticHint: _hint(pick),
        onTap: () => _tap(pick),
      ),
    );
  }

  /// The player's own card on its paper place, face down ([OwnNightCard]):
  /// a tap anywhere on the place picks it, a hold anywhere on it shows
  /// [NightBoard.face].
  Widget _you(
    NightSeat seat,
    BoardLayout layout,
    Widget Function(Widget card) wave,
    EdgeInsets padding,
  ) {
    void pick() => _tap(const SelfPick());
    final hold = TeachingHold(
      target: NightCopy.you,
      face: widget.face,
      clearOf: widget.became || widget.face.pages.first.told != null
          ? _clock
          : null,
      open: _opened,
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
          child: wave(
            _fidget(
              const SelfPick(),
              OwnNightCard(
                cardWidth: layout.bandCard,
                nameSize: layout.nameSize,
                nameHeight: layout.youNameHeight,
                tapExtra: BoardLayout.bandPadding,
                owner: seat.token,
                selected: _picks.contains(const SelfPick()),
                teaching: teaching,
                onTap: pick,
              ),
            ),
          ),
        ),
      ),
    );
    return ChangePart(name: _bandPart(layout), child: hold);
  }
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
