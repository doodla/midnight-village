import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/set_words.dart';
import '../layout/space.dart';

/// Text kept to one line that is set smaller rather than broken or clipped:
/// for names that must never break mid-word ("Doppelganger", "Troublemaker").
/// Never drawn smaller than [floor] (the label floor, 12): a tag or a chip is
/// at its token, and a line that still does not fit says so (it overflows, and
/// the screen gallery and the fit sweep fail it) rather than shrinking out of
/// sight.
class FitLine extends StatelessWidget {
  const FitLine(
    this.text, {
    super.key,
    this.style,
    this.alignment = Alignment.center,
    this.floor = ReadingFloor.caption,
  });

  final String text;
  final TextStyle? style;

  /// Where the line sits in a box wider than it (a field's hint: the start).
  final AlignmentGeometry alignment;

  /// The least size the line is drawn at, text scale included (see
  /// [FitWords.floor]).
  final double floor;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final base = DefaultTextStyle.of(context).style.merge(style);
    return LayoutBuilder(
      builder: (context, constraints) {
        var fitted = base;
        final size = base.fontSize;
        if (constraints.hasBoundedWidth && size != null) {
          final width = SetWords.line(
            text,
            base,
            scaler: scaler,
            direction: direction,
          ).width;
          if (width > constraints.maxWidth) {
            final drawn = size * scaler.scale(1);
            final least = drawn > floor ? floor / drawn : 1.0;
            final factor = math.max(
              constraints.maxWidth / width * FitWords._safety,
              least,
            );
            fitted = FitWords._scaled(base, factor);
          }
        }
        return Align(
          alignment: alignment,
          widthFactor: 1,
          heightFactor: 1,
          child: Text(text, maxLines: 1, softWrap: false, style: fitted),
        );
      },
    );
  }
}

/// Text that may wrap between words but never inside one, and is never cut
/// short: when its longest word is wider than the space, the whole text is
/// set smaller until that word fits ("The Werewolf wins" in a narrow band,
/// with large text); with [maxLines], smaller again until it fits that many
/// lines (a button's label, a name under a card).
class FitWords extends StatelessWidget {
  const FitWords(
    this.text, {
    super.key,
    required this.style,
    this.textAlign,
    this.maxLines,
    this.noWidow = false,
    this.floor = ReadingFloor.caption,
  });

  final String text;
  final TextStyle style;
  final TextAlign? textAlign;

  /// At most this many lines: the text is set smaller until it fits them.
  final int? maxLines;

  /// Never ends on one word alone: where the last line would hold a single
  /// word, the text is set as narrow as it can be in the same number of
  /// lines ([widowFreeWidth]), which brings a word down to keep it company;
  /// where that cannot be, it is set smaller (not under 0.8 of its size) until
  /// it can. Where neither can (two lines of three words or fewer), it keeps
  /// its natural break, more words above: "The village / wakes", never
  /// "The / village wakes".
  final bool noWidow;

  /// The least size the text is drawn at, in the phone's own pixels of text
  /// (the label floor, 12; larger text sizes are the player's own choice):
  /// where the room is still too small the words wrap further or overflow,
  /// and the screen gallery and the fit sweep fail it, rather than shrinking
  /// out of sight.
  final double floor;

  /// Measured text is set a hair smaller than the size it fits at.
  static const _safety = 0.99;

  /// The least a title is set at to keep a word from being left alone on its
  /// last line: 0.8 of its size.
  static const _oneLineLeast = 0.8;

  /// Whether [painter]'s laid-out text ends on a word alone.
  static bool endsAlone(TextPainter painter) {
    final lines = painter.computeLineMetrics();
    if (lines.length <= 1) return false;
    final last = lines.last;
    final start = painter.getPositionForOffset(
      Offset(0, last.baseline - last.ascent / 2),
    );
    return !painter.plainText.substring(start.offset).trim().contains(' ');
  }

  /// The width to set [painter]'s text at in [width]: [width], or, when the
  /// last line would hold a single word, the narrowest width that keeps the
  /// same number of lines (CSS's `text-wrap: balance`), never narrower than
  /// its widest word, so a word is never broken to keep the count.
  static double widowFreeWidth(TextPainter painter, double width) {
    painter.layout(maxWidth: width);
    final lines = painter.computeLineMetrics();
    if (!endsAlone(painter)) return width;
    final widestWord = painter.minIntrinsicWidth.ceilToDouble();
    if (widestWord >= width) return width;
    var low = math.max(width / 2, widestWord);
    var high = width;
    for (var i = 0; i < 14; i++) {
      final middle = (low + high) / 2;
      painter.layout(maxWidth: middle);
      if (painter.computeLineMetrics().length > lines.length) {
        low = middle;
      } else {
        high = middle;
      }
    }
    return high;
  }

