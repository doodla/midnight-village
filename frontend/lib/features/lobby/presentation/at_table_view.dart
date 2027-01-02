part of 'at_table_screen.dart';

// 02's view (`AtTableView`) and its rows of players: what is drawn, with no providers.
// Part of at_table_screen.dart.

/// 02 drawn from the lobby as [viewerId] sees it (the component sheet and
/// the gallery draw it too). [link] is the table's join link (none: the
/// code alone). A member is dimmed when the lobby says their phone dropped,
/// or when in [away] (the component sheet's state).
class AtTableView extends StatelessWidget {
  const AtTableView({
    super.key,
    required this.lobby,
    required this.viewerId,
    this.link,
    this.away = const {},
    this.dealing = false,
    this.still,
    this.leaving = false,
    this.notSent = false,
    this.leaveFailure,
    this.copied = false,
    this.onRetry,
    this.onShare,
    this.onEditDeck,
    this.onPlayWith,
    this.onUseOffer,
    this.onDeal,
    this.onLeave,
    this.onGoHome,
    this.onRename,
    this.dress,
  });

  /// How the screen is dressed (`ScreenFrame.dress`; null: as the screen
  /// above it).
  final Dress? dress;

  /// The dress the live screen has (`dress` null): the one source the test
  /// pages and their sweeps read, never a second constant.
  static const defaultDress = Dress.paper;

  final LobbyState lobby;
  final int viewerId;
  final Uri? link;
  final Set<int> away;
  final bool dealing;

  /// Whether the finger at work is the second half of a double tap that used
  /// the offered cards: it opens nothing in the deck.
  final ValueGetter<bool>? still;

  final bool leaving;
  final bool notSent;

  /// Why the server refused this phone's leave (its words, from copy).
  final RequestFailure? leaveFailure;
  final bool copied;
  final VoidCallback? onRetry;
  final ValueChanged<Uri>? onShare;
  final VoidCallback? onEditDeck;

  /// Fewer came: the host plays with who is here ("Play with {n}").
  final ValueChanged<int>? onPlayWith;

  /// The cards the server offers, used in one tap ([DeckDoesNotFit.offer]).
  final ValueChanged<CardOffer>? onUseOffer;
  final VoidCallback? onDeal;
  final VoidCallback? onLeave;
  final VoidCallback? onGoHome;

  /// A tap on the viewer's own name, with a context under the frame. Not
  /// while a deal or a leave is on its way, nor at a table that is gone.
  final ValueChanged<BuildContext>? onRename;

  bool get _host => lobby.hostId == viewerId;

  /// Nothing is taking this phone off the waiting table.
  bool get _staying =>
      !leaving && !dealing && lobby.startedGameId == null && !lobby.tableClosed;

  @override
  Widget build(BuildContext context) => DressScope(
    dress: dress ?? AtTableView.defaultDress,
    child: Builder(builder: _view),
  );

