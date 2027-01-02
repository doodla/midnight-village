part of 'join_screen.dart';

// 01's two ways in and its foot (part of join_screen.dart). Dressed in paper,
// 01 has exactly one amber plaque at any moment: "Join" once the code field
// holds a whole code (typed, scanned, or the link's), else "Start a table".
// The other way in is a bone scrap, or, beside a code not yet whole, the
// kit's locked form saying what it needs. The two keep their places when
// the plaque moves: only the paper changes.

/// Which of 01's ways in is the amber plaque.
enum JoinPlaque { start, join }

extension _JoinWays on _JoinViewState {
  /// "Join" beside the code, or alone under the name from a link. The plaque
  /// when the code is whole; else the kit's locked form saying what it needs
  /// in 01's own word for it, "Code" (a tap takes the cursor to what is
  /// missing: the name first, then the code).
  Widget _join({
    required JoinPlaque plaque,
    required String? code,
    required ButtonSize size,
    required JoinWay? busy,
  }) {
    if (plaque == JoinPlaque.start || code == null) {
      return PrimaryButton.locked(
        label: JoinCopy.codeHint,
        onLockedTap: _named ? _codeFocus.requestFocus : _needName,
        size: size,
      );
    }
    // Another request is on its way (Start a table): Join holds its words.
    if (busy == JoinWay.start) {
      return PrimaryButton.waiting(
        label: JoinCopy.join,
        reason: SpokenCopy.working,
        size: size,
      );
    }
    // Busy, Join keeps its amber and its reading (a tap does nothing: the
    // button ignores it and the flow sends one request at a time). With no
    // name it is still the plaque, and a tap leads to the name.
    return PrimaryButton(
      label: JoinCopy.join,
      onPressed: _named && !widget.seated
          ? () => widget.onJoin(_typedName, code)
          : _needName,
      busy: busy == JoinWay.join,
      size: size,
    );
  }

  /// "Start a table", in its own place under the code: the amber plaque
  /// while the code is not whole (with no name a tap leads to the name),
  /// else a small bone scrap in the same place.
  Widget _start({required JoinPlaque plaque, required JoinWay? busy}) {
    const size = ButtonSize.large;
    void act() => widget.onStart(_typedName);
    if (plaque == JoinPlaque.join) {
      return ConstrainedBox(
        constraints: BoxConstraints(minHeight: size.primaryHeight),
        child: Center(
          child: _scrap(
            label: JoinCopy.startTable,
            busy: busy,
            own: JoinWay.start,
            act: act,
          ),
        ),
      );
    }
    if (busy == JoinWay.join) {
      return PrimaryButton.waiting(
        label: JoinCopy.startTable,
        reason: SpokenCopy.working,
        size: size,
      );
    }
    return PrimaryButton(
      label: JoinCopy.startTable,
      onPressed: _named ? act : _needName,
      busy: busy == JoinWay.start,
      size: size,
    );
  }

  /// A way in on bone paper ("Join a table", or "Start a table" while Join
  /// is the plaque): with no name a tap leads to the name field; while
  /// another request is on its way it holds its words; [own] is the request
  /// this one made.
  Widget _scrap({
    required Words label,
    required JoinWay? busy,
    required JoinWay? own,
    required VoidCallback act,
  }) {
    const size = ButtonSize.large;
    if (!_named) {
      return SecondaryButton.locked(
        label: label,
        onLockedTap: _needName,
        size: size,
      );
    }
    if (own != null && busy == own) {
      return SecondaryButton(
        label: label,
        busy: true,
        onPressed: act,
        size: size,
      );
    }
    if (busy != null) {
      return SecondaryButton.waiting(
        label: label,
        reason: SpokenCopy.working,
        size: size,
      );
    }
    return SecondaryButton(label: label, onPressed: act, size: size);
  }
}

/// 01's quiet foot: "{n} at tables", how the last game went, and in an
/// Android browser "Get the app" (on the numbers' row, at its end; alone at
/// the end with no numbers), none of it from a table's link; last, always,
/// that notes are kept ([NotesLine]).
///
/// The numbers come from the server after the first frame, so their room is
/// kept from the first frame (the rule, the "{n} at tables" line, and for a
/// signed-in player the last game's line) and they appear in it: the form
/// above never moves when they land (the owner, 28 November 2026). Room for a
/// line that never comes is blank at the page's foot.
class _JoinFoot extends StatelessWidget {
  const _JoinFoot({
    required this.online,
    required this.lastWon,
    required this.link,
    required this.onGetApp,
  });

  final int? online;
  final bool? lastWon;

  final String? link;
  final VoidCallback? onGetApp;

