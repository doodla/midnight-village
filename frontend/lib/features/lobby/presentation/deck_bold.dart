part of 'deck_screen.dart';

// 03 on the painted village board: what [DeckView] holds and does, handed to
// [SetupBoard]. Part of deck_screen.dart.

extension _DeckOnBoard on DeckViewState {
  Widget _onBoard() {
    final table = lobby.table;
    final off = lobby.deckOff ?? 0;
    final picked = lobby.pickedCards;
    return SetupBoard(
      key: _board,
      cards: DeckCopy.cards.fill({'n': picked}),
      players: DeckCopy.canPlay.fill({'n': math.max(0, picked - centreCards)}),
      sets: DeckCopy.chips,
      set: table.autoDeck ? table.deckChip?.index : null,
      onSet: (i) => widget.onChip(DeckChip.values[i]),
      roles: [
        for (final role in deckOrder)
          (
            role: role,
            count: lobby.tableCards[role] ?? 0,
            most: RoleConfig.maxCount(role),
          ),
      ],
      onRole: _tapped,
      onLongPress: (context, role) => unawaited(showRoleSheet(context, role)),
      counts: _counts(),
      times: _times(),
      lacks: -off,
      startsAtTimes: widget.startsAtTimes,
      notice: lobby.changesNotSent
          ? BoardSaid(
              message: BannerCopy.notSent,
              action: BannerCopy.tryAgain,
              onAction: widget.onRetry,
            )
          : null,
      foot: BoldFoot(
        words: [DeckCopy.done, deckFixWords(-9), deckFixWords(9)],
        main: off == 0
            ? PrimaryButton(label: DeckCopy.done, onPressed: leave)
            : PrimaryButton.locked(
                label: deckFixWords(off),
                onLockedTap: leave,
              ),
      ),
    );
  }

  /// One more of [role]; past the most it takes, all of them out.
  void _tapped(RoleId role) {
    final count = lobby.tableCards[role] ?? 0;
    final step = RoleConfig.stepSize(role);
    _change(role, count + step > RoleConfig.maxCount(role) ? -count : step);
  }

  List<SetupStep> _counts() {
    final seats = lobby.table.seats;
    final (least, most) = _seatsRange;
    final practice = lobby.practiceOn ? lobby.practiceCount : null;
    final onPractice = widget.onPractice;
    return [
      SetupStep(
        label: DeckCopy.players,
        value: seats == null ? DeckCopy.any : '$seats',
        widest: DeckCopy.any,
        onLabelLongPress: widget.onPracticeSwitch,
        onLower: switch (seats) {
          null => null,
          _ when seats > least => () => widget.onSeats(seats - 1),
          _ when lobby.table.autoDeck && least <= minSeats =>
            () => widget.onSeats(null),
          _ => null,
        },
        onHigher: switch (seats) {
          null => () => widget.onSeats(least),
          _ when seats < most => () => widget.onSeats(seats + 1),
          _ => null,
        },
      ),
      if (practice != null)
        SetupStep(
          label: DeckCopy.practice,
          value: '$practice',
          widest: DeckCopy.any,
          onLower: practice > 0 && onPractice != null
              ? () => onPractice(practice - 1)
              : null,
          onHigher: practice < lobby.practiceLimit && onPractice != null
              ? () => onPractice(practice + 1)
              : null,
        ),
    ];
  }

  /// The talk and the vote first: what a host changes.
  static const _order = [
    Length.talk,
    Length.vote,
    Length.night,
    Length.look,
    Length.nightMinimum,
    Length.doppelganger,
    Length.droppedPhone,
    Length.hostAway,
  ];

  List<SetupStep> _times() {
    final doppelganger = lobby.tableCards.containsKey(RoleId.doppelganger);
    SetupStep step(Length length, int seconds) {
      final (least, most) = lobby.rangeOf(length);
      return SetupStep(
        label: lengthLabel(length),
        caption: lengthCaption(length),
        value: lengthText(seconds, length),
        widest: _Lengths._widest(length, least, most),
        onLower: seconds > least
            ? () => widget.onLength(length, Length.down(seconds, least))
            : null,
        onHigher: seconds < most
            ? () => widget.onLength(length, Length.up(seconds, most))
            : null,
      );
    }

    return [
      for (final length in _order)
        if (length != Length.doppelganger || doppelganger)
          if (lobby.secondsOf(length) case final seconds?)
            step(length, seconds),
    ];
  }
}
