part of 'deck_screen.dart';

// The pieces 03 is built from: the players stepper, the count (`DeckCount`, with
// `deckFixWords`, which 02's button uses too), the lengths, the chips and the grid of
// cards; and `showRoleSheet`, 03b: a card's details, which 02 opens too.
// Part of deck_screen.dart.

typedef _PlayersRead = ({
  int? seats,
  int present,
  bool canLower,
  bool canRaise,
  ({int count, int most})? practice,
  bool canSwitch,
  bool canPractise,
});

/// How many players the game is for: a stepper over the server's range
/// (never below who is here, never above what the table holds);
/// below 3, "Any" (an open table), while the deck is automatic and
/// no more than 3 are here; under the name who is here, of the number once
/// one is set (never a row of its own: the cards under it must not move).
/// A hold on the name switches practice players on or off ([onPracticeSwitch]); while on
/// ([practice]), a "Practice" stepper under it sets how many sit at the
/// table, 0 to the most the server says may.
class _Players extends StatelessWidget {
  const _Players({
    required this.seats,
    required this.present,
    required this.onLower,
    required this.onHigher,
    this.practice,
    this.onPracticeSwitch,
    this.onPracticeStep,
  });

  // No step and a step to "Any" are different. The latter sets seats to null.
  static ({int? seats})? nextSeats(LobbyState lobby, {required bool higher}) {
    final seats = lobby.table.seats;
    final (least, most) = DeckViewState._seatsRange(lobby);
    if (higher) {
      if (seats == null) return (seats: least);
      return seats < most ? (seats: seats + 1) : null;
    }
    if (seats == null) return null;
    if (seats > least) return (seats: seats - 1);
    // "Any" never quietly drops a deck of the host's own.
    if (lobby.table.autoDeck && least <= minSeats) return (seats: null);
    return null;
  }

  static _PlayersRead read(DeckViewState page) => (
    seats: page.lobby.table.seats,
    present: page.lobby.seatedCount,
    canLower: nextSeats(page.lobby, higher: false) != null,
    canRaise: nextSeats(page.lobby, higher: true) != null,
    practice: page.lobby.practiceOn
        ? (count: page.lobby.practiceCount, most: page.lobby.practiceLimit)
        : null,
    canSwitch: page.widget.onPracticeSwitch != null,
    canPractise: page.widget.onPractice != null,
  );

  final int? seats;
  final int present;
  final VoidCallback? onLower;
  final VoidCallback? onHigher;
  final ({int count, int most})? practice;
  final VoidCallback? onPracticeSwitch;
  final void Function({required bool higher})? onPracticeStep;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ground = context.ground;
    final seats = this.seats;
    final practice = this.practice;
    final onPracticeStep = this.onPracticeStep;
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
              onLower: onLower,
              onHigher: onHigher,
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
                onLower: practice.count > 0 && onPracticeStep != null
                    ? () => onPracticeStep(higher: false)
                    : null,
                onHigher:
                    practice.count < practice.most && onPracticeStep != null
                    ? () => onPracticeStep(higher: true)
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

// Row membership and ranges determine the shared layout. A change to one
// value affects only that row, like a change to one count in the card grid.
typedef _LengthRow = ({Length length, (int, int) range});

/// Every length the server has, each a row: its name and a stepper over its
/// value, within the range the server takes now, in [Length] order; the
/// Doppelganger's from the first one in the deck on, until the page is left (a
/// row that went with the card moved the cards at the end of the page). The
/// rows stay even: every
/// stepper as wide as the widest value any row can show (each row's own
/// range, not the most any length could be), so the glyphs line up, and
/// every name beside its stepper, or every name over it. A server that
/// sends no lengths: none. A tap is [onStep]; a sign held down runs on in its
/// row alone, and [onLength] is told where it stopped (every change is a
/// request of its own, sent after the ones before it).
class _Lengths extends StatelessWidget {
  const _Lengths({
    required this.rows,
    required this.onStep,
    required this.onLength,
  });

  static List<_LengthRow> read(DeckViewState page) {
    final lobby = page.lobby;
    return [
      for (final length in Length.values)
        if (length != Length.doppelganger || page._doppelganger)
          if (lobby.secondsOf(length) != null)
            (length: length, range: lobby.rangeOf(length)),
    ];
  }

  final List<_LengthRow> rows;
  final void Function(Length length, {required bool higher}) onStep;
  final void Function(Length length, int seconds) onLength;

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
    if (rows.isEmpty) return const SizedBox.shrink();
    final style = skin.typography.action.copyWith(color: ground.text);
    double width(String text) => SetWords.of(context, text, style).width;

