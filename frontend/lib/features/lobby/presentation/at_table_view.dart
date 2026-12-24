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
    this.leaving = false,
    this.notSent = false,
    this.leaveFailure,
    this.copied = false,
    this.onRetry,
    this.onShare,
    this.onEditDeck,
    this.onPlayWith,
    this.onDeal,
    this.onLeave,
    this.onGoHome,
    this.offered,
    this.freeing = false,
    this.onOffer,
    this.onFree,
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
  final bool leaving;
  final bool notSent;

  /// Why this phone's leave, or the seat it frees, did not go (its words,
  /// from copy).
  final RequestFailure? leaveFailure;
  final bool copied;
  final VoidCallback? onRetry;
  final ValueChanged<Uri>? onShare;
  final VoidCallback? onEditDeck;

  /// Fewer came: the host plays with who is here ("Play with {n}").
  final ValueChanged<int>? onPlayWith;
  final VoidCallback? onDeal;
  final VoidCallback? onLeave;
  final VoidCallback? onGoHome;

  /// The friend whose seat the host may free: a slip hangs from their name.
  /// [onOffer] brings another's (null: puts it away), [onFree] is the slip.
  final int? offered;
  final bool freeing;
  final ValueChanged<int?>? onOffer;
  final ValueChanged<LobbyPlayer>? onFree;

  bool get _host => lobby.hostId == viewerId;

  /// Whether the host may free [player]'s seat now.
  bool _mayFree(LobbyPlayer player) =>
      _host &&
      onOffer != null &&
      player.id != viewerId &&
      !player.practice &&
      !dealing &&
      !leaving &&
      !lobby.tableClosed &&
      lobby.startedGameId == null;

  LobbyPlayer? get _offered =>
      lobby.players.where((p) => p.id == offered && _mayFree(p)).firstOrNull;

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
    final full = lobby.isFull;
    final freed = _offered;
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
            } else if (!leaving &&
                !dealing &&
                lobby.startedGameId == null &&
                onLeave != null) {
              unawaited(_confirmLeave(context));
            }
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: roomy ? Space.md : Space.sm,
            children: [
              // A guest waits for the host: said by the screen's shape, no
              // sentence (playtest: Leave read as the one thing to do). Who
              // deals is the loudest line; Leave is a quiet word at the foot.
              if (!host)
                Semantics(
                  header: true,
                  child: FitWords(
                    TableCopy.hostDeals.fill({'host': lobby.hostName}),
                    style: skin.typography.headline,
                  ),
                ),
              _JoinCard(
                code: lobby.code,
                // With every place taken there is nobody to scan it: the code
                // alone, and the room is the street's.
                link: full ? null : link,
                onShare: onShare,
                headline: host,
                // Set for a number there is more to show (the places, the
                // deck): the QR code at its scannable least. A short screen
                // too, or the street starts below it.
                compact:
                    !roomy ||
                    seats != null ||
                    MediaQuery.heightOf(context) < Sizes.shortScreen,
              ),
              // Everyone here, a house each; the seats waited for stand dark.
              FriendStreet(
                // A new host's page gains and loses lines round it: the same
                // street goes on.
                key: const ValueKey('street'),
                fewest: minSeats,
                seats: seats,
                onTap: (friend) =>
                    onOffer?.call(friend.id == offered ? null : friend.id),
                offer: freed == null
                    ? null
                    : FriendOffer(
                        id: freed.id,
                        label: TableCopy.freeSeat.fill({
                          'name': freed.displayName,
                        }),
                        busy: freeing,
                        onTap: () => onFree?.call(freed),
                        onAway: () => onOffer?.call(null),
                      ),
                friends: [
                  for (final player in lobby.players)
                    StreetFriend(
                      id: player.id,
                      name: player.displayName,
                      token: player.token,
                      own: player.id == viewerId,
                      practice: player.practice,
                      // This phone is here: its own light never burns low.
                      away:
                          player.id != viewerId &&
                          (!player.connected || away.contains(player.id)),
                      taps: _mayFree(player),
                    ),
                ],
              ),
              // The game as set up, face up for everyone; the host's opens 03.
              // It steps back while the slip hangs over it.
              StepsBack(
                on: freed != null,
                child: _SetupPanel(
                  lobby: lobby,
                  host: host,
                  onEdit: onEditDeck,
                ),
              ),
              // A guest has no main button: Leave is a quiet word right under
              // what there is to see, not alone at the foot of an empty screen.
              if (!host)
                Center(
                  child: TextAction(
                    label: CommonCopy.leave,
                    busy: leaving,
                    onPressed: onLeave,
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (lobby.tableClosed)
          Notice(
            message: BannerCopy.tableClosed,
            action: BannerCopy.goHome,
            onAction: onGoHome,
          )
        else if (leaveFailure case final failure?)
          Notice(
            message: failure.words,
            action: failure.canRetry ? BannerCopy.tryAgain : null,
            onAction: failure.canRetry ? onRetry : null,
          )
        else if (notSent)
          Notice(
            message: BannerCopy.notSent,
            action: BannerCopy.tryAgain,
            onAction: onRetry,
          )
        // The button already says it when the table's new verdict agrees.
        else if (host &&
            refused != null &&
            refused != _dealWords() &&
            DealState.of(lobby) is! DeckDoesNotFit)
          Notice(message: refused)
        else if (copied)
          const Notice(message: BannerCopy.copied),
        // Fewer came: one tap sets the number to who is here. By the button
        // that waits for the others, never scrolled away from it.
        if (host &&
            !lobby.tableClosed &&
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
        // The host's Leave is a quiet word at the main button's side (it
        // asks first), so it never floats alone in the empty middle of the
        // screen.
        if (host)
          Builder(
            builder: (context) => Row(
              spacing: Space.md,
              children: [
                TextAction(
                  label: CommonCopy.leave,
                  busy: leaving,
                  onPressed: onLeave == null
                      ? null
                      : () => unawaited(_confirmLeave(context)),
                ),
                Expanded(child: _dealButton()),
              ],
            ),
          ),
      ],
    );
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
    WaitingFor(:final missing) => TableCopy.needMore.fill({'n': missing}),
    DeckDoesNotFit(:final off) => deckFixWords(off),
  };

  /// "Start the game", amber, only when the server says the deal would go.
  /// Never silently disabled (the app's rule): it says what to do and a tap
  /// does it. "Need {n} more" shares the table's link (the
  /// code is above; the places are drawn there); "Add 1 card" and "Remove 2
  /// cards" are the fix itself, a tap away: they open 03 where the count shows.
  /// A refusal this phone cannot name leaves it live: the deal's own answer
  /// says why.
  Widget _dealButton() {
    final label = _dealWords();
    void deal() => onDeal?.call();
    if (dealing) {
      return PrimaryButton(label: label, onPressed: deal, busy: true);
    }
    final link = this.link;
    final share = onShare;
    return switch (DealState.of(lobby)) {
      CanDeal() || CannotDeal() => PrimaryButton(label: label, onPressed: deal),
      DeckDoesNotFit() => PrimaryButton(
        label: label,
        onPressed: () => onEditDeck?.call(),
      ),
      // A change of this phone's on its way: the words wait for its answer.
      CanDealSoon() => PrimaryButton.waiting(
        label: label,
        reason: SpokenCopy.working,
      ),
      WaitingFor() =>
        link != null && share != null
            ? PrimaryButton.locked(label: label, onLockedTap: () => share(link))
            : PrimaryButton.waiting(label: label, reason: SpokenCopy.working),
    };
  }
}
