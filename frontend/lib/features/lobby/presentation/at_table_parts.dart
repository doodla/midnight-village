part of 'at_table_screen.dart';

// The pieces 02 is built from: the card that invites friends in, the set-up panel and
// the strip of the deck. Part of at_table_screen.dart.

/// The table's paper, two blocks: the QR code of the table's link with
/// "Scan to join" on it (its label, nothing else's), and the code to type
/// with its own label ("Code", 01's word) and Share. Nearly empty ([compact]
/// false): the QR code large and centred over the code. Past that, as short as
/// it can be: the QR code at its scannable least beside the code, or over it
/// where the code would have too little room (a narrow phone). [headline]:
/// "Scan to join" is the screen's headline (the host's). Without a link (no
/// web address known): the code alone.
class _JoinCard extends StatelessWidget {
  const _JoinCard({
    required this.code,
    required this.headline,
    required this.compact,
    this.link,
    this.onShare,
  });

  final String code;
  final bool headline;
  final bool compact;
  final Uri? link;
  final ValueChanged<Uri>? onShare;

  @override
  Widget build(BuildContext context) {
    final link = this.link;
    final share = onShare;
    return PaperCard(
      pinned: true,
      id: #join,
      lift: PaperLift.slab,
      padding: const EdgeInsets.symmetric(
        horizontal: Space.md,
        vertical: Space.sm,
      ),
      child: Builder(
        builder: (context) {
          final type = context.skin.typography;
          final ink = context.ground.text;
          final shareButton = link == null || share == null
              ? null
              // The skin has no art for sharing: the platform's glyph.
              : IconAction(
                  onPressed: () => share(link),
                  label: TableCopy.share,
                  icon: Icons.ios_share,
                );
          final codeOnly = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(JoinCopy.codeHint, style: type.caption.copyWith(color: ink)),
              FitLine(
                code,
                style: type.heroCode.copyWith(color: ink),
                alignment: AlignmentDirectional.centerStart,
              ),
            ],
          );
          final codeBlock = Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: codeOnly),
              ?shareButton,
            ],
          );
          if (link == null) return codeBlock;
          // Wraps between words beside a small QR code, never set small.
          final scan = Semantics(
            header: headline,
            child: FitWords(
              TableCopy.scan,
              style: type.action.copyWith(color: ink),
            ),
          );
          Widget qrBlock(double side) => SizedBox(
            width: side,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: Space.xs,
              children: [
                QrPicture(
                  data: link.toString(),
                  side: side,
                  semanticLabel: TableCopy.scan,
                ),
                Semantics(
                  header: headline,
                  child: FitLine(
                    TableCopy.scan,
                    style: type.action.copyWith(color: ink),
                  ),
                ),
              ],
            ),
          );
          const divider = Rule();
          return LayoutBuilder(
            builder: (context, room) {
              final beside =
                  room.maxWidth - Sizes.qrScannable - Space.md >=
                  MediaQuery.textScalerOf(context).scale(Sizes.joinCodeBeside);
              if (compact && beside) {
                // Short: "Scan to join" at the QR code's edge, beside it; a
                // hairline, then the code block.
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: Space.md,
                  children: [
                    QrPicture(
                      data: link.toString(),
                      side: Sizes.qrScannable,
                      semanticLabel: TableCopy.scan,
                    ),
                    Expanded(
                      child: SizedBox(
                        height: Sizes.qrScannable,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          // "Scan to join" has the column's whole width (beside
                          // Share it left one word alone on a second line);
                          // Share ends the hairline under it, and the code has
                          // the width below.
                          children: [
                            scan,
                            Row(
                              spacing: Space.xs,
                              children: [
                                Expanded(child: divider),
                                ?shareButton,
                              ],
                            ),
                            codeOnly,
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              }
              final side = compact
                  ? Sizes.qrScannable
                  : math.max(
                      Sizes.qrScannable,
                      math.min(room.maxWidth, Sizes.qrLargest),
                    );
              return Column(
                spacing: Space.md,
                children: [qrBlock(side), divider, codeBlock],
              );
            },
          );
        },
      ),
    );
  }
}

