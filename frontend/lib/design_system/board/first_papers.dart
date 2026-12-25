part of 'first_board.dart';

// The first page's papers: the name, the typed code and the ways to a table.

/// A line to type on, bare: its paper is under it, and all of it takes the
/// finger.
class _Line extends StatelessWidget {
  const _Line({
    required this.controller,
    required this.focus,
    required this.label,
    required this.style,
    required this.length,
    required this.formatter,
    required this.onEntered,
    required this.autofocus,
    this.hint,
    this.capitals = TextCapitalization.words,
    this.cursor = true,
    this.padding = EdgeInsets.zero,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final String label;
  final TextStyle style;
  final int length;
  final TextInputFormatter formatter;
  final VoidCallback onEntered;
  final bool autofocus;
  final TextStyle? hint;
  final TextCapitalization capitals;
  final bool cursor;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Semantics(
    textField: true,
    label: label,
    child: TextField(
      controller: controller,
      focusNode: focus,
      autofocus: autofocus,
      maxLength: length,
      inputFormatters: [formatter],
      textInputAction: TextInputAction.go,
      onSubmitted: (_) => onEntered(),
      textCapitalization: capitals,
      style: style,
      showCursor: cursor,
      cursorColor: style.color,
      expands: true,
      maxLines: null,
      minLines: null,
      keyboardType: TextInputType.text,
      textAlignVertical: TextAlignVertical.center,
      decoration: InputDecoration(
        hint: hint == null
            ? null
            : FitLine(
                label,
                style: hint,
                alignment: AlignmentDirectional.centerStart,
              ),
        counterText: '',
        isDense: true,
        filled: false,
        contentPadding: padding,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
      ),
    ),
  );
}

class _NamePaper extends StatelessWidget {
  const _NamePaper({
    required this.board,
    required this.places,
    required this.won,
  });

  final FirstBoard board;
  final FirstPlaces places;
  final bool? won;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([board.name, board.nameFocus]),
    builder: (context, _) {
      final own = board.name.text.isNotEmpty && !board.nameFocus.hasFocus;
      final edge = places.big ? 22.0 : 15.0;
      return PaperSheet(
        own ? LobbyPaper.amber : LobbyPaper.bone,
        child: LayoutBuilder(
          builder: (context, room) {
            final ink = context.skin.paper.text;
            final style = _whole(
              context.skin.typography.name.copyWith(
                color: ink,
                fontSize: places.nameSize,
                height: 1.1,
              ),
              board.name.text,
              room.maxWidth - 2 * edge - 4,
            );
            // The name and the line under it, together in the middle.
            final line = won == null ? 0.0 : 18.0 * places.text;
            final tall = places.nameSize * 1.1;
            final above = (room.maxHeight - tall - line) / 2;
            return Stack(
              fit: StackFit.expand,
              children: [
                MediaQuery.withNoTextScaling(
                  child: _Line(
                    controller: board.name,
                    focus: board.nameFocus,
                    label: JoinCopy.nameHint,
                    style: style,
                    hint: style.copyWith(color: context.skin.paper.quietText),
                    length: board.nameLength,
                    formatter: board.nameFormatter,
                    onEntered: board.onNameEntered,
                    autofocus: board.autofocusName,
                    padding: EdgeInsets.fromLTRB(edge, 0, edge, line),
                  ),
                ),
                if (won case final won?)
                  Positioned(
                    left: edge,
                    right: edge,
                    top: above + tall,
                    height: line,
                    child: IgnorePointer(
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: places.text,
                        child: FitLine(
                          won ? JoinCopy.lastWon : JoinCopy.lastLost,
                          style: context.skin.typography.bodyStrong.copyWith(
                            color: ink,
                            height: 1,
                          ),
                          alignment: AlignmentDirectional.centerStart,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      );
    },
  );

  /// [style] small enough for [name] to stand whole on one line [most] wide.
  static TextStyle _whole(TextStyle style, String name, double most) {
    final painter = TextPainter(
      text: TextSpan(text: name, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final wide = painter.width;
    painter.dispose();
    return wide <= most
        ? style
        : style.copyWith(fontSize: style.fontSize! * most / wide * 0.98);
  }
}

/// The code on its paper: a letter over each of its lines. The field itself is
/// laid over them, unseen.
class _CodePaper extends StatelessWidget {
  const _CodePaper({required this.board, required this.places});

  final FirstBoard board;
  final FirstPlaces places;

  @override
  Widget build(BuildContext context) => PaperSheet(
    LobbyPaper.navy,
    child: Builder(
      builder: (context) {
        final style = context.skin.typography.heroCode.copyWith(
          color: context.ground.text,
          fontSize: places.big ? 36 : 30,
          letterSpacing: 0,
          height: 1,
        );
        return MediaQuery.withNoTextScaling(
          child: Stack(
            children: [
              ExcludeSemantics(
                child: Center(
                  child: ListenableBuilder(
                    listenable: Listenable.merge([board.code, board.codeFocus]),
                    builder: (context, _) {
                      final typed = board.code.text;
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: Space.sm,
                        children: [
                          for (var i = 0; i < board.codeLength; i++)
                            _Cell(
                              letter: i < typed.length ? typed[i] : null,
                              here:
                                  i == typed.length && board.codeFocus.hasFocus,
                              style: style,
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
              Positioned.fill(
                // Its own marks would stand between the letters drawn above.
                child: TextSelectionTheme(
                  data: const TextSelectionThemeData(
                    selectionColor: Color(0x00000000),
                    selectionHandleColor: Color(0x00000000),
                  ),
                  child: _Line(
                    controller: board.code,
                    focus: board.codeFocus,
                    label: JoinCopy.codeHint,
                    style: style.copyWith(color: const Color(0x00000000)),
                    length: board.codeLength,
                    formatter: board.codeFormatter,
                    onEntered: board.onCodeEntered,
                    autofocus: board.autofocusCode,
                    capitals: TextCapitalization.characters,
                    cursor: false,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _Cell extends StatelessWidget {
  const _Cell({required this.letter, required this.here, required this.style});

  final String? letter;

  /// The next letter goes here.
  final bool here;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final size = style.fontSize!;
    return SizedBox(
      width: size + 1,
      height: size * 1.3,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (letter case final letter?) FitLine(letter, style: style),
          if (here)
            Positioned(
              left: Space.xxs,
              top: Space.xxs,
              bottom: Space.sm,
              width: 2,
              child: ColoredBox(color: style.color!),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 3,
            child: ColoredBox(color: style.color!),
          ),
        ],
      ),
    );
  }
}

/// A way to a table: a picture over two or three words, one button.
class _Way extends StatelessWidget {
  const _Way({
    required this.paper,
    required this.label,
    required this.onTap,
    required this.places,
    required this.picture,
    this.cells = 0,
  });

  final LobbyPaper paper;
  final Words label;
  final VoidCallback? onTap;
  final FirstPlaces places;
  final Widget? picture;

  /// The empty lines of a code of so many letters, where there is no picture.
  final int cells;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    enabled: onTap != null,
    label: label,
    onTap: onTap,
    excludeSemantics: true,
    child: Pressable(
      enabled: onTap != null,
      builder: (context, press, child) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: PressSink(press: press, by: PressSink.dip, child: child!),
      ),
      child: PaperSheet(
        paper,
        child: Builder(
          builder: (context) => Padding(
            padding: EdgeInsets.all(places.big ? Space.lgPlus : Space.md),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: places.big ? Space.md : Space.sm,
              children: [
                if (picture case final picture?)
                  Flexible(child: AspectRatio(aspectRatio: 1, child: picture))
                else
                  Row(
                    spacing: Space.xxs,
                    children: [
                      for (var i = 0; i < cells; i++)
                        Expanded(
                          child: SizedBox(
                            height: 3,
                            child: ColoredBox(color: context.ground.text),
                          ),
                        ),
                    ],
                  ),
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: places.text,
                  child: FitWords(
                    label,
                    textAlign: TextAlign.center,
                    style: context.skin.typography.bodyStrong.copyWith(
                      color: context.ground.text,
                      fontSize: places.big ? 20 : 16.5,
                      height: 1.12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// What a scan looks like: a camera inside a viewfinder's four corners. Never a
/// code: a code on a screen is one that works.
class _CameraPicture extends StatelessWidget {
  const _CameraPicture();

  @override
  Widget build(BuildContext context) => Drawn(
    DrawnKind.scanner,
    child: CustomPaint(
      painter: _CameraPainter(
        ink: context.ground.text,
        paper: context.ground.ground,
      ),
      child: const SizedBox.expand(),
    ),
  );
}

class _CameraPainter extends CustomPainter {
  const _CameraPainter({required this.ink, required this.paper});

  final Color ink;
  final Color paper;

  @override
  void paint(Canvas canvas, Size size) {
    ViewfinderBrackets(
      color: ink,
      stroke: size.width * 0.04,
      arm: 0.2,
    ).paint(canvas, size);
    canvas
      ..save()
      ..translate(size.width / 2, size.height * 0.52)
      ..scale(size.width / 100);
    final body = Paint()..color = ink;
    canvas
      ..drawPath(
        Path()..addPolygon(const [
          Offset(-29, -14),
          Offset(-13, -15),
          Offset(-8, -24),
          Offset(9, -23.5),
          Offset(13, -15),
          Offset(30, -13.5),
          Offset(29, 21),
          Offset(-1, 22),
          Offset(-30, 20.5),
        ], true),
        body,
      )
      ..drawCircle(const Offset(0, 3), 12.5, Paint()..color = paper)
      ..drawCircle(const Offset(0, 3), 8, body)
      ..drawCircle(const Offset(3, 0), 2.3, Paint()..color = paper)
      ..restore();
  }

  @override
  bool shouldRepaint(_CameraPainter old) =>
      old.ink != ink || old.paper != paper;
}
