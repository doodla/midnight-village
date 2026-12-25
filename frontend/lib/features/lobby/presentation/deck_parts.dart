part of 'deck_screen.dart';

// The pieces 03 is built from: the players stepper, the count (`DeckCount`, with
// `deckFixWords`, which 02's button uses too), the lengths, the chips and the grid of
// cards; and `showRoleSheet`, 03b: a card's details, which 02 opens too.
// Part of deck_screen.dart.

typedef _PlayersRead = ({
  int? seats,
  int present,
  (int, int) range,
  bool open,
  ({int count, int most})? practice,
  bool canSwitch,
  bool canPractise,
});

/// How many players the game is for: a stepper over the server's range
/// ([range]: never below who is here, never above what the table holds);
/// below 3, "Any" (an open table), while [open] (the deck is automatic) and
/// no more than 3 are here; under the name who is here, of the number once
/// one is set (never a row of its own: the cards under it must not move).
/// A hold on the name switches practice players on or off ([onPracticeSwitch]); while on
/// ([practice]), a "Practice" stepper under it sets how many sit at the
/// table, 0 to the most the server says may.
class _Players extends StatelessWidget {
  const _Players({
    required this.seats,
    required this.present,
    required this.range,
    required this.open,
    required this.onSeats,
    this.practice,
    this.onPracticeSwitch,
    this.onPractice,
  });

  static _PlayersRead read(DeckViewState page) => (
    seats: page.lobby.table.seats,
    present: page.lobby.seatedCount,
    range: DeckViewState._seatsRange(page.lobby),
    // "Any" never quietly drops a deck of the host's own.
    open: page.lobby.table.autoDeck,
    practice: page.lobby.practiceOn
        ? (count: page.lobby.practiceCount, most: page.lobby.practiceLimit)
        : null,
    canSwitch: page.widget.onPracticeSwitch != null,
    canPractise: page.widget.onPractice != null,
  );

  final int? seats;
  final int present;
  final (int, int) range;
  final bool open;
  final ValueChanged<int?> onSeats;
  final ({int count, int most})? practice;
  final VoidCallback? onPracticeSwitch;
  final ValueChanged<int>? onPractice;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ground = context.ground;
    final seats = this.seats;
    final (least, most) = range;
    final practice = this.practice;
    final onPractice = this.onPractice;
    return OutlinePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Space.sm,
        children: [
          LabelledStepper(
            label: DeckCopy.players,
            caption: seats == null
                ? DeckCopy.here.fill({'n': present})
                : TableCopy.seated.fill({'d': present, 'n': seats}),
            style: skin.typography.title.copyWith(color: ground.text),
            onLabelLongPress: onPracticeSwitch,
            stepper: ValueStepper(
              value: seats == null ? DeckCopy.any : '$seats',
              widest: DeckCopy.any,
              lowerLabel: SpokenCopy.lower,
              higherLabel: SpokenCopy.higher,
              onLower: switch (seats) {
                null => null,
                _ when seats > least => () => onSeats(seats - 1),
                _ when open && least <= minSeats => () => onSeats(null),
                _ => null,
              },
              onHigher: switch (seats) {
                null => () => onSeats(least),
                _ when seats < most => () => onSeats(seats + 1),
                _ => null,
              },
            ),
          ),
          if (practice != null)
            LabelledStepper(
              label: DeckCopy.practice,
              style: skin.typography.action.copyWith(color: ground.text),
              stepper: ValueStepper(
                value: '${practice.count}',
                widest: '${math.max(practice.most, 10)}',
                lowerLabel: SpokenCopy.lower,
                higherLabel: SpokenCopy.higher,
                small: true,
                onLower: practice.count > 0 && onPractice != null
                    ? () => onPractice(practice.count - 1)
                    : null,
                onHigher: practice.count < practice.most && onPractice != null
                    ? () => onPractice(practice.count + 1)
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}

/// What to do about [off] cards over (above 0) or under (below 0) what the
/// deal needs, in the player's words ("Remove 2 cards", "Add 1 card"): the
/// count's instruction on 03 and 02's one button.
Words deckFixWords(int off) => off > 0
    ? (off == 1 ? DeckCopy.removeCard : DeckCopy.removeCards.fill({'n': off}))
    : (off == -1 ? DeckCopy.addCard : DeckCopy.addCards.fill({'n': -off}));

/// The cards picked of the cards the deal needs, said in the player's words
/// on one line in one face ("14 of 12 · Remove 2 cards", "10 of 11 · Add 1
/// card", "11 of 11 cards"), and a pip for each: one per card needed, filled for a
/// card picked, empty for one still to add, and the cards over the need in the
/// danger ink, so a deck too big reads at a glance. No gap between them: the
/// count is what is said, the pips only show it.
///
/// As high whatever it says, and with [sign] beside it: it stands under the
/// cards, and must not move them.
class DeckCount extends StatelessWidget {
  const DeckCount({
    super.key,
    required this.picked,
    required this.need,
    this.sign,
  });

  final int picked;
  final int need;

  /// "Try again", when a change was not sent: in the pips' room, beside the
  /// words. At large letters, where it has none, over them.
  final Widget? sign;

  static const _besideUpTo = 1.2;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ground = context.ground;
    final off = picked - need;
    final count = DeckCopy.count.fill({'picked': picked, 'need': need});
    final words = off == 0
        ? count
        : DeckCopy.countFix.fill({
            'picked': picked,
            'need': need,
            'fix': deckFixWords(off),
          });
    final style = skin.typography.title.copyWith(
      color: off == 0 ? ground.text : ground.dangerText,
    );
    Widget line(String text) => FitLine(
      text,
      alignment: AlignmentDirectional.centerStart,
      style: style,
    );
    Widget said(List<Widget> children) => Semantics(
      liveRegion: true,
      label: words,
      child: ExcludeSemantics(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: children.last is Wrap ? Space.xs : 0,
          children: children,
        ),
      ),
    );

    final sign = this.sign;
    final scaler = MediaQuery.textScalerOf(context);
    // Two lines of its words and no less than the sign: the room of one line
    // and the pips, or of the words beside the sign.
    Widget room(Widget child) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: PaperScrap.touchHeight),
      child: Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          Visibility.maintain(
            visible: false,
            child: ExcludeSemantics(child: Text('\n', style: style)),
          ),
          child,
        ],
      ),
    );
    if (sign != null && scaler.scale(1) < _besideUpTo) {
      return room(
        Row(
          spacing: Space.sm,
          children: [
            // What to do has a line of its own.
            Expanded(
              child: said([line(count), if (off != 0) line(deckFixWords(off))]),
            ),
            sign,
          ],
        ),
      );
    }
    final slots = math.max(picked, need);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?sign,
        room(
          said([
            line(words),
            Wrap(
              spacing: Space.xxs,
              runSpacing: Space.xxs,
              children: [
                for (var i = 0; i < slots; i++)
                  SlotMark(
                    filled: i < picked,
                    size: Sizes.deckSlot,
                    ink: i >= need ? ground.dangerText : ground.text,
                    outline: ground.outline,
                  ),
              ],
            ),
          ]),
        ),
      ],
    );
  }
}

