import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../feel/press.dart';
import '../layout/set_words.dart';
import '../primitives/clock_banner.dart';
import '../primitives/countdown.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'board_card.dart';
import 'board_host.dart';
import 'board_names.dart';
import 'board_pictures.dart';
import 'board_places.dart';
import 'board_type.dart';

/// The colours of the board's paper pieces, as their files are painted.
abstract final class BoardPaper {
  static const ink = Color(0xFF14152F);

  /// The viewer's own sign: the words on its blue, and the disc under its token,
  /// which is drawn dark on it. Amber is the main button's alone.
  static const ownInk = Color(0xFFF3EAD8);
  static const ownDisc = Color(0xFFECE4D0);
}

/// A friend's name as their sign writes it.
@immutable
class BoardName {
  const BoardName._(
    this.written,
    this.width,
    this.style,
    this.lines,
    this.token,
  );

  /// [name] measured for its sign as [fit] says, on the lines [linesOf] gives
  /// it. No sign is wider than the board has room for: a word too long for a
  /// line is parted inside it.
  factory BoardName.of(
    String name,
    Skin skin,
    NameFit fit, {
    bool own = false,
  }) {
    final style = _style(
      skin,
      fit.size,
      own ? BoardPaper.ownInk : BoardPaper.ink,
    );
    final room = fit.line + NameFit.give;
    (double, int) lay(String words) =>
        SetWords(
          TextSpan(text: words, style: style),
          scaler: TextScaler.noScaling,
          direction: TextDirection.ltr,
        ).ask((#widestLine, room), (painter) {
          painter.layout(maxWidth: room);
          final lines = painter.computeLineMetrics();
          return (
            lines.fold(0.0, (most, line) => math.max(most, line.width)),
            lines.length,
          );
        });

    var written = _broken(name, skin).join('\n');
    var (width, lines) = lay(written);
    if (lines > fit.lines) {
      written = name.characters.join('\u200B');
      (width, lines) = lay(written);
    }
    return BoardName._(
      written,
      width.ceilToDouble() + 1,
      style,
      lines,
      fit.token,
    );
  }

  /// A name longer than this goes on two lines where it has a space.
  static const _oneLine = 12;

  /// The lines of [name]: broken between the words where that is narrowest.
  static List<String> _broken(String name, Skin skin) {
    if (name.characters.length <= _oneLine) return [name];
    return _halves(name, (size) => _style(skin, size)) ?? [name];
  }

  final String written;
  final double width;
  final TextStyle style;
  final int lines;

  /// How wide the token beside it is.
  final double token;

  static TextStyle _style(
    Skin skin,
    double size, [
    Color ink = BoardPaper.ink,
  ]) => skin.typography.nameSmall.sized(size, color: ink, height: 1);

  /// How each of [names] is written, whatever the size.
  static List<NameLines> linesOf(Iterable<String> names, Skin skin) => [
    for (final name in names)
      if (_broken(name, skin) case final lines)
        (
          line: lines
              .map((line) => wideIn(line, (size) => _style(skin, size)))
              .reduce(math.max),
          lines: lines.length,
        ),
  ];

  /// The longest of [names] in text sizes, as [BoardPlaces] counts it.
  static ({double whole, double line}) longest(
    Iterable<String> names,
    Skin skin,
  ) => (
    whole: names
        .map((name) => wideIn(name, (size) => _style(skin, size)))
        .fold(0, math.max),
    line: linesOf(names, skin).map((name) => name.line).fold(0, math.max),
  );
}

/// How wide [words] are on one line, whatever the phone's text size.
double acrossOf(String words, TextStyle style) => SetWords.line(
  words,
  style,
  scaler: TextScaler.noScaling,
  direction: TextDirection.ltr,
).width;

/// How wide [words] are on one line, in text sizes.
double wideIn(String words, TextStyle Function(double size) style) =>
    acrossOf(words, style(100)) / 100;

/// [words] on two lines, broken between two of them where that is narrowest;
/// null: there is only one.
List<String>? _halves(String words, TextStyle Function(double size) style) {
  var (least, halves) = (double.infinity, null as List<String>?);
  for (final gap in ' '.allMatches(words)) {
    final parts = [words.substring(0, gap.start), words.substring(gap.end)];
    final wide = parts.map((part) => wideIn(part, style)).reduce(math.max);
    if (wide < least) (least, halves) = (wide, parts);
  }
  return halves;
}

/// How wide [words] are on the narrowest two lines, or on the one there is.
double wideInTwo(String words, TextStyle Function(double size) style) =>
    (_halves(words, style) ?? [words])
        .map((part) => wideIn(part, style))
        .reduce(math.max);

/// A friend's token and name on a strip of paper.
class BoardSign extends StatelessWidget {
  const BoardSign({
    super.key,
    required this.name,
    required this.paper,
    required this.token,
    this.own = false,
  });

  final BoardName name;
  final Widget paper;
  final ArtImage? token;

