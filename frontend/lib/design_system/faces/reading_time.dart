import 'package:flutter/painting.dart' show TextScaler;

import 'face_content.dart';
import 'role_steps.dart';

/// A touch this soon after a card covered itself was meant for the card: what
/// lies there now leaves it alone.
const lateTouch = Duration(milliseconds: 350);

extension ReadingTime on FaceContent {
  /// How long a card that covers itself stays up to be read: a moment to
  /// find it and a time for each word on it, longer at a larger text size;
  /// and where it names a team, a look round the table for them.
  Duration readingTime(TextScaler text) {
    final words = pages
        .expand((page) => _new(page).split(RegExp(r'\s+')))
        .where((word) => word.isNotEmpty)
        .length;
    final met = pages.any((page) => page.steps?.told != null)
        ? _faces
        : Duration.zero;
    final whole = _found + met + _word * words;
    return (whole < _longest ? whole : _longest) *
        text.scale(1).clamp(1, _slowest);
  }

  /// What is new on [page]: of a role's card with its team told, the team and
  /// the words of tonight; the rest was read when the card was dealt.
  static String _new(FacePage page) => switch (page.steps) {
    RoleSteps(:final told?, :final text, :final over) => [
      ?over,
      told,
      ...text.night.lines,
    ].join(' '),
    _ => page.spoken,
  };

  static const _found = Duration(milliseconds: 2500);
  static const _faces = Duration(milliseconds: 1500);
  static const _word = Duration(milliseconds: 300);
  static const _longest = Duration(seconds: 10);
  static const _slowest = 1.5;
}
