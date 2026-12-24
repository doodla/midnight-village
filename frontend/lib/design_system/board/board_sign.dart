import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../primitives/clock_banner.dart';
import '../primitives/countdown.dart';
import '../skin/skin.dart';
import 'board_card.dart';
import 'board_pictures.dart';
import 'board_places.dart';

/// The colours of the board's paper pieces, as their files are painted.
abstract final class BoardPaper {
  static const ink = Color(0xFF14152F);
  static const disc = Color(0xFF1C1E4A);
}

/// A friend's name as their sign writes it.
@immutable
class BoardName {
  const BoardName._(this.written, this.width, this.style, this.lines);

  /// [name] measured for its sign: whole, on as many lines as the board gives.
  /// A single word too long for a line is parted inside it.
  factory BoardName.of(String name, Skin skin, BoardPlaces places) {
    final style = _style(skin, places.nameSize);
    (double, int) lay(String words) {
      final text =
          TextPainter(
            text: TextSpan(text: words, style: style),
            textDirection: TextDirection.ltr,
          )..layout(
            maxWidth: places.nameLines == 1 ? double.infinity : places.nameMost,
          );
      final lines = text.computeLineMetrics();
      final took = (
        lines.fold(0.0, (most, line) => math.max(most, line.width)),
        lines.length,
      );
      text.dispose();
      return took;
    }

    var written = name;
    var (width, lines) = lay(written);
    if (lines > places.nameLines) {
      written = name.characters.join('\u200B');
      (width, lines) = lay(written);
    }
    return BoardName._(written, width.ceilToDouble() + 1, style, lines);
  }

  final String written;
  final double width;
  final TextStyle style;
  final int lines;

  static TextStyle _style(Skin skin, double size) => skin.typography.nameSmall
      .copyWith(color: BoardPaper.ink, fontSize: size, height: 1);

  /// The width of the longest of [names] in text sizes, as [BoardPlaces]
  /// counts it.
  static double longest(Iterable<String> names, Skin skin) {
    const size = 100.0;
    var most = 0.0;
    for (final name in names) {
      final text = TextPainter(
        text: TextSpan(text: name, style: _style(skin, size)),
        textDirection: TextDirection.ltr,
      )..layout();
      most = math.max(most, text.width / size);
      text.dispose();
    }
    return most;
  }
}

/// A friend's token and name on a strip of paper.
class BoardSign extends StatelessWidget {
  const BoardSign({
    super.key,
    required this.places,
    required this.name,
    required this.paper,
    required this.shape,
    required this.token,
  });

  final BoardPlaces places;
  final BoardName name;
  final ui.Image paper;
  final PieceShape shape;
  final ui.Image? token;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    fit: StackFit.expand,
    children: [
      PieceImage(paper, shape: shape),
      Positioned(
        left: BoardPlaces.signBefore,
        width: places.token,
        top: 0,
        bottom: 0,
        child: Center(
          child: DecoratedBox(
            decoration: const BoxDecoration(
              color: BoardPaper.disc,
              shape: BoxShape.circle,
            ),
            child: Padding(
              padding: EdgeInsets.all(places.token * 0.1),
              child: RawImage(
                image: token,
                width: places.token * 0.8,
                height: places.token * 0.8,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
              ),
            ),
          ),
        ),
      ),
      Positioned(
        left: BoardPlaces.signBefore + places.token + BoardPlaces.signGap,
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

/// The sign at the top of the village board: what everyone is doing now, and
/// after a line the time left. The number has a place of its own, wide enough
/// for minutes and for seconds, so a second going by changes the number and
/// nothing else. With no [countdown] there is no place for one.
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
  static double _slot(TextStyle style) {
    double width(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    return math.max(width('0:00'), width(ClockBanner.format(48))) + 1;
  }

  @override
  Widget build(BuildContext context) {
    final type = context.skin.typography;
    final scale = MediaQuery.textScalerOf(
      context,
    ).scale(1).clamp(1.0, ClockBanner.maxScale);
    final size = places.titleSize * scale;
    final style = type.screenTitle.copyWith(
      fontSize: size,
      height: 1.15,
      color: BoardPaper.ink,
    );
    final figure = type.timer.copyWith(
      fontSize: size * 1.32,
      height: 1,
      color: BoardPaper.ink,
    );
    final words = TextPainter(
      text: TextSpan(text: title, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final before = places.big ? Space.lg : Space.md;
    final clock = countdown == null ? 0.0 : _slot(figure) + 2 * before;
    final most = places.size.width - 2 * Space.sm - 2 * before - clock;
    final written = math.min(words.width.ceilToDouble() + 1, most);
    final sign = Size(
      written + 2 * before + clock,
      math.max(words.height, figure.fontSize!) + (places.big ? 18 : 10),
    );
    words.dispose();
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
                width: written,
                top: 0,
                bottom: 0,
                child: RepaintBoundary(
                  child: Semantics(
                    header: true,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        title,
                        style: style,
                        maxLines: 1,
                        softWrap: false,
                        textScaler: TextScaler.noScaling,
                      ),
                    ),
                  ),
                ),
              ),
              if (countdown case final countdown?) ...[
                Positioned(
                  left: written + 2 * before,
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
