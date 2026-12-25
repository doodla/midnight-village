part of 'at_table_screen.dart';

// 02 on the painted village board: what [AtTableView] knows, handed to
// [LobbyBoard]. Part of at_table_screen.dart.

extension _OnBoard on AtTableView {
  Widget _onBoard() {
    final chip = lobby.table.autoDeck ? lobby.table.deckChip : null;
    final talk = lobby.secondsOf(Length.talk);
    final said = _notice();
    return LobbyBoard(
      friends: [
        for (final player in lobby.players)
          LobbyFriend(
            id: player.id,
            name: player.displayName,
            token: player.token,
            // This phone is here: its own name is never dimmed.
            away:
                player.id != viewerId &&
                (!player.connected || away.contains(player.id)),
            practice: player.practice,
          ),
      ],
      self: viewerId,
      seats: lobby.table.seats,
      code: lobby.code,
      link: link,
      onShare: onShare,
      deck: LobbyDeck(
        title: chip == null ? null : deckChipLabel(chip),
        length: talk == null
            ? null
            : '${DeckCopy.talk} ${lengthText(talk, Length.talk)}',
        cards: lobby.tableCards,
        label: TableCopy.editDeck,
      ),
      onDeck: _host ? onEditDeck : null,
      notice: said == null ? null : BoardSaid.of(said),
      foot: Builder(
        builder: (context) =>
            BackHandler(onBack: () => _back(context), child: _foot(context)),
      ),
    );
  }

  Widget _foot(BuildContext context) {
    final leave = onLeave;
    return BoldFoot(
      settings: Sounds.available ? const TableSoundSwitch() : null,
      leaving: leaving,
      onLeave: leave == null
          ? null
          // The host's leaving hands the table on: it asks first.
          : _host
          ? () => unawaited(_confirmLeave(context))
          : leave,
      beside: _host && lobby.table.seats != null
          ? PaperScrap(
              label: TableCopy.playWith.fill({'n': lobby.seatedCount}),
              pinned: false,
              onTap: () => onPlayWith?.call(lobby.seatedCount),
            )
          : null,
      besideShown: _playWith != null,
      words: [
        TableCopy.start,
        TableCopy.needPlayers,
        TableCopy.needMore.fill({'n': 9}),
        // The longest a count of cards gets.
        deckFixWords(-9),
        deckFixWords(9),
      ],
      main: _host
          ? _dealButton()
          : Center(
              child: FitWords(
                TableCopy.hostDeals.fill({'host': lobby.hostName}),
                style: context.skin.typography.title.copyWith(
                  color: context.ground.text,
                ),
                textAlign: TextAlign.center,
              ),
            ),
    );
  }
}