typedef _LengthRow = ({Length length, int seconds, (int, int) range});

/// Every length the server has, each a row: its name and a stepper over its
/// value, within the range the server takes now, in [Length] order; the
/// Doppelganger's from the first one in the deck on, until the page is left (a
/// row that went with the card moved the cards at the end of the page). The
/// rows stay even: every
/// stepper as wide as the widest value any row can show (each row's own
/// range, not the most any length could be), so the glyphs line up, and
/// every name beside its stepper, or every name over it. A server that
/// sends no lengths: none. While a sign is held its length runs here alone;
/// [onLength] is told where it stopped (every change is a request of its own,
/// sent after the ones before it).
class _Lengths extends StatefulWidget {
  const _Lengths({required this.rows, required this.onLength});

  static List<_LengthRow> read(DeckViewState page) {
    final lobby = page.lobby;
    return [
      for (final length in Length.values)
        if (length != Length.doppelganger || page._doppelganger)
          if (lobby.secondsOf(length) case final seconds?)
            (length: length, seconds: seconds, range: lobby.rangeOf(length)),
    ];
  }

  final List<_LengthRow> rows;
  final void Function(Length length, int seconds) onLength;

  @override
  State<_Lengths> createState() => _LengthsState();
}

class _LengthsState extends State<_Lengths> {
  /// The lengths with a sign held: how far each has run, and how many of its
  /// two signs are down.
  final _running = <Length, ({int seconds, int signs})>{};

  /// A sign of [row] is held, or let go; the last one let go ends the run,
  /// also when the page has gone meanwhile.
  void _runs(
    _LengthRow row,
    void Function(Length length, int seconds) onLength, {
    required bool running,
  }) {
    final length = row.length;
    final ran = _running[length] ?? (seconds: row.seconds, signs: 0);
    final signs = ran.signs + (running ? 1 : -1);
    void change() => signs > 0
        ? _running[length] = (seconds: ran.seconds, signs: signs)
        : _running.remove(length);
    mounted ? setState(change) : change();
    if (signs == 0) onLength(length, ran.seconds);
  }

  void _step(Length length, int seconds) {
    final ran = _running[length];
    if (ran == null) return widget.onLength(length, seconds);
    setState(() => _running[length] = (seconds: seconds, signs: ran.signs));
  }