  Widget _view(BuildContext context) {
    final skin = context.skin;
    final host = _host;
    final refused = lobby.dealRefused;
    // A table nearly empty is about getting the others in: the picture and
    // the large code. Past that, who is here, the deck and Deal come first.
    final roomy = lobby.players.length <= Sizes.nearlyEmptyTable;
    // Who sits, practice changes of the host's on their way included.
    final present = lobby.seatedCount;
    final seats = lobby.table.seats;
    final spacing = roomy ? Space.md : Space.sm;
    // Back at the table asks first, for host and guest alike, with the
    // host's own "Stay" / "Leave"; a table that is gone goes home. Nothing
    // is asked while a deal or a leave is on its way.
    return ScreenFrame(
      ground: GroundKind.night,
      // Dressed up the village is the mood behind the whole screen, a
      // lantern lighting the table.
      mood: MoodKind.lantern,
      moodLight: MoodLight.high,
      topArt: roomy && !context.dress.isPaper ? skin.art.table : null,
      topArtLayout: TopArtLayout.banner,
      body: Builder(
        // Back asks from a context UNDER the frame (the sheet is lit as the
        // table is: `showSkinSheet` asserts it).
        builder: (context) => BackHandler(
          onBack: () {
            if (lobby.tableClosed) {
              onGoHome?.call();
            } else if (_staying && onLeave != null) {
              unawaited(_confirmLeave(context));
            }
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            // Round the rows, less what they take of it themselves.
            spacing: spacing - _Rows.reach,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _HostTitle(host: host ? null : lobby.hostName, gap: spacing),
                  _JoinCard(
                    code: lobby.code,
                    link: link,
                    onShare: onShare,
                    headline: host,
                    // Set for a number there is more to show (the places, the
                    // deck): the QR code at its scannable least.
                    compact: !roomy || seats != null,
                  ),
                  // At a number: who is here of it, an empty circle for each place
                  // not taken (compact, so the deck and Leave stay in view).
                  if (seats != null)
                    Padding(
                      padding: EdgeInsets.only(top: Space.sm + spacing),
                      child: SeatsLine(present: present, seats: seats),
                    ),
                ],
              ),
              _Rows(
                names: [for (final p in lobby.players) p.displayName],
                rows: [
                  for (final player in lobby.players)
                    _Row(
                      player: player,
                      own: player.id == viewerId,
                      // This phone is here: its own row is never dimmed.
                      away:
                          player.id != viewerId &&
                          (!player.connected || away.contains(player.id)),
                      onTap:
                          player.id == viewerId && _staying && onRename != null
                          ? () => onRename!(context)
                          : null,
                    ),
                ],
                own: switch (lobby.players.indexWhere(
                  (p) => p.id == viewerId,
                )) {
                  -1 => null,
                  final at => at,
                },
                spacing: spacing,
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: spacing,
                children: [
                  // Fewer came: one tap sets the number to who is here.
                  if (host &&
                      seats != null &&
                      present >= minSeats &&
                      present < seats)
                    Align(
                      child: SecondaryButton(
                        label: TableCopy.playWith.fill({'n': present}),
                        size: ButtonSize.compact,
                        onPressed: () => onPlayWith?.call(present),
                      ),
                    ),
                  // The game as set up, face up for everyone; the host's opens 03.
                  _SetupPanel(
                    lobby: lobby,
                    deal: DealState.of(lobby),
                    host: host,
                    still: still ?? () => false,
                    onEdit: onEditDeck,
                    onUseOffer: onUseOffer,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      // As wide as the page's papers: the foot's own column is too narrow for
      // a line and its action at large text.
      overFoot: switch (_notice(host: host, refused: refused)) {
        null => null,
        final notice => Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.gutter - FootRow.edge,
          ),
          child: notice,
        ),
      },
      actions: [
        // A guest has no main button: its place is bare, so what stands beside
        // it is where it is on every screen.
        if (host)
          _dealButton(context)
        else
          SizedBox(height: ButtonSize.large.primaryHeight),
      ],
      aside: Builder(
        builder: (context) => TextAction(
          label: CommonCopy.leave,
          busy: leaving,
          snug: true,
          onPressed: switch (onLeave) {
            null => null,
            final leave when !host => leave,
            _ => () => unawaited(_confirmLeave(context)),
          },
        ),
      ),
    );
  }

  /// What went wrong, or was done, over the foot; one at a time.
  Notice? _notice({required bool host, required String? refused}) {
    if (lobby.tableClosed) {
      return Notice(
        message: BannerCopy.tableClosed,
        action: BannerCopy.goHome,
        onAction: onGoHome,
      );
    }
    if (leaveFailure case final failure?) {
      return Notice(
        message: failure.words,
        action: failure.canRetry ? BannerCopy.tryAgain : null,
        onAction: failure.canRetry ? onRetry : null,
      );
    }
    if (notSent) {
      return Notice(
        message: BannerCopy.notSent,
        action: BannerCopy.tryAgain,
        onAction: onRetry,
      );
    }
    // The button already says it when the table's new verdict agrees.
    if (host &&
        refused != null &&
        refused != _dealWords() &&
        DealState.of(lobby) is! DeckDoesNotFit) {
      return Notice(message: refused);
    }
    return copied ? const Notice(message: BannerCopy.copied) : null;
  }

  /// The host leaves only after saying so again: the table moves to the
  /// next member the moment the host goes. Back asks it of anyone.
  Future<void> _confirmLeave(BuildContext context) async {
    final leave = await showSkinSheet<bool>(
      context,
      builder: (sheet) => SheetScaffold(
        actions: [
          Expanded(
            child: SecondaryButton(
              label: TableCopy.stay,
              size: ButtonSize.compact,
              onPressed: () => Navigator.of(sheet).pop(false),
            ),
          ),
          PrimaryButton.quiet(
            label: CommonCopy.leave,
            size: ButtonSize.compact,
            onPressed: () => Navigator.of(sheet).pop(true),
          ),
        ],
        child: const SizedBox.shrink(),
      ),
    );
    if (!context.mounted) return;
    (leave ?? false) ? onLeave?.call() : ControlTaps.instance.other();
  }

  /// The deal button's words, from the server's verdict ([DealState]): a
  /// button that cannot be taken says what to do, in place.
  Words _dealWords() => switch (DealState.of(lobby)) {
    CanDeal() || CanDealSoon() || CannotDeal() => TableCopy.start,
    NeedPlayers() => TableCopy.needPlayers,
    WaitingFor(:final missing) => TableCopy.needMore.fill({'n': missing}),
    DeckDoesNotFit(:final off, :final offer) =>
      offer?.wordsOver(lobby.tableCards) ?? deckFixWords(off),
  };

  /// "Start the game", amber, only when the server says the deal would go.
  /// Never silently disabled (the app's rule): it says what to do and a tap
  /// does it. "Need 3 players" and "Need {n} more" share the table's link (the
  /// code is above; the places are drawn there); "Add 1 card" and "Remove 2
  /// cards" are the fix itself, a tap away: they open 03 where the count shows.
  /// "Take out a Villager" does it: the server's offer, lifted in the deck.
  /// A refusal this phone cannot name leaves it live: the deal's own answer
  /// says why.
  Widget _dealButton(BuildContext context) {
    final label = _dealWords();
    void deal() => onDeal?.call();
    if (dealing) {
      return PrimaryButton(label: label, onPressed: deal, busy: true);
    }
    final link = this.link;
    final share = onShare;
    return switch (DealState.of(lobby)) {
      CanDeal() || CannotDeal() => PrimaryButton(label: label, onPressed: deal),
      DeckDoesNotFit(:final offer?) => PrimaryButton(
        label: label,
        onPressed: () => onUseOffer?.call(offer),
      ),
      DeckDoesNotFit() => PrimaryButton(
        label: label,
        onPressed: () => onEditDeck?.call(),
      ),
      // A change of this phone's on its way: the words wait for its answer.
      CanDealSoon() => PrimaryButton.waiting(
        label: label,
        reason: SpokenCopy.working,
      ),
      NeedPlayers() || WaitingFor() =>
        link != null && share != null
            ? PrimaryButton.locked(label: label, onLockedTap: () => share(link))
            : PrimaryButton.waiting(label: label, reason: SpokenCopy.working),
    };
  }
}

/// Who deals, a guest's title. A guest waits for the host: said by the
/// screen's shape, no sentence (playtest: Leave read as the one thing to do);
/// this is the loudest line. [host] null: this phone is the host's and has no
/// title; one handed the table while 02 is up keeps the title's room, empty,
/// so nothing under it moves.
class _HostTitle extends StatefulWidget {
  const _HostTitle({required this.host, required this.gap});

  final String? host;

  /// The room under the title.
  final double gap;

  @override
  State<_HostTitle> createState() => _HostTitleState();
}

class _HostTitleState extends State<_HostTitle> {
  /// The last host named since this 02 opened, whose line's room is kept.
  late String? _named = widget.host;

  @override
  void didUpdateWidget(_HostTitle old) {
    super.didUpdateWidget(old);
    _named = widget.host ?? _named;
  }

  @override
  Widget build(BuildContext context) {
    final named = _named;
    if (named == null) return const SizedBox.shrink();
    final title = Semantics(
      header: true,
      child: FitWords(
        TableCopy.hostDeals.fill({'host': named}),
        style: context.skin.typography.headline,
      ),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: widget.gap),
      child: widget.host == null
          ? Visibility(
              visible: false,
              maintainState: true,
              maintainAnimation: true,
              maintainSize: true,
              child: title,
            )
          : ScreenHead(child: title),
    );
  }
}

/// Everyone at the table, a row each; from [Sizes.twoUpPlayers] on, two to
/// a line, so the deck and Deal stay in view, where each half still has
/// [Sizes.playerColumn] and every name ([names]) fits its half at the
/// reading floor (names wrap between words or are set smaller, never cut,
/// never under the floor).
///
/// The viewer's own row ([own], its place in [rows]) takes a finger [reach]
/// above and below its paper, out of the gaps round it: no paper stands
/// elsewhere for it, and no other row is touched.
class _Rows extends StatelessWidget {
  const _Rows({
    required this.names,
    required this.rows,
    required this.own,
    required this.spacing,
  });

