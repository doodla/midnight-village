import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../primitives/clock_banner.dart';
import '../primitives/countdown.dart';
import '../skin/skin.dart';
import 'board_card.dart';
import 'board_pictures.dart';
import 'board_places.dart';
import 'board_sign.dart';
import 'board_type.dart';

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
      math.max(
        acrossOf('0:00', style),
        acrossOf(ClockBanner.format(48), style),
      ) +
      1;

  @override
  Widget build(BuildContext context) {
    final type = context.skin.typography;
    final place = places.title;
    TextStyle written(double size) =>
        type.screenTitle.sized(size, height: 1.1, color: BoardPaper.ink);
    final before = places.big ? Space.lg : Space.md;
    TextStyle figures(double scale) => type.timer.sized(
      place.size * scale * BoardTitlePlace.figure,
      height: 1,
      color: BoardPaper.ink,
    );
    final slot = countdown == null ? 0.0 : _slot(figures(1));
    final wide = (
      whole: wideIn(title, written),
      line: wideInTwo(title, written),
    );
    final height = place.height;

    // The words and the number grow together, as far as the words gain by it.
    var (size, lines, grown) = (0.0, 1, 1.0);
    for (var step = 0; ; step++) {
      final scale = math.min(1 + step * 0.05, place.scale);
      final clock = countdown == null ? 0.0 : slot * scale + 2 * before;
      double fits(double wide) => math.min(
        place.size * scale,
        (places.titleWidest - 2 * before - clock - 1) / wide,
      );
      final one = fits(wide.whole);
      final two = math.min(fits(wide.line), (height - Space.sm) / 2.2);
      if (math.max(one, two) >= size) {
        (size, lines, grown) = (math.max(one, two), one >= two ? 1 : 2, scale);
      }
      if (scale == place.scale) break;
    }
    final clock = countdown == null ? 0.0 : slot * grown + 2 * before;
    final (style, figure) = (written(size), figures(grown));
    final width =
        (size * (lines == 1 ? wide.whole : wide.line)).ceilToDouble() + 1;
    final sign = Size(width + 2 * before + clock, height);
    final shape = PieceShape.nearest(PieceShape.titles, sign);
    return Padding(
      padding: EdgeInsets.only(top: place.top),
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