/// The game as set up, the same for everyone at the table: the chip (an
/// automatic deck) and the talk's length, then every role in the deck face
/// up with its count, in [deckOrder] (a tap or a hold reads it, 03b). The
/// host's opens 03 ("Edit") unless the deck is wrong and nothing is offered,
/// when the main button is the way in. The cards the server offers stand
/// lifted out of the host's deck; a tap on one is the button's. [still]: no
/// tap here does anything.
class _SetupPanel extends StatelessWidget {
  const _SetupPanel({
    required this.lobby,
    required this.deal,
    required this.host,
    required this.still,
    this.onEdit,
    this.onUseOffer,
  });

  final LobbyState lobby;
  final DealState deal;
  final bool host;
  final ValueGetter<bool> still;
  final VoidCallback? onEdit;
  final ValueChanged<CardOffer>? onUseOffer;

  @override
  Widget build(BuildContext context) {
    final type = context.skin.typography;
    final ink = context.ground.text;
    final chip = lobby.table.autoDeck ? lobby.table.deckChip : null;
    final talk = lobby.secondsOf(Length.talk);
    final cards = lobby.tableCards;
    final deal = this.deal;
    final gone = cardsGone(lobby.dealt, cards);
    final offer = host && deal is DeckDoesNotFit ? deal.offer : null;
    // One way in: while the button opens the cards, the button is it.
    final edit = host && (deal is! DeckDoesNotFit || offer != null)
        ? onEdit
        : null;
    void read(RoleId role) {
      if (!still()) {
        unawaited(showRoleSheet(context, role, deck: cards));
      }
    }

    // The panel's own room above and below the first line is the line's: the
    // sound switch's reach lies in it, so it makes the panel no taller.
    const reach = EdgeInsets.symmetric(vertical: Space.smPlus);
    return OutlinePanel(
      onTap: edit == null ? null : () => still() ? null : edit(),
      semanticLabel: edit == null ? null : TableCopy.editDeck,
      padding: const EdgeInsets.symmetric(horizontal: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, room) {
              final scaler = MediaQuery.textScalerOf(context);
              final oneLine = room.maxWidth >= scaler.scale(Sizes.setupLine);
              final words = talk == null
                  ? null
                  : Padding(
                      padding: oneLine
                          ? reach
                          : const EdgeInsets.only(bottom: Space.smPlus),
                      child: FitWords(
                        '${DeckCopy.talk} ${lengthText(talk, Length.talk)}',
                        style: type.action.copyWith(color: ink),
                      ),
                    );
              final deck = chip == null
                  ? null
                  : Padding(
                      padding: reach,
                      child: PresetChip(
                        label: deckChipLabel(chip),
                        selected: true,
                        onTap: null,
                      ),
                    );
              final ways = [
                if (Sounds.available) const TableSoundSwitch(),
                if (edit != null)
                  const Padding(
                    padding: reach,
                    child: ScrapLabel(TableCopy.editDeck),
                  ),
              ];
              if (oneLine) {
                return Row(
                  spacing: Space.sm,
                  children: [
                    ?deck,
                    // The talk's length: the room left, wrapping between
                    // words.
                    Expanded(child: words ?? const SizedBox.shrink()),
                    ...ways,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: Space.sm,
                    children: [
                      ?deck,
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: Space.sm,
                        children: ways,
                      ),
                    ],
                  ),
                  ?words,
                ],
              );
            },
          ),
          // The paper makes room for the line as the row closes up.
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : Motion.settle,
            curve: Motion.curve,
            alignment: Alignment.topLeft,
            child: gone == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(bottom: Space.smPlus),
                    child: Text(gone, style: type.action.copyWith(color: ink)),
                  ),
          ),
          if (cards.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.smPlus),
              child: _DeckStrip(
                cards: cards,
                offer: offer,
                onRead: read,
                onUseOffer: () => onUseOffer?.call(offer!),
              ),
            ),
        ],
      ),
    );
  }
}

/// The deck's cards face up as thumbnails, in balanced lines: one line
/// while the cards fit it at [Sizes.thumbLeast] of their size (they shrink to
/// share it), else as few lines as fit, the cards shared evenly, so no card
/// sits alone on a line of its own. The [offer]'s cards stand beside their
/// own kind, lifted ([_OfferedCard]); first, on more lines than one.
class _DeckStrip extends StatefulWidget {
  const _DeckStrip({
    required this.cards,
    required this.onRead,
    required this.onUseOffer,
    this.offer,
  });

