import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../layout/set_words.dart';
import '../layout/space.dart';
import '../primitives/clock_banner.dart';
import '../primitives/countdown.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'board_card.dart';
import 'board_names.dart';
import 'board_pictures.dart';
import 'board_places.dart';
import 'board_type.dart';

/// The colours of the board's paper pieces, as their files are painted.
abstract final class BoardPaper {
  static const ink = Color(0xFF14152F);
  static const disc = Color(0xFF1C1E4A);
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

  /// [name] measured for its sign: whole, on as many lines as [fit] gives, and
  /// broken where the plan broke it, so no sign is wider than the board has
  /// room for.
  /// A single word too long for a line is parted inside it.
  factory BoardName.of(String name, Skin skin, NameFit fit) {
    final style = _style(skin, fit.size);
    final room = fit.lines == 1 ? double.infinity : fit.line + NameFit.give;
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

    var written = name;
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

  final String written;
  final double width;
  final TextStyle style;
  final int lines;

  /// How wide the token beside it is.
  final double token;

  static TextStyle _style(Skin skin, double size) =>
      skin.typography.nameSmall.sized(size, color: BoardPaper.ink, height: 1);

  /// The longest of [names] in text sizes, as [BoardPlaces] counts it.
  static ({double whole, double line}) longest(
    Iterable<String> names,
    Skin skin,
  ) {
    var (whole, line) = (0.0, 0.0);
    for (final name in names) {
      final wide = _wide(name, (size) => _style(skin, size));
      whole = math.max(whole, wide.whole);
      line = math.max(line, wide.line);
    }
    return (whole: whole, line: line);
  }
}

/// How wide [words] are on one line, whatever the phone's text size.
double _across(String words, TextStyle style) => SetWords.line(
  words,
  style,
  scaler: TextScaler.noScaling,
  direction: TextDirection.ltr,
).width;

/// How wide [words] are in text sizes: on one line, and the wider line of two,
/// broken between the words where that is narrowest.
({double whole, double line}) _wide(
  String words,
  TextStyle Function(double size) style,
) {
  const size = 100.0;
  double width(String part) => _across(part, style(size)) / size;

  final whole = width(words);
  var line = whole;
  for (final gap in ' '.allMatches(words)) {
    final broken = math.max(
      width(words.substring(0, gap.start)),
      width(words.substring(gap.end)),
    );
    line = math.min(line, broken);
  }
  return (whole: whole, line: line);
}

/// A friend's token and name on a strip of paper.
class BoardSign extends StatelessWidget {
  const BoardSign({
    super.key,
    required this.name,
    required this.paper,
    required this.token,
  });

  final BoardName name;
  final Widget paper;

  /// The disc is alone while it is not here.
  final ArtImage? token;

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
          child: DecoratedBox(
            decoration: const BoxDecoration(
              color: BoardPaper.disc,
              shape: BoxShape.circle,
            ),
            child: Padding(
              padding: EdgeInsets.all(name.token * 0.1),
              child: BoardPicture(token, side: name.token * 0.8),
            ),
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

/// The plain strip for a sign of [size]: the painted one nearest to it.
BoardPiece signPaper(Skin skin, Size size) {
  final shape = PieceShape.nearest(PieceShape.signs, size);
  return BoardPiece(BoardPictures.sign(skin.art, shape), shape: shape);
}

/// Where a finger takes a card that hangs, said aloud by its [name].
class BoardTouch extends StatelessWidget {
  const BoardTouch(this.name, {super.key, required this.onTap});

  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: name,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: onTap,
    ),
  );
}

/// "Center", once for the three center cards. The cards themselves are read out
/// one by one, so this is only seen.
class CenterSign extends StatelessWidget {
  const CenterSign({super.key, required this.places, required this.paper});