  /// What a row's paper lacks of a finger's 48, half of it on each side.
  static final reach = (Sizes.finger - PlayerRowSize.lobby.height) / 2;

  final List<String> names;
  final List<Widget> rows;
  final int? own;
  final double spacing;

  /// The least a name is set at in two-up rows: the reading floor, so the
  /// names stay readable and one size (past that, one row each).
  static const _least = ReadingFloor.act;

  /// The widest word of [names] in the rows' name face at [size].
  double _widestWord(BuildContext context, double size) {
    final style = PlayerRowSize.lobby
        .nameStyle(context.skin.typography)
        .copyWith(fontSize: size);
    return SetWords.widestOf(context, names.expand((n) => n.split(' ')), style);
  }

  /// [lines] under each other, [reach] kept above and below them all; line
  /// [mine] has its own.
  Widget _lines(List<Widget> lines, int? mine) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i <= lines.length; i++) ...[
        SizedBox(
          height:
              (i == 0 || i == lines.length ? reach : spacing) -
              (i == mine || i - 1 == mine ? reach : 0),
        ),
        if (i < lines.length) lines[i],
      ],
    ],
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      final half = (room.maxWidth - Space.xs) / 2;
      const size = PlayerRowSize.lobby;
      final nameRoom =
          half - Space.sm - size.token.size - size.gap - size.endPadding;
      // The size every name is set at: the role's own, or smaller where the
      // longest word needs it (a word's width is in step with the size).
      final full = size.nameStyle(context.skin.typography).fontSize!;
      final widest = _widestWord(context, full);
      final fitted = widest > nameRoom ? full * nameRoom / widest * 0.99 : full;
      if (rows.length < Sizes.twoUpPlayers ||
          half < Sizes.playerColumn ||
          fitted < _least) {
        return _lines(rows, own);
      }
      // Where the viewer's own pair begins.
      final mine = own;
      final pair = mine == null ? null : mine - mine % 2;
      return PlayerNameSize(
        size: fitted,
        child: _lines([
          for (var i = 0; i < rows.length; i += 2)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Space.xs,
              children: [
                for (final at in [i, i + 1])
                  Expanded(
                    child: Padding(
                      // Level with the viewer's own beside it.
                      padding: EdgeInsets.symmetric(
                        vertical: at != own && i == pair ? reach : 0,
                      ),
                      child: at < rows.length
                          ? rows[at]
                          : const SizedBox.shrink(),
                    ),
                  ),
              ],
            ),
        ], pair == null ? null : pair ~/ 2),
      );
    },
  );
}