    var widest = '';
    for (final (:length, range: (least, most)) in rows) {
      final own = _widest(length, least, most);
      if (width(own) > width(widest)) widest = own;
    }
    final stepperWidth = ValueStepper.widthFor(context, widest, style);
    return OutlinePanel(
      child: LayoutBuilder(
        builder: (context, room) {
          final beside = rows.every(
            (row) => LabelledStepper.roomFor(
              context,
              room.maxWidth,
              label: lengthLabel(row.length),
              style: style,
              stepperWidth: stepperWidth,
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Space.sm,
            children: [
              for (final row in rows)
                _LengthStepper(
                  key: ValueKey(row.length),
                  row: row,
                  widest: widest,
                  style: style,
                  beside: beside,
                  onStep: onStep,
                  onLength: onLength,
                ),
            ],
          );
        },
      ),
    );
  }
}

/// One length's row ([_Lengths]); while a sign of it is held, its own run.
class _LengthStepper extends StatefulWidget {
  const _LengthStepper({
    super.key,
    required this.row,
    required this.widest,
    required this.style,
    required this.beside,
    required this.onStep,
    required this.onLength,
  });

  final _LengthRow row;
  final String widest;
  final TextStyle style;
  final bool beside;
  final void Function(Length length, {required bool higher}) onStep;
  final void Function(Length length, int seconds) onLength;

  @override
  State<_LengthStepper> createState() => _LengthStepperState();
}

class _LengthStepperState extends State<_LengthStepper> {
  /// How far it has run, and how many of its two signs are down.
  ({int seconds, int signs})? _run;

  void _step({required bool higher}) {
    final (:length, range: (least, most)) = widget.row;
    final run = _run;
    if (run == null) return widget.onStep(length, higher: higher);
    setState(
      () => _run = (
        seconds: higher
            ? Length.up(run.seconds, most)
            : Length.down(run.seconds, least),
        signs: run.signs,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (:length, range: (least, most)) = widget.row;
    final set = _PageScope.secondsOf(context, length);
    if (set == null) return const SizedBox.shrink();
    final seconds = _run?.seconds ?? set;
    final onLength = widget.onLength;
    return LabelledStepper(
      label: lengthLabel(length),
      caption: lengthCaption(length),
      style: widget.style,
      beside: widget.beside,
      stepper: ValueStepper(
        value: lengthText(seconds, length),
        widest: widget.widest,
        lowerLabel: SpokenCopy.lower,
        higherLabel: SpokenCopy.higher,
        small: true,
        onLower: seconds > least ? () => _step(higher: false) : null,
        onHigher: seconds < most ? () => _step(higher: true) : null,
        // The last sign let go ends the run, also when the page has gone.
        onRunning: (down) {
          final run = _run ?? (seconds: seconds, signs: 0);
          final signs = run.signs + (down ? 1 : -1);
          void change() =>
              _run = signs > 0 ? (seconds: run.seconds, signs: signs) : null;
          mounted ? setState(change) : change();
          if (signs == 0) onLength(length, run.seconds);
        },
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

  /// The deck at the moment of a hold: a card is drawn again only when its own
  /// count changes, so the deck it was drawn with may be an old one.
  static Map<RoleId, int> _deckNow(BuildContext context) => context
      .getInheritedWidgetOfExactType<_PageScope>()!
      .state
      .lobby
      .tableCards;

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
      // The page already scrolls and every role is laid out. Keep a
      // boundary per card without a second viewport or keep-alive layer.
      final width = (room.maxWidth - (columns - 1) * _gap) / columns;
      return Column(
        spacing: Space.mdPlus,
        children: [
          for (var start = 0; start < deckOrder.length; start += columns)
            Row(
              spacing: _gap,
              children: [
                for (
                  var i = start;
                  i < start + columns && i < deckOrder.length;
                  i++
                )
                  SizedBox(
                    // A reflow must never hand an active press to another role.
                    key: ValueKey(deckOrder[i]),
                    width: width,
                    height: width / RoleCard.gridCellAspect,
                    child: IndexedSemantics(
                      index: i,
                      child: RepaintBoundary(child: _cell(deckOrder[i])),
                    ),
                  ),
              ],
            ),
        ],
      );
    },
  );

  Widget _cell(RoleId role) => _Part(
    read: (page) => page._displayCards[role] ?? 0,
    build: (context, count) => RoleCard(
      role: role,
      count: count,
      lit: count > 0,
      onTap: () => onAdd(role),
      // Open the sheet under the frame so it shares the page's skin.
      onLongPress: () =>
          unawaited(showRoleSheet(context, role, deck: _deckNow(context))),
      onRemove: () => onRemove(role),
      removeLabel: SpokenCopy.takeOut.fill({'role': role.displayName}),
    ),
  );
}

/// 03b: the role text over the screen it was held on, and "Close" (never
/// beside an action that changes the deck). It says what the card will say in
/// a game with [deck]; a role not in it yet is read as if it were added.
Future<void> showRoleSheet(
  BuildContext context,
  RoleId role, {
  required Map<RoleId, int> deck,
}) => showSkinSheet<void>(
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
    builder: (room) =>
        RoleSheetBody(role, inGame: {...deck.keys, role}, room: room),
  ),
);
