import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../copy/copy.dart';
import '../feel/phase_change.dart';
import '../layout/set_words.dart';
import '../layout/space.dart';
import '../skin/dress.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import '../skin/skin.dart';
import '../skin/skin_type.dart';
import 'countdown.dart';
import 'clock_candle.dart';
import 'paper_banner.dart';
import 'screen_lantern.dart';
import 'title_words.dart';
import 'retained_art.dart';

// A clock is handed what it counts; the seconds stay inside it.
export 'clock_candle.dart' show ClockCandle, ClockCandlePart;
export 'countdown.dart' show Countdown, StageShare;

/// The one clock of the game, across the top of every timed screen (put it
/// in `ScreenFrame.topSlot`): the screen's [title] at the left, the time
/// left at the right, and, dressed up, a candle after it that burns down
/// with the share of the stage left (the owner, 28 November 2026:
/// "The timers up top are all different styles and widths"; 29 November:
/// "Drop the underlines. Why is the candle gone?"). Dressed up it is a torn
/// paper banner, pinned, over whatever the screen has behind it; plain, a
/// strip of night with no candle.
///
/// Only the words of [title] change from screen to screen. The banner is as
/// wide as the screen and as high as two lines of a title at the text size
/// (up to [maxScale]), whatever it shows: the number stands in a slot as
/// wide as the widest it can ever read ("60:00"), and the candle, a plain
/// stick, stands on the number's baseline in the banner's right padding, so
/// it costs the title no room: "10:00", "4 s", no number, a whole candle and
/// a stub never move the title, the number or the banner.
///
/// Nothing is drawn that is not known: with no deadline (null [countdown],
/// an untimed stage, a wait), or while the server's time is not known
/// ([Countdown.until]), there is no number and no candle; with no share of
/// the stage there is no candle.
class ClockBanner extends RetainedArt {
  const ClockBanner({
    super.key,
    required this.title,
    required this.countdown,
    this.titleHeard = false,
    this.detail,
    this.semanticLabel,
  });

  /// The screen's headline; a new one fades in where the old one was
  /// ([TitleWords]).
  final String title;

  /// Said under the title, a sentence to a line, where both are whole. The
  /// banner is higher by what that takes, for as long as it is said.
  final String? detail;

  /// What it counts down ([ClockTick] reads it, nothing else).
  final Countdown? countdown;

  /// A screen reader says the title as it comes, unasked.
  final bool titleHeard;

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

  /// What a [detail] of [lines] lines makes the banner higher under [scaler].
  static double detailRoom(SkinType type, TextScaler scaler, int lines) {
    final held = scaler.clamp(maxScaleFactor: maxScale);
    double line(TextStyle style) => held.scale(style.fontSize! * style.height!);
    final needs =
        line(type.screenTitle) + line(type.caption) * lines + Space.sm;
    return math.max(0, needs - lineHeight(type, held)).ceilToDouble();
  }

  /// From the banner's top, under the phone's inset, to its title's line:
  /// the screen's lantern hangs there over no word
  /// ([ScreenLantern.wordsTop]).
  static double titleTop(String title, TextStyle style, TextScaler scaler) =>
      math.max(
        Space.lg + Space.sm,
        ScreenLantern.wordsTop(title, style, scaler),
      );

  @override
  bool sameDrawing(ClockBanner previous) =>
      previous.title == title &&
      previous.detail == detail &&
      previous.countdown == countdown &&
      previous.titleHeard == titleHeard &&
      previous.semanticLabel == semanticLabel;

  @override
  Widget draw(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: maxScale,
    child: Builder(builder: _banner),
  );