/// A member's row; a dropped phone's whole row dimmed (its token more),
/// with no words, so it reads at a glance; a practice player's tagged
/// "Practice" (never dimmed: it has no phone to drop).
class _Row extends RetainedArt {
  const _Row({
    required this.player,
    required this.own,
    required this.away,
    this.onTap,
  });

  final LobbyPlayer player;
  final bool own;
  final bool away;
  final VoidCallback? onTap;

  @override
  bool sameDrawing(_Row previous) =>
      previous.player.id == player.id &&
      previous.player.token == player.token &&
      previous.player.displayName == player.displayName &&
      previous.player.practice == player.practice &&
      previous.own == own &&
      previous.away == away &&
      identical(previous.onTap, onTap);

  @override
  Widget draw(BuildContext context) {
    final row = PlayerRow(
      token: player.token,
      name: player.displayName,
      size: PlayerRowSize.lobby,
      own: own,
      practice: player.practice,
      away: away,
      around: EdgeInsets.symmetric(vertical: own ? _Rows.reach : 0),
      action: SpokenCopy.changeName,
      paperId: player.id,
      onTap: onTap,
    );
    if (!away) return row;
    // A sixth of the way from present to the skin's switched-off (its token
    // more): the row reads as away, its name still at the reading contrast.
    return Opacity(opacity: 1 - (1 - context.skin.dimmed) / 6, child: row);
  }
}