  /// The height [text] takes as this widget sets it in [width].
  static double heightOf(
    BuildContext context,
    String text, {
    required TextStyle style,
    required double width,
    TextAlign? textAlign,
    int? maxLines,
  }) {
    final base = DefaultTextStyle.of(context).style.merge(style);
    SetWords set(TextStyle style) => SetWords(
      TextSpan(text: text, style: style),
      scaler: MediaQuery.textScalerOf(context),
      direction: Directionality.of(context),
      align: textAlign ?? TextAlign.start,
    );
    final (:share, narrow: _) = _fit(set(base), width, maxLines: maxLines);
    return set(_scaled(base, share)).sizeIn(width).height;
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final base = DefaultTextStyle.of(context).style.merge(style);
    return LayoutBuilder(
      builder: (context, constraints) {
        final (
          :share,
          :narrow,
        ) = constraints.hasBoundedWidth && base.fontSize != null
            ? _fit(
                SetWords(
                  TextSpan(text: text, style: base),
                  scaler: scaler,
                  direction: direction,
                  align: textAlign ?? TextAlign.start,
                ),
                constraints.maxWidth,
                maxLines: maxLines,
                noWidow: noWidow,
                floor: floor,
              )
            : (share: 1.0, narrow: null);
        final fitted = _scaled(base, share);
        final words = Text(text, style: fitted, textAlign: textAlign);
        if (narrow == null) return words;
        return Align(
          alignment: switch (textAlign) {
            TextAlign.center => Alignment.topCenter,
            TextAlign.right || TextAlign.end => AlignmentDirectional.topEnd,
            _ => AlignmentDirectional.topStart,
          },
          widthFactor: 1,
          heightFactor: 1,
          child: SizedBox(width: narrow, child: words),
        );
      },
    );
  }

  /// The share of their size [words] are set at in [room], and the width it is
  /// narrowed to so that no word is left alone.
  ///
  /// The words are set out once, on one line at their own size, which
  /// answers for all that fit it; only the rest are tried in the room.
  static ({double share, double? narrow}) _fit(
    SetWords words,
    double room, {
    int? maxLines,
    bool noWidow = false,
    double floor = ReadingFloor.caption,
  }) => words.ask((#fit, room, maxLines, noWidow, floor), (whole) {
    whole.layout();
    if (whole.width <= room - _hair && whole.computeLineMetrics().length <= 1) {
      return (share: 1.0, narrow: null);
    }
    final base = words.span.style!;
    final size = base.fontSize!;
    final widest = _widestWord(words, whole, room);
    // Never drawn under the floor (a text already at or under it keeps
    // its size).
    final drawn = size * words.scaler.scale(1);
    final least = drawn > floor ? floor / drawn : 1.0;
    var share = widest > room ? room / widest * _safety : 1.0;
    share = math.max(share, least);
    final smaller = TextPainter(
      textScaler: words.scaler,
      textDirection: words.direction,
      textAlign: words.align,
    );
    TextPainter at(double share) => share == 1
        ? whole
        : (smaller
            ..text = TextSpan(
              text: whole.plainText,
              style: _scaled(base, share),
            ));
    try {
      if (maxLines case final most?) {
        bool fits(double share) {
          final painter = at(share)..layout(maxWidth: room);
          return painter.computeLineMetrics().length <= most;
        }

        if (!fits(share)) {
          var low = 0.0;
          var high = share;
          for (var i = 0; i < 20; i++) {
            final mid = (low + high) / 2;
            fits(mid) ? low = mid : high = mid;
          }
          share = math.max(low * _safety, least);
        }
      }
      if (!noWidow) return (share: share, narrow: null);
      // The size it is at, or smaller down to [_oneLineLeast] of the
      // role's, at which no word is left alone on the last line: a
      // balanced width in the same lines, or one line.
      // The [floor] may leave it on more lines than [maxLines].
      var most = maxLines;
      for (var f = share; f == share || f >= _oneLineLeast - 0.001; f -= 0.01) {
        final painter = at(f);
        // A hair over the width found: the paragraph lays out as
        // measured, whatever the rounding, and no more than a hair, or
        // the word that was brought down fits back on the line above.
        final balanced = math.min(room, widowFreeWidth(painter, room) + 0.1);
        painter.layout(maxWidth: balanced);
        final alone = endsAlone(painter);
        final lines = painter.computeLineMetrics().length;
        if (f == share && most != null) most = math.max(most, lines);
        if (alone || lines > (most ?? lines)) continue;
        return (share: f, narrow: balanced < room ? balanced : null);
      }
      return (share: share, narrow: null);
    } finally {
      smaller.dispose();
    }
  });

  /// The width of [words]' widest word (between spaces, a hyphen is no
  /// break), or 0 where every word surely fits [room]: [whole], set on one
  /// line, tells which could be the widest, and those are measured alone;
  /// every word is, where some run right to left. A word whose last letter
  /// stands off the space after it (ľ, ď) needs that room at a line's end
  /// too, so it counts as wide as it is in [whole].
  static double _widestWord(SetWords words, TextPainter whole, double room) {
    final straight = SetWords.runsLeftToRight(whole);
    final about = [
      for (final word in RegExp(r'\S+').allMatches(whole.plainText))
        (
          word[0]!,
          straight ? SetWords.across(whole, word.start, word.end) : 0.0,
        ),
    ];
    final most = about.fold(0.0, (most, word) => math.max(most, word.$2));
    if (straight && most < room - words.kerned) return 0;
    return [
      for (final (word, across) in about)
        if (across >= most - 2 * words.kerned)
          _wider(
            SetWords.line(
              word,
              words.span.style!,
              scaler: words.scaler,
              direction: words.direction,
            ).width,
            across,
          ),
    ].fold(0.0, math.max);
  }

  /// [across] where it is truly more than [alone], not by a rounding.
  static double _wider(double alone, double across) =>
      across > alone + _hair ? across : alone;

  /// Under this much to spare, one line is not sure to stay one.
  static const _hair = 0.01;

  static TextStyle _scaled(TextStyle style, double factor) => factor == 1
      ? style
      : style.copyWith(
          fontSize: style.fontSize! * factor,
          letterSpacing: (style.letterSpacing ?? 0) * factor,
        );
}
