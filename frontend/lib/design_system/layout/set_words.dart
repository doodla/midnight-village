import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Words as a phone sets them, to be measured before they are drawn: all of
/// `lib/` measures text through here (`set_words_test.dart` holds it to that).
///
/// Setting words out is the dearest thing a new screen does (the browser
/// splits every paragraph anew), and screens ask the same questions on every
/// build, so each answer is kept ([ask]) and asked of the engine once. What is
/// kept is the words and their sizes, never a painter; it is bounded
/// ([KeptMeasures.most]) and let go when a font arrives or the phone's text
/// size changes.
///
/// Two are equal when they are laid out alike: the framework's own rule for
/// when a laid-out paragraph still holds ([InlineSpan.compareTo]), so a colour
/// makes no difference and everything that moves a letter does.
@immutable
class SetWords {
  const SetWords(
    this.span, {
    required this.scaler,
    required this.direction,
    this.align = TextAlign.start,
    this.maxLines,
  });

  /// [text] on one line.
  SetWords.line(
    String text,
    TextStyle style, {
    required this.scaler,
    required this.direction,
  }) : span = TextSpan(text: text, style: style),
       align = TextAlign.start,
       maxLines = 1;

  /// [text] on one line, at the phone's text size and in its direction.
  factory SetWords.of(BuildContext context, String text, TextStyle style) =>
      SetWords.line(
        text,
        style,
        scaler: MediaQuery.textScalerOf(context),
        direction: Directionality.of(context),
      );

  /// The width of the widest of [texts], each on one line.
  static double widestOf(
    BuildContext context,
    Iterable<String> texts,
    TextStyle style,
  ) => [
    for (final text in texts) SetWords.of(context, text, style).width,
  ].fold(0.0, math.max);

  final InlineSpan span;
  final TextScaler scaler;
  final TextDirection direction;
  final TextAlign align;
  final int? maxLines;

  /// What [measure] reads off a painter of these words, kept under [what]:
  /// the question, with every number the answer depends on.
  T ask<T extends Object>(
    Object what,
    T Function(TextPainter painter) measure,
  ) => KeptMeasures.of((this, what), () {
    final painter = TextPainter(
      text: span,
      textScaler: scaler,
      textDirection: direction,
      textAlign: align,
      maxLines: maxLines,
    );
    try {
      return measure(painter);
    } finally {
      painter.dispose();
    }
  });

  /// The room the words take in [room].
  Size sizeIn(double room) => _box(room).size;

  /// The room the words take with no edge to wrap at.
  Size get size => _box(double.infinity).size;
  double get width => size.width;
  double get height => size.height;

  /// The width of the widest word: in less, a word is broken.
  double get widestWord => _box(double.infinity).widestWord;

  /// From the top of the words to the first line's baseline.
  double get baseline => _box(double.infinity).baseline;

  ({Size size, double widestWord, double baseline}) _box(double room) =>
      ask((#box, room), (painter) {
        painter.layout(maxWidth: room);
        return (
          size: painter.size,
          widestWord: painter.minIntrinsicWidth,
          baseline: painter.computeDistanceToActualBaseline(
            TextBaseline.alphabetic,
          ),
        );
      });

  /// About how wide the letters from [start] to [end] are in [painter], laid
  /// out on one line: within [kerned] of what they measure alone, where all of
  /// it [runsLeftToRight].
  static double across(TextPainter painter, int start, int end) {
    final boxes = painter.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: end),
    );
    if (boxes.isEmpty) return 0;
    return boxes.map((box) => box.right).reduce(math.max) -
        boxes.map((box) => box.left).reduce(math.min);
  }

  /// Whether all of [painter]'s words run left to right: where some do not, a
  /// stretch of letters may lie on both sides of its neighbours.
  static bool runsLeftToRight(TextPainter painter) => painter
      .getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: painter.plainText.length),
      )
      .every((box) => box.direction == TextDirection.ltr);

  /// The most the space beside a word moves its edge, in the words' own style:
  /// a share of the size drawn (the display face draws a W 0.05 of it closer,
  /// a ľ 0.16 of it further).
  double get kerned => 0.2 * scaler.scale(span.style!.fontSize!);

  /// How many lines the words take in [room].
  int linesIn(double room) => ask((#lines, room), (painter) {
    painter.layout(maxWidth: room);
    return painter.computeLineMetrics().length;
  });

  /// The height of a line in the words' own style, whatever they say.
  double get lineHeight => ask(#line, (painter) => painter.preferredLineHeight);

  @override
  bool operator ==(Object other) =>
      other is SetWords &&
      other.scaler == scaler &&
      other.direction == direction &&
      other.align == align &&
      other.maxLines == maxLines &&
      span.compareTo(other.span).index < RenderComparison.layout.index;

  @override
  int get hashCode {
    final style = span.style;
    return Object.hash(
      span.toPlainText(),
      style?.fontSize,
      style?.fontFamily,
      style?.fontWeight,
      style?.letterSpacing,
      scaler,
      maxLines,
    );
  }
}

/// The answers [SetWords] has been given, the newest kept.
abstract final class KeptMeasures {
  /// How many are held at most, in two halves: when the newer is full the
  /// older goes, but for what was asked again since.
  static const most = 1024;

  static var _newer = <Object, Object>{};
  static var _older = <Object, Object>{};
  static _Changes? _changes;

  /// Told each question that had to be measured (a test's).
  @visibleForTesting
  static void Function(Object asked)? onMeasure;

  @visibleForTesting
  static int get held => _newer.length + _older.length;

  static T of<T extends Object>(Object asked, T Function() measure) {
    final kept = _newer[asked];
    if (kept != null) return kept as T;
    final old = _older.remove(asked);
    if (old == null) onMeasure?.call(asked);
    final answer = old ?? measure();
    _changes ??= _Changes();
    if (_newer.length >= most ~/ 2) {
      _older = _newer;
      _newer = {};
    }
    _newer[asked] = answer;
    return answer as T;
  }

  static void clear() {
    _newer = {};
    _older = {};
  }
}

/// Lets the answers go when what they were measured with changes.
class _Changes with WidgetsBindingObserver {
  _Changes() {
    PaintingBinding.instance.systemFonts.addListener(KeptMeasures.clear);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeTextScaleFactor() => KeptMeasures.clear();
}