  /// The viewer's.
  final bool own;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    fit: StackFit.expand,
    children: [
      paper,
      Positioned(
        left: BoardPlaces.signBefore,
        width: name.token,
        top: 0,
        bottom: 0,
        child: Center(
          child: SizedBox.square(
            dimension: name.token,
            child: BoardToken(token, own: own),
          ),
        ),
      ),
      Positioned(
        left: BoardPlaces.signBefore + name.token + BoardPlaces.signGap,
        width: name.width,
        top: 0,
        bottom: 0,
        child: Center(
          child: Text(
            name.written,
            style: name.style,
            maxLines: name.lines,
            softWrap: name.lines > 1,
            textScaler: TextScaler.noScaling,
          ),
        ),
      ),
    ],
  );
}

/// A friend's token as a round disc. Its picture is a square one, so only the
/// disc in it is drawn; the disc is plain while that is not here.
class BoardToken extends StatelessWidget {
  const BoardToken(this.art, {super.key, this.own = false});

  final ArtImage? art;

  /// Dark on bone, for the viewer's own sign.
  final bool own;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: TokenDisc(switch (art) {
      final art? => BoardHost.picture(context, art),
      null => null,
    }, own: own),
  );
}

class TokenDisc extends CustomPainter {
  const TokenDisc(this.picture, {required this.own});

  final ui.Image? picture;
  final bool own;

  /// How much of the picture's width the disc is: with its rim, and within it.
  static const _rim = 0.95;
  static const _within = 0.84;

  static const _plain = Color(0xFF1C1E4A);

  /// The picture's blue becomes the bone of the disc, its bone the ink.
  static final _dark = _between(
    (0.15, BoardPaper.ownDisc),
    (0.72, BoardPaper.ink),
  );

  /// The colours for a picture's brightness, from one to the other.
  static ColorFilter _between((double, Color) from, (double, Color) to) {
    List<double> row(double Function(Color) part) {
      final by = (part(to.$2) - part(from.$2)) / (to.$1 - from.$1);
      final start = (part(from.$2) - by * from.$1) * 255;
      return [0.3 * by, 0.59 * by, 0.11 * by, 0, start];
    }

    return ColorFilter.matrix([
      ...row((color) => color.r),
      ...row((color) => color.g),
      ...row((color) => color.b),
      0, 0, 0, 1, 0, //
    ]);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final paint = Paint()..color = own ? BoardPaper.ownDisc : _plain;
    if (picture case final picture?) {
      final scale = size.width / picture.width / (own ? _within : _rim);
      final matrix = Matrix4.translationValues(middle.dx, middle.dy, 0)
        ..scaleByDouble(scale, scale, 1, 1)
        ..translateByDouble(-picture.width / 2, -picture.height / 2, 0, 1);
      paint
        ..color = const Color(0xFF000000)
        ..shader = ui.ImageShader(
          picture,
          TileMode.clamp,
          TileMode.clamp,
          matrix.storage,
          filterQuality: FilterQuality.medium,
        );
      if (own) paint.colorFilter = _dark;
    }
    canvas.drawCircle(middle, size.shortestSide / 2, paint);
  }

  @override
  bool shouldRepaint(TokenDisc old) => old.picture != picture || old.own != own;
}

/// The plain strip for a sign of [size]: the painted one nearest to it.
BoardPiece signPaper(Skin skin, Size size) {
  final shape = PieceShape.nearest(PieceShape.signs, size);
  return BoardPiece(BoardPictures.sign(skin.art, shape), shape: shape);
}

/// A card that hangs, with its sign, where a finger takes it, said aloud by its
/// [name]. It answers a finger wherever something in it is drawn, and hands the
/// [builder] the press.
class BoardTouch extends StatelessWidget {
  const BoardTouch(
    this.name, {
    super.key,
    this.picked = false,
    this.hint,
    required this.onTap,
    required this.builder,
  });

  final String name;
  final bool picked;
  final String? hint;
  final VoidCallback onTap;
  final Widget Function(Animation<double> press) builder;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    selected: picked,
    label: name,
    hint: hint,
    onTap: onTap,
    child: Pressable(
      builder: (context, press, _) => GestureDetector(
        excludeFromSemantics: true,
        onTap: onTap,
        child: builder(press),
      ),
    ),
  );
}

/// The time left, in the title's place for it: a second going by redraws this
/// alone.
class BoardFigure extends StatelessWidget {
  const BoardFigure({super.key, required this.countdown, required this.style});

  final Countdown countdown;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => ClockTick(
    countdown: countdown,
    builder: (context, reading) {
      final seconds = reading.seconds;
      if (seconds == null) return const SizedBox.expand();
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          ClockBanner.format(seconds),
          style: style,
          maxLines: 1,
          softWrap: false,
          textScaler: TextScaler.noScaling,
        ),
      );
    },
  );
}

/// "Center", once for the three center cards. The cards themselves are read out
/// one by one, so this is only seen.
class CenterSign extends StatelessWidget {
  const CenterSign(
    this.words, {
    super.key,
    required this.size,
    required this.paper,
  });

  final String words;
  final double size;
  final Widget paper;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          paper,
          Center(
            child: Text(
              words,
              style: context.skin.typography.body.sized(
                size,
                color: BoardPaper.ink,
                height: 1,
              ),
              maxLines: 1,
              softWrap: false,
              textScaler: TextScaler.noScaling,
            ),
          ),
        ],
      ),
    );
  }
}
