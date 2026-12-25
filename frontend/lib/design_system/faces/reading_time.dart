import 'package:flutter/painting.dart' show TextScaler;

import 'face_content.dart';

extension ReadingTime on FaceContent {
  /// How long a card that covers itself stays up to be read: a moment to
  /// find it and a time for each word on it, longer at a larger text size.
  Duration readingTime(TextScaler text) {
    final words = pages
        .expand((page) => page.spoken.split(RegExp(r'\s+')))
        .where((word) => word.isNotEmpty)
        .length;
    final whole = _found + _word * words;
    return (whole < _longest ? whole : _longest) *
        text.scale(1).clamp(1, _slowest);
  }

  static const _found = Duration(milliseconds: 2500);
  static const _word = Duration(milliseconds: 300);
  static const _longest = Duration(seconds: 10);
  static const _slowest = 1.5;
}
