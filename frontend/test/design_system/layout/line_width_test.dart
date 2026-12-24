import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/line_width.dart';
import 'package:midnight_village/design_system/primitives/sliced_art.dart';

const _style = TextStyle(fontSize: 24);

double _laid(String text, {TextScaler scaler = TextScaler.noScaling}) {
  final p = TextPainter(
    text: TextSpan(text: text, style: _style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  )..layout();
  final width = p.width;
  p.dispose();
  return width;
}

double _width(String text, {TextScaler scaler = TextScaler.noScaling}) =>
    lineWidth(
      text,
      style: _style,
      direction: TextDirection.ltr,
      scaler: scaler,
    );

/// The narrowest widest line of [words] in two, every cut tried.
double _narrowest(List<String> words) => [
  for (var i = 1; i < words.length; i++)
    math.max(
      _laid(words.sublist(0, i).join(' ')),
      _laid(words.sublist(i).join(' ')),
    ),
].reduce(math.min);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(forgetLineWidths);

  test('a line is as wide as it is laid out, at every text size, and is laid '
      'out once', () {
    for (final scale in [1.0, 1.3, 2.0]) {
      final scaler = TextScaler.linear(scale);
      final before = linesLaidOut;
      for (var i = 0; i < 3; i++) {
        expect(
          _width('Rosalind', scaler: scaler),
          _laid('Rosalind', scaler: scaler),
        );
      }
      expect(linesLaidOut - before, 1);
    }
  });

  test('it never keeps more lines than a few tables need', () {
    for (var i = 0; i < 2500; i++) {
      _width('line $i');
    }
    final before = linesLaidOut;
    _width('line 0');
    expect(linesLaidOut - before, 1);
  });

  test('a banner in two lines is cut as evenly as can be, without trying '
      'every cut', () {
    final random = math.Random(24);
    for (var round = 0; round < 200; round++) {
      final words = [
        for (var i = 0; i < 4 + random.nextInt(12); i++)
          'abcdefghijkl'.substring(0, 1 + random.nextInt(11)),
      ];
      forgetLineWidths();
      final before = linesLaidOut;
      final fit = BannerSlice.fit(
        forms: [words.join(' ')],
        minLines: 2,
        room: double.infinity,
        style: _style,
        direction: TextDirection.ltr,
        scale: 1,
      );
      expect(linesLaidOut - before, lessThanOrEqualTo(10));
      expect(fit.lines, hasLength(2));
      expect(fit.lines.join(' '), words.join(' '));
      expect(
        fit.lines.map(_laid).reduce(math.max),
        closeTo(_narrowest(words), 0.02),
      );
    }
  });
}
