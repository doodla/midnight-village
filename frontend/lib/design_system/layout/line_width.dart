import 'package:flutter/widgets.dart';

/// How wide [text] is on one line of [style]. Laying out text is most of the
/// first frame of a screen that sizes itself by its words (the end board), and
/// the same words are asked for again by each part and each build: a line is
/// laid out once, then remembered until the phone's fonts change.
double lineWidth(
  String text, {
  required TextStyle style,
  required TextDirection direction,
  TextScaler scaler = TextScaler.noScaling,
}) => _widths.of((text, style, direction, scaler));

typedef _Line = (String, TextStyle, TextDirection, TextScaler);

final _widths = _LineWidths();

/// The lines laid out so far, for a test of what a frame costs.
@visibleForTesting
int get linesLaidOut => _widths.laidOut;

/// Forgets every line, as a fresh start of the app.
@visibleForTesting
void forgetLineWidths() => _widths._forget();

class _LineWidths {
  _LineWidths() {
    PaintingBinding.instance.systemFonts.addListener(_forget);
  }

  /// A few tables' words. Full, it starts again.
  static const _most = 1000;

  final _known = <_Line, double>{};
  int laidOut = 0;

  void _forget() => _known.clear();

  double of(_Line line) {
    if (_known[line] case final width?) return width;
    if (_known.length >= _most) _forget();
    final (text, style, direction, scaler) = line;
    final p = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    laidOut++;
    final width = p.width;
    p.dispose();
    return _known[line] = width;
  }
}
