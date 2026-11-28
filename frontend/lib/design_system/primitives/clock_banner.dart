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
import 'deckle.dart';
import 'fit_line.dart';
import 'paper_banner.dart';

// A clock is handed what it counts; the seconds stay inside it.
export 'countdown.dart' show Countdown, StageShare;

/// The one clock of the game, across the top of every timed screen (put it
/// in `ScreenFrame.topSlot`): the screen's [title] at the left, the time
/// left at the right, and a thin bar along its foot lit for the share of
/// the stage left (the owner, 28 November 2026: "The timers up top are all
/// different styles and widths"). Dressed up it is a torn paper banner,
/// pinned, over whatever the screen has behind it; plain, a strip of night.
///
/// Only the words of [title] change from screen to screen. The banner is as
/// wide as the screen and as high as two lines of a title at the text size
/// (up to [maxScale]), whatever it shows: the number stands in a slot as
/// wide as the widest it can ever read ("60:00"), so "10:00", "9:59", "14 s"
/// and no number at all never move the title or the strip.
///
/// Nothing is drawn that is not known: with no deadline (null [countdown],
/// an untimed stage, a wait) there is no number and the bar is unlit; with
/// no share of the stage the bar is unlit.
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

  /// The bar's thickness.
  static const barHeight = 8.0;

  /// The title grows with the text size up to this: the banner is the same
  /// height on every screen at a text size, and never takes the room of
  /// what the screen is for.
  static const maxScale = 1.3;

  /// The lines of room the title has, at its full size.
  static const titleLines = 2;

  /// The widest the clock can read: an hour, the most a table may set.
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

  Widget _banner(BuildContext context) {
    final dressed = context.dress.isPaper;
    final top = MediaQuery.paddingOf(context).top;
    final line = Padding(
      padding: dressed
          ? EdgeInsets.fromLTRB(Space.md, Space.lg + top, Space.md, 0)
          // Plain, there is no paper: its room is kept, so the banner is as
          // high in both dresses.
          : EdgeInsets.fromLTRB(
              Space.gutter,
              Space.lg + top + Space.sm,
              Space.gutter,
              Space.sm,
            ),
      child: PaperBanner(
        id: #clock,
        padding: const EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: Space.sm,
        ),
        child: _line,
      ),
    );
    return GroundScope(
      ground: GroundKind.night,
      fill: !dressed,
      child: Builder(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: Space.md,
          children: [
            line,
            ClockTick(
              countdown: countdown,
              builder: (context, reading) =>
                  _bar(context, reading.seconds == null ? null : reading.share),
            ),
          ],
        ),
      ),
    );
  }

  /// The title and the number, on one line as high as [lineHeight].
  Widget _line(BuildContext context) {
    final type = context.skin.typography;
    final ink = context.ground.text;
    final number = type.timer.copyWith(color: ink);
    final height = lineHeight(type, MediaQuery.textScalerOf(context));
    return SizedBox(
      height: height,
      child: Row(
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
    );
  }

  /// The share of the stage left: a bar lit along its length (dressed up, a
  /// strip of torn paper, set in from the margin).
  Widget _bar(BuildContext context, double? lit) {
    final night = context.skin.night;
    final fill = FractionallySizedBox(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: lit == null ? 0 : lit.clamp(0, 1).toDouble(),
      child: ColoredBox(color: night.dangerLine),
    );
    if (!context.dress.isPaper) {
      return SizedBox(
        height: barHeight,
        child: ColoredBox(color: night.hairline, child: fill),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: SizedBox(
        height: barHeight,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: night.ground,
            shape: DeckleBorder(
              seed: deckleSeed(#bar),
              depth: context.skin.parts.barDepth,
            ),
          ),
          child: fill,
        ),
      ),
    );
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
