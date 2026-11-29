import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../copy/copy.dart';
import '../layout/space.dart';
import '../skin/dress.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import '../skin/skin.dart';
import '../skin/skin_type.dart';
import 'countdown.dart';
import 'fit_line.dart';
import 'clock_candle.dart';
import 'paper_banner.dart';

// A clock is handed what it counts; the seconds stay inside it.
export 'clock_candle.dart' show ClockCandle, ClockCandlePart;
export 'countdown.dart' show Countdown, StageShare;

/// The one clock of the game, across the top of every timed screen (put it
/// in `ScreenFrame.topSlot`): the screen's [title] at the left, the time
/// left at the right, and, dressed up, a candle under it that burns down
/// with the share of the stage left (the owner, 28 November 2026:
/// "The timers up top are all different styles and widths"; 29 November:
/// "Drop the underlines. Why is the candle gone?"). Dressed up it is a torn
/// paper banner, pinned, over whatever the screen has behind it; plain, a
/// strip of night with no candle.
///
/// Only the words of [title] change from screen to screen. The banner is as
/// wide as the screen and as high as two lines of a title at the text size
/// (up to [maxScale]) and the candle under the number, whatever it shows:
/// the number stands in a slot as wide as the widest it can ever read
/// ("60:00"); the candle stands under the slot's end, from the number's
/// baseline to the paper's foot, a little in front of it, inside the
/// banner's box, so it costs the title no room and covers nothing below:
/// "10:00", "4 s", no number, a whole candle and a stub never move the
/// title, the number or the banner.
///
/// Nothing is drawn that is not known: with no deadline (null [countdown],
/// an untimed stage, a wait) there is no number and no candle; with no share
/// of the stage there is no candle.
class ClockBanner extends StatelessWidget {
  const ClockBanner({
    super.key,
    required this.title,
    required this.countdown,
    this.semanticLabel,
  });

  /// The screen's headline.
  final String title;

  /// What it counts down ([ClockTick] reads it, nothing else).
  final Countdown? countdown;

  /// Read out instead of the number.
  final String? semanticLabel;

  /// The title grows with the text size up to this: the banner is the same
  /// height on every screen at a text size, and never takes the room of
  /// what the screen is for.
  static const maxScale = 1.3;

  /// The lines of room the title has, at its full size.
  static const titleLines = 2;

  /// The widest the clock can read: the server's `MAX_TIMER_SECONDS`, the
  /// most a table may set (`clock_widest_test.dart` holds them equal).
  static const widest = 3600;

  /// Seconds as a clock: "19 s" under a minute, "4:12" from a minute.
  static String format(int seconds) {
    final s = seconds < 0 ? 0 : seconds;
    if (s < 60) return CommonCopy.seconds.fill({'n': s});
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  /// The number's slot: as wide as the widest the clock can read in any
  /// form, every digit at the widest digit's width (the digits are not all
  /// one width).
  static double slotWidth(TextStyle style) {
    double width(String text) =>
        ClockFigure.width(text, style, TextScaler.noScaling);
    final digit = [for (var d = 0; d < 10; d++) width('$d')].reduce(math.max);
    final digits = RegExp(r'\d');
    double widestOf(String text) =>
        width(text.replaceAll(digits, '')) +
        digits.allMatches(text).length * digit;
    return math
        .max(widestOf(format(widest)), widestOf(format(59)))
        .ceilToDouble();
  }

  /// The height of the banner's line (the title's two lines, or the
  /// number's, the taller) under [scaler].
  static double lineHeight(SkinType type, TextScaler scaler) {
    final title = type.screenTitle;
    final number = type.timer;
    return math
        .max(
          scaler.scale(title.fontSize! * title.height!) * titleLines,
          number.fontSize! * number.height!,
        )
        .ceilToDouble();
  }

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: maxScale,
    child: Builder(builder: _banner),
  );