  final Map<RoleId, int> cards;
  final CardOffer? offer;
  final ValueChanged<RoleId> onRead;
  final VoidCallback onUseOffer;

  @override
  State<_DeckStrip> createState() => _DeckStripState();
}

/// A place in the row: a role with its count, or one card offered ([sign]).
typedef _Place = ({RoleId role, int count, IconData? sign, int nth});

class _DeckStripState extends State<_DeckStrip>
    with SingleTickerProviderStateMixin {
  /// The cards that go lift off the paper, then those that come drop in.
  late final _moves = AnimationController(vsync: this, duration: Motion.scene)
    ..addStatusListener((at) {
      if (at.isCompleted) setState(() => _going = const []);
    });
  static const _rise = Interval(0, 0.6, curve: Curves.easeIn);
  static const _drop = Interval(0.4, 1, curve: Curves.easeOut);
  static const _fade = Interval(0.35, 0.6);

  /// The cards on their way out, from where each stood.
  List<({RoleId role, bool lifted, Rect from})> _going = const [];
  var _coming = <RoleId>{};
  final _spots = <Object, GlobalKey>{};

  GlobalKey _spot(_Place place) =>
      _spots.putIfAbsent((place.role, place.sign, place.nth), GlobalKey.new);

  @override
  void didUpdateWidget(_DeckStrip old) {
    super.didUpdateWidget(old);
    if (mapEquals(old.cards, widget.cards)) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    final ground = context.findRenderObject() as RenderBox?;
    Rect? stood(RoleId role, IconData? sign, int nth) {
      final spot = _spots[(role, sign, nth)]?.currentContext;
      final box = spot?.findRenderObject() as RenderBox?;
      if (ground == null || box == null || !box.hasSize) return null;
      return box.localToGlobal(Offset.zero, ancestor: ground) & box.size;
    }

    _going = [
      for (final MapEntry(key: role, value: was) in old.cards.entries)
        for (var n = 0; n < was - (widget.cards[role] ?? 0); n++)
          if (stood(role, Icons.remove, n) case final from?)
            (role: role, lifted: true, from: from)
          else if (stood(role, null, 0) case final from?)
            (role: role, lifted: false, from: from),
    ];
    // A card that stands there never leaves: one more of its kind changes its
    // number, and the offered one is the one that stays.
    _coming = {
      for (final MapEntry(key: role, value: now) in widget.cards.entries)
        if (now > 0 &&
            (old.cards[role] ?? 0) == 0 &&
            (old.offer?.add[role] ?? 0) == 0)
          role,
    };
    _moves.forward(from: 0);
  }

  @override
  void dispose() {
    _moves.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      GlideGround(child: LayoutBuilder(builder: _row)),
      for (final (:role, :lifted, :from) in _going)
        Positioned.fromRect(
          rect: from,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: FadeTransition(
                opacity: ReverseAnimation(
                  _moves.drive(CurveTween(curve: _fade)),
                ),
                child: SlideTransition(
                  position: _moves.drive(
                    Tween(
                      begin: Offset.zero,
                      end: const Offset(0, -_flight),
                    ).chain(CurveTween(curve: _rise)),
                  ),
                  child: Transform.rotate(
                    angle: lifted ? _OfferedCard._turn : 0,
                    child: RoleCard(
                      role: role,
                      size: lifted
                          ? RoleCardSize.mini
                          : RoleCardSize.thumbSmall,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );

  /// How far a card flies, in its own heights: off the paper.
  static const _flight = 2.0;

  Widget _glides(_Place place, Widget card) =>
      Glide(id: (place.role, place.sign, place.nth), child: card);

  Widget _placed(_Place place, Widget card) {
    final spot = KeyedSubtree(key: _spot(place), child: card);
    if (place.sign != null || !_coming.contains(place.role)) return spot;
    return FadeTransition(
      opacity: _moves.drive(CurveTween(curve: _drop)),
      child: SlideTransition(
        position: _moves.drive(
          Tween(
            begin: const Offset(0, -_flight / 2),
            end: Offset.zero,
          ).chain(CurveTween(curve: _drop)),
        ),
        child: spot,
      ),
    );
  }

  Widget _row(BuildContext context, BoxConstraints room) {
    const gap = Space.sm;
    final least = RoleCardSize.thumbSmall.thumbnail!.width * Sizes.thumbLeast;
    final offer = widget.offer;
    final out = offer?.out ?? const <RoleId, int>{};
    // Where some go others may come with the tap: those are not to choose.
    final add = out.isEmpty ? offer?.add ?? out : const <RoleId, int>{};
    final entries = <_Place>[
      for (final role in deckOrder) ...[
        if ((widget.cards[role] ?? 0) - (out[role] ?? 0) case final n
            when n > 0)
          (role: role, count: n, sign: null, nth: 0),
        // Each a card of its own: one minus on a card marked "2" read as
        // one going, or as none left.
        for (var n = 0; n < (out[role] ?? 0); n++)
          (role: role, count: 1, sign: Icons.remove, nth: n),
        for (var n = 0; n < (add[role] ?? 0); n++)
          (role: role, count: 1, sign: Icons.add, nth: n),
      ],
    ];
    final lifted = entries.where((e) => e.sign != null).length;
    final width = room.maxWidth - lifted * (_OfferedCard.width - least);
    final fit = math.max(1, ((width + gap) / (least + gap)).floor());
    final lines = (entries.length / fit).ceil();
    final perLine = (entries.length / lines).ceil();
    // On more lines than one the lifted ones come first, then what stays of
    // their kinds: a short phone's foot may cover the last line.
    final touched = {...out.keys, ...add.keys};
    final shown = lines == 1
        ? entries
        : [
            ...entries.where((e) => e.sign != null),
            ...entries.where((e) => e.sign == null && touched.contains(e.role)),
            ...entries.where(
              (e) => e.sign == null && !touched.contains(e.role),
            ),
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: gap,
      children: [
        for (var i = 0; i < entries.length; i += perLine)
          Row(
            spacing: gap,
            children: [
              for (final (k, place)
                  in shown
                      .sublist(i, math.min(i + perLine, entries.length))
                      .indexed)
                if (place.sign case final sign?)
                  _glides(
                    place,
                    _placed(
                      place,
                      _OfferedCard(
                        role: place.role,
                        sign: sign,
                        label: offer!.wordsOver(widget.cards),
                        onTap: widget.onUseOffer,
                        onRead: () => widget.onRead(place.role),
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: _glides(
                      place,
                      // Dressed up the cards are a fan (paint only: the tap targets are the
                      // row's cells).
                      Fanned(
                        gap: gap,
                        index: k,
                        count: math.min(perLine, entries.length - i),
                        child: _placed(
                          place,
                          RoleCard(
                            role: place.role,
                            size: RoleCardSize.thumbSmall,
                            count: place.count,
                            onTap: () => widget.onRead(place.role),
                            onLongPress: () => widget.onRead(place.role),
                          ),
                        ),
                      ),
                    ),
                  ),
            ],
          ),
      ],
    );
  }
}

/// A card the server offers to take out or put in: bigger than the deck's,
/// turned as if just picked up, its minus or plus on its corner. A tap is the
/// main button's; a hold reads it, as every card.
class _OfferedCard extends StatelessWidget {
  const _OfferedCard({
    required this.role,
    required this.sign,
    required this.label,
    required this.onTap,
    required this.onRead,
  });

  final RoleId role;
  final IconData sign;
  final String label;
  final VoidCallback onTap;
  final VoidCallback onRead;

  /// Wide enough for a finger; the row is no taller than it must be.
  static const width = Sizes.touch;
  static const _turn = -0.1;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Transform.rotate(
        angle: _turn,
        child: SizedBox(
          width: width,
          child: RoleCard(
            role: role,
            size: RoleCardSize.mini,
            tapLabel: label,
            onTap: onTap,
            onLongPress: onRead,
          ),
        ),
      ),
      Positioned(
        left: -Space.xs,
        top: -Space.xs,
        child: IgnorePointer(child: SignDisc(sign)),
      ),
    ],
  );
}