  /// The widest text a length shows anywhere in its range (by characters:
  /// the steps from [least] to [most]).
  static String _widest(Length length, int least, int most) {
    var widest = lengthText(least, length);
    for (var v = least; v < most;) {
      v = Length.up(v, most);
      final text = lengthText(v, length);
      if (text.length >= widest.length) widest = text;
    }
    return widest;
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ground = context.ground;
    if (widget.rows.isEmpty) return const SizedBox.shrink();
    final style = skin.typography.action;
    double width(String text) => SetWords.of(context, text, style).width;

    var widest = '';
    for (final (:length, seconds: _, range: (least, most)) in widget.rows) {
      final own = _widest(length, least, most);
      if (width(own) > width(widest)) widest = own;
    }
    final rows = [
      for (final row in widget.rows) _row(row, widest, style, ground.text),
    ];
    return OutlinePanel(
      child: LayoutBuilder(
        builder: (context, room) {
          final beside = rows.every(
            (row) => row.fitsBeside(context, room.maxWidth),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Space.sm,
            children: [
              for (final row in rows)
                LabelledStepper(
                  key: row.key,
                  label: row.label,
                  caption: row.caption,
                  style: row.style,
                  stepper: row.stepper,
                  beside: beside,
                ),
            ],
          );
        },
      ),
    );
  }

  LabelledStepper _row(
    _LengthRow row,
    String widest,
    TextStyle type,
    Color ink,
  ) {
    final (:length, seconds: set, range: (least, most)) = row;
    final seconds = _running[length]?.seconds ?? set;
    final onLength = widget.onLength;
    return LabelledStepper(
      key: ValueKey(length),
      label: lengthLabel(length),
      caption: lengthCaption(length),
      style: type.copyWith(color: ink),
      stepper: ValueStepper(
        value: lengthText(seconds, length),
        widest: widest,
        lowerLabel: SpokenCopy.lower,
        higherLabel: SpokenCopy.higher,
        small: true,
        onLower: seconds > least
            ? () => _step(length, Length.down(seconds, least))
            : null,
        onHigher: seconds < most
            ? () => _step(length, Length.up(seconds, most))
            : null,
        onRunning: (running) => _runs(row, onLength, running: running),
      ),
    );
  }
}

/// A row of preset chips; [selected] lifted and outlined.
class _Chips extends StatelessWidget {
  const _Chips({required this.labels, this.selected, required this.onTap});

  final List<String> labels;
  final int? selected;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: Space.sm,
    runSpacing: Space.sm,
    children: [
      for (final (i, label) in labels.indexed)
        PresetChip(
          label: label,
          selected: i == selected,
          onTap: () => onTap(i),
        ),
    ],
  );
}

/// Every role, face up, lit with its count when in the deck: a tap puts one
/// in, a lit card's minus takes one out, a hold reads it. Three across, or
/// two where three would set a name ("Doppelganger") under the 14 px
/// caption floor (a 320-wide phone, large text).
class _Grid extends StatelessWidget {
  const _Grid({required this.onAdd, required this.onRemove});

  final ValueChanged<RoleId> onAdd;
  final ValueChanged<RoleId> onRemove;

  static const _gap = Space.md;

  /// The widest role name as the grid sets it.
  static double _widestName(BuildContext context) => SetWords.widestOf(
    context,
    deckOrder.map((role) => role.displayName),
    context.skin.typography.badge,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      final name = _widestName(context);
      final columns = room.maxWidth >= 3 * name + 2 * _gap ? 3 : 2;
      return GridView.count(
        crossAxisCount: columns,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: Space.mdPlus,
        crossAxisSpacing: _gap,
        childAspectRatio: RoleCard.gridCellAspect,
        children: [
          for (final role in deckOrder)
            _Part(
              read: (page) => page.lobby.tableCards[role] ?? 0,
              build: (context, count) => RoleCard(
                role: role,
                count: count,
                lit: count > 0,
                onTap: () => onAdd(role),
                // From this widget's own context: under the page's frame, so
                // the sheet is lit and dressed as the page is.
                onLongPress: () => unawaited(showRoleSheet(context, role)),
                onRemove: () => onRemove(role),
                removeLabel: SpokenCopy.takeOut.fill({
                  'role': role.displayName,
                }),
              ),
            ),
        ],
      );
    },
  );
}

/// 03b: the role text over the screen it was held on, and "Close" (never
/// beside an action that changes the deck).
Future<void> showRoleSheet(BuildContext context, RoleId role) =>
    showSkinSheet<void>(
      context,
      builder: (sheet) => SheetScaffold.sized(
        actions: [
          const Spacer(),
          // Quiet: the screen under the sheet keeps the one amber.
          SheetClose(
            label: RoleSheetCopy.close,
            onPressed: () => Navigator.of(sheet).pop(),
          ),
        ],
        builder: (room) => RoleSheetBody(role, room: room),
      ),
    );