  Widget _banner(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final dressed = context.dress.isPaper;
      final top = MediaQuery.paddingOf(context).top;
      final drop = context.skin.parts.clockCandleOverhang;
      final foot = footRoom(context, box.maxWidth);
      return GroundScope(
        ground: GroundKind.night,
        fill: !dressed,
        child: Padding(
          padding: dressed
              ? EdgeInsets.fromLTRB(Space.md, Space.lg + top, Space.md, drop)
              // Plain, there is no paper: its room is kept, so the banner is
              // as high in both dresses.
              : EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.lg + top + Space.sm,
                  Space.gutter,
                  foot + drop,
                ),
          child: PaperBanner(
            id: #clock,
            padding: EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, foot),
            child: (context) =>
                _line(context, foot - rise(context, box.maxWidth)),
          ),
        ),
      );
    },
  );

  /// The title and the number, on one line as high as [lineHeight]; dressed
  /// up, the candle under the number's slot, its foot [foot] under the line
  /// and the drop below the paper's.
  Widget _line(BuildContext context, double foot) {
    final type = context.skin.typography;
    final ink = context.ground.text;
    final number = type.timer.copyWith(color: ink);
    final height = lineHeight(type, MediaQuery.textScalerOf(context));
    final candle = ClockCandle.sizeOf(context.skin);
    return SizedBox(
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          Row(
            spacing: Space.md,
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FitWords(
                      title,
                      maxLines: titleLines,
                      noWidow: true,
                      style: type.screenTitle.copyWith(color: ink),
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: slotWidth(number),
                height: height,
                child: ClockTick(
                  countdown: countdown,
                  builder: (context, reading) {
                    final seconds = reading.seconds;
                    if (seconds == null) return const SizedBox.expand();
                    final text = format(seconds);
                    return Semantics(
                      label: semanticLabel ?? text,
                      excludeSemantics: true,
                      child: ClockFigure(
                        text,
                        style: number,
                        alignment: AlignmentDirectional.centerEnd,
                        textScaler: TextScaler.noScaling,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          if (context.dress.isPaper)
            PositionedDirectional(
              key: const ValueKey(ClockCandlePart.slot),
              end: 0,
              top:
                  height +
                  foot +
                  context.skin.parts.clockCandleOverhang -
                  candle.height,
              width: candle.width,
              height: candle.height,
              child: ClockTick(
                countdown: countdown,
                builder: (context, reading) {
                  final share = reading.share;
                  if (reading.seconds == null || share == null) {
                    return const SizedBox.expand();
                  }
                  return ClockCandle(share: share);
                },
              ),
            ),
        ],
      ),
    );
  }

  /// The paper under the line: room for the candle from the number's
  /// baseline down to the paper's foot (the candle's foot stands the skin's
  /// drop below it, in front of the torn edge), the paper turned by its
  /// angle; never less than the banner's own margin.
  static double footRoom(BuildContext context, double width) {
    final skin = context.skin;
    final type = skin.typography;
    final line = lineHeight(type, MediaQuery.textScalerOf(context));
    final under =
        baseline(type.timer, line) +
        skin.parts.clockCandle -
        skin.parts.clockCandleOverhang -
        line +
        rise(context, width);
    return math.max(Space.md, under);
  }

  /// How far the paper's foot, turned by its angle, rises under the
  /// candle's middle, on a banner [width] wide.
  static double rise(BuildContext context, double width) {
    final skin = context.skin;
    final ltr = Directionality.of(context) == TextDirection.ltr;
    final away =
        width / 2 - Space.md - Space.lg - ClockCandle.sizeOf(skin).width / 2;
    return (ltr ? away : -away) * math.sin(-skin.parts.bannerAngle);
  }

  /// Where the number's baseline lies in its line [height] high: the candle
  /// stands under it.
  static double baseline(TextStyle number, double height) {
    final painter = TextPainter(
      text: TextSpan(text: format(widest), style: number),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
      maxLines: 1,
    )..layout();
    final at =
        (height - painter.height) / 2 +
        painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    painter.dispose();
    return at;
  }
}

/// A clock's figure on one line, set smaller rather than broken: the number
/// at [style], and its unit ("14 s": the space and what follows) at a fraction
/// of it, so a large number does not carry a large "s".
class ClockFigure extends StatelessWidget {
  const ClockFigure(
    this.text, {
    super.key,
    required this.style,
    this.alignment = AlignmentDirectional.centerStart,
    this.textScaler,
  });

  final String text;
  final TextStyle style;

  /// Where the figure sits in a box wider than it.
  final AlignmentGeometry alignment;

  /// Null: the text's own scale.
  final TextScaler? textScaler;

  /// The unit's size against the number's.
  static const unitShare = 0.4;

  /// The figure as spans: the number, then the unit set smaller.
  static TextSpan span(String text, TextStyle style) {
    final space = text.lastIndexOf(' ');
    final size = style.fontSize;
    if (space < 0 || size == null) return TextSpan(text: text);
    // The space goes with the unit, at its size: a large gap would part
    // them.
    return TextSpan(
      text: text.substring(0, space),
      children: [
        TextSpan(
          text: text.substring(space),
          style: TextStyle(fontSize: size * unitShare),
        ),
      ],
    );
  }

  /// The figure's natural width, measured as it is drawn.
  static double width(String text, TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(style: style, children: [span(text, style)]),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Text.rich(
        span(text, style),
        textScaler: textScaler,
        maxLines: 1,
        softWrap: false,
        style: style,
      ),
    );
  }
}