  Widget _banner(BuildContext context) {
    final dressed = context.dress.isPaper;
    final top =
        MediaQuery.paddingOf(context).top +
        titleTop(
          title,
          context.skin.typography.screenTitle,
          MediaQuery.textScalerOf(context),
        ) -
        _paperTop;
    return GroundScope(
      ground: GroundKind.night,
      fill: !dressed,
      child: Padding(
        padding: dressed
            ? EdgeInsets.fromLTRB(Space.md, top, Space.md, 0)
            // Plain, there is no paper: its room is kept, so the banner is as
            // high in both dresses.
            : EdgeInsets.fromLTRB(
                Space.gutter,
                top + Space.sm,
                Space.gutter,
                Space.md,
              ),
        child: ChangePart(
          name: ScreenPart.header,
          child: PaperBanner(
            id: #clock,
            padding: const EdgeInsets.fromLTRB(
              Space.lg,
              _paperTop,
              Space.lg,
              Space.md,
            ),
            child: _line,
          ),
        ),
      ),
    );
  }

  /// The paper above the title's line, inside [titleTop].
  static const _paperTop = Space.sm;

  /// [detail] a sentence to a line, and what it makes the banner higher
  /// in [width]; null: none, or no room for it whole.
  ({String words, double extra})? _detailIn(
    BuildContext context,
    double width,
    TextStyle title,
    TextStyle under,
  ) {
    final words = detail?.replaceAll('. ', '.\n');
    if (words == null) return null;
    final base = DefaultTextStyle.of(context).style;
    final head = SetWords.of(context, this.title, base.merge(title));
    final lines = SetWords(
      TextSpan(text: words, style: base.merge(under)),
      scaler: MediaQuery.textScalerOf(context),
      direction: Directionality.of(context),
    );
    if (head.width > width || lines.linesIn(width) > titleLines) return null;
    return (
      words: words,
      extra: detailRoom(
        context.skin.typography,
        MediaQuery.textScalerOf(context),
        titleLines,
      ),
    );
  }

  /// The title and the number, on one line as high as [lineHeight]; dressed
  /// up, the candle after the number, in the banner's right padding.
  Widget _line(BuildContext context) {
    final type = context.skin.typography;
    final ink = context.ground.text;
    final number = type.timer.copyWith(color: ink);
    final height = lineHeight(type, MediaQuery.textScalerOf(context));
    final candle = ClockCandle.sizeOf(context.skin);
    final heading = type.screenTitle.copyWith(color: ink);
    final under = type.caption.copyWith(color: ink);
    final slot = slotWidth(number);
    Widget line(BoxConstraints room) {
      final detail = _detailIn(
        context,
        room.maxWidth - Space.md - slot,
        heading,
        under,
      );
      final words = TitleWords(
        title,
        heard: titleHeard,
        maxLines: titleLines,
        style: heading,
      );
      return SizedBox(
        height: height + (detail?.extra ?? 0),
        child: Stack(
          clipBehavior: Clip.none,
          fit: StackFit.expand,
          children: [
            Row(
              spacing: Space.md,
              // The clock stays where it is on every screen.
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: detail == null
                      ? SizedBox(height: height, child: words)
                      : Align(
                          alignment: AlignmentDirectional.bottomStart,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              words,
                              Text(detail.words, style: under),
                            ],
                          ),
                        ),
                ),
                SizedBox(
                  width: slot,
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
                end: -(candleGap + candle.width),
                top: baseline(number, height) - candle.height,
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

    return LayoutBuilder(builder: (_, room) => line(room));
  }

  /// Between the number's slot and the candle: the least gap.
  static const candleGap = Space.hairline;

  /// Where the number's baseline lies in its line [height] high: the candle
  /// stands on it.
  static double baseline(TextStyle number, double height) {
    final set = SetWords.line(
      format(widest),
      number,
      direction: TextDirection.ltr,
      scaler: TextScaler.noScaling,
    );
    return (height - set.height) / 2 + set.baseline;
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
  static double width(String text, TextStyle style, TextScaler scaler) =>
      SetWords(
        TextSpan(style: style, children: [span(text, style)]),
        direction: TextDirection.ltr,
        scaler: scaler,
        maxLines: 1,
      ).width;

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