  final BoardPlaces places;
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
              NightCopy.centerLabel,
              style: context.skin.typography.body.sized(
                places.centerSignSize,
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

/// The sign at the top of the village board: what everyone is doing now, and
/// after a line the time left. The number has a place of its own, wide enough
/// for minutes and for seconds, so a second going by changes the number and
/// nothing else. With no [countdown] there is no place for one.
///
/// A title too long for its line takes two wherever that is larger, and is
/// otherwise written smaller. A larger text size never makes it smaller.
class BoardTitle extends StatelessWidget {
  const BoardTitle({
    super.key,
    required this.places,
    required this.title,
    required this.countdown,
  });

  final BoardPlaces places;
  final String title;
  final Countdown? countdown;

  /// The number's place: the widest a clock reads short of ten minutes. A
  /// longer time is written a little smaller in it.
  static double _slot(TextStyle style) =>
      math.max(_across('0:00', style), _across(ClockBanner.format(48), style)) +
      1;

  @override
  Widget build(BuildContext context) {
    final type = context.skin.typography;
    TextStyle written(double size) =>
        type.screenTitle.sized(size, height: 1.1, color: BoardPaper.ink);
    final before = places.big ? Space.lg : Space.md;
    TextStyle figures(double scale) => type.timer.sized(
      places.titleSize * scale * BoardPlaces.titleFigure,
      height: 1,
      color: BoardPaper.ink,
    );
    final slot = countdown == null ? 0.0 : _slot(figures(1));
    final wide = _wide(title, written);
    final height = places.titleHeight;

    // The words and the number grow together, as far as the words gain by it.
    var (size, lines, grown) = (0.0, 1, 1.0);
    for (var step = 0; ; step++) {
      final scale = math.min(1 + step * 0.05, places.titleScale);
      final clock = countdown == null ? 0.0 : slot * scale + 2 * before;
      double fits(double wide) => math.min(
        places.titleSize * scale,
        (places.titleWidest - 2 * before - clock - 1) / wide,
      );
      final one = fits(wide.whole);
      final two = math.min(fits(wide.line), (height - Space.sm) / 2.2);
      if (math.max(one, two) >= size) {
        (size, lines, grown) = (math.max(one, two), one >= two ? 1 : 2, scale);
      }
      if (scale == places.titleScale) break;
    }
    final clock = countdown == null ? 0.0 : slot * grown + 2 * before;
    final (style, figure) = (written(size), figures(grown));
    final width =
        (size * (lines == 1 ? wide.whole : wide.line)).ceilToDouble() + 1;
    final sign = Size(width + 2 * before + clock, height);
    final shape = PieceShape.nearest(PieceShape.titles, sign);
    return Padding(
      padding: EdgeInsets.only(top: places.titleTop),
      child: Center(
        child: SizedBox.fromSize(
          size: sign,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: PieceAsset(shape: shape, name: 'title'),
                ),
              ),
              Positioned(
                left: before,
                width: width,
                top: 0,
                bottom: 0,
                child: RepaintBoundary(
                  child: Semantics(
                    header: true,
                    child: Center(
                      child: Text(
                        title,
                        style: style,
                        textAlign: TextAlign.center,
                        maxLines: lines,
                        softWrap: lines > 1,
                        textScaler: TextScaler.noScaling,
                      ),
                    ),
                  ),
                ),
              ),
              if (countdown case final countdown?) ...[
                Positioned(
                  left: width + 2 * before,
                  width: 1.5,
                  top: sign.height * 0.16,
                  bottom: sign.height * 0.16,
                  child: ColoredBox(
                    color: BoardPaper.ink.withValues(alpha: 0.4),
                  ),
                ),
                Positioned(
                  right: before,
                  width: clock - 2 * before,
                  top: 0,
                  bottom: 0,
                  child: ClockTick(
                    countdown: countdown,
                    builder: (context, reading) {
                      final seconds = reading.seconds;
                      if (seconds == null) return const SizedBox.expand();
                      return FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          ClockBanner.format(seconds),
                          style: figure,
                          maxLines: 1,
                          softWrap: false,
                          textScaler: TextScaler.noScaling,
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