  /// The frame's foot is wider than the form over it.
  static const _side = Space.gutter - FootRow.edge;

  @override
  Widget build(BuildContext context) {
    final style = context.skin.typography.lede.copyWith(
      color: context.ground.text,
    );
    final online = this.online;
    final won = lastWon;
    final stats = link == null;
    // The target's side padding overhangs the column, so the words end on
    // its edge; the 48 px target stays whole.
    final getApp = onGetApp == null
        ? null
        : Transform.translate(
            offset: const Offset(Space.sm, 0),
            child: TextAction(
              label: JoinCopy.getApp,
              onPressed: onGetApp,
              quiet: true,
            ),
          );
    // Their room is kept for everyone, so 01 has one shape whoever opens it,
    // and the title stands where the opening drew it.
    final numbers = stats
        ? _Numbers(
            online: _Arrives(
              here: online != null,
              child: FitWords(
                JoinCopy.online.fill({'n': online ?? 0}),
                style: style,
              ),
            ),
            last: _Arrives(
              here: won != null,
              child: FitWords(
                won ?? false ? JoinCopy.lastWon : JoinCopy.lastLost,
                style: style,
              ),
            ),
            style: style,
          )
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (stats)
          Padding(
            padding: const EdgeInsets.fromLTRB(_side, 0, _side, Space.xs),
            child: _Arrives(
              here: online != null || won != null,
              child: const Rule.divider(height: Space.mdPlus),
            ),
          ),
        // The settings' cog stands at their left.
        Padding(
          padding: const EdgeInsets.only(
            left: FootRow.words - FootRow.edge,
            right: _side,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (numbers != null && getApp != null)
                Row(
                  spacing: Space.sm,
                  children: [
                    Expanded(child: numbers),
                    getApp,
                  ],
                )
              else if (numbers != null)
                numbers
              else if (getApp != null)
                Align(alignment: AlignmentDirectional.centerEnd, child: getApp),
              // Every phone passes 01 before its first game, a link's guest too.
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: NotesLine(),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The two numbers of 01's foot, left and right on one line, or one under
/// the other where larger text does not leave the room. Told by the widest
/// they can be, never by what is in them: the answers land after 01 is
/// drawn, and the form above never moves for them. One under the other, each
/// keeps the height of the tallest it can be (a count of up to three digits):
/// beside "Get the app" larger text breaks some of the words into more rows
/// than others. They stand against each other, whichever lands first, so the
/// room left over is above the count and below the last game, never between.
class _Numbers extends StatelessWidget {
  const _Numbers({
    required this.online,
    required this.last,
    required this.style,
  });

  final Widget online;
  final Widget last;
  final TextStyle style;

  static final _widest = [
    [
      JoinCopy.online.fill({'n': 99999}),
    ],
    _lastWords,
  ];

  /// Three digits each: which digit is the widest is the font's to say.
  static final _onlineWords = [
    for (var digit = 1; digit <= 9; digit++) ...[
      JoinCopy.online.fill({'n': digit * 100}),
      JoinCopy.online.fill({'n': digit * 111}),
    ],
  ];
  static const _lastWords = [JoinCopy.lastWon, JoinCopy.lastLost];

  double _room(BuildContext context) {
    final base = DefaultTextStyle.of(context).style.merge(style);
    return [
      for (final either in _widest) SetWords.widestOf(context, either, base),
    ].fold(Space.md, (room, width) => room + width);
  }

  /// [line] at the [end] of the height of the tallest of [either] at [width].
  Widget _kept(
    BuildContext context,
    Widget line, {
    required List<String> either,
    required double width,
    required AlignmentGeometry end,
  }) => ConstrainedBox(
    constraints: BoxConstraints(
      minHeight: [
        for (final words in either)
          FitWords.heightOf(context, words, style: style, width: width),
      ].reduce(math.max),
    ),
    child: Align(alignment: end, heightFactor: 1, child: line),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => _room(context) <= box.maxWidth
        ? Row(
            spacing: Space.md,
            children: [
              Expanded(child: online),
              last,
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _kept(
                context,
                online,
                either: _onlineWords,
                width: box.maxWidth,
                end: AlignmentDirectional.bottomStart,
              ),
              _kept(
                context,
                last,
                either: _lastWords,
                width: box.maxWidth,
                end: AlignmentDirectional.topStart,
              ),
            ],
          ),
  );
}

/// A piece of 01's foot that comes from the server: its room is kept before
/// it is [here], and it fades in where it stands.
class _Arrives extends StatelessWidget {
  const _Arrives({required this.here, required this.child});

  final bool here;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: here ? 1 : 0,
    duration: Motion.quick,
    child: Visibility(
      visible: here,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: child,
    ),
  );
}
