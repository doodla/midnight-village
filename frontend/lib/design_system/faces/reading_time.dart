import 'package:flutter/painting.dart' show TextScaler;

import 'face_content.dart';
import 'role_steps.dart';

/// A touch this soon after a card covered itself was meant for the card: what
/// lies there now leaves it alone.
const lateTouch = Duration(milliseconds: 350);

extension WordsReadingTime on String {
  /// How long these words, shown for a moment, stay up to be read
  /// ([ReadingTime]).
  Duration readingTime(TextScaler text) => _timeFor([this], text);
}

Duration _timeFor(
  Iterable<String> read,
  TextScaler text, {
  Duration more = Duration.zero,
}) {
  final words = read
      .expand((words) => words.split(RegExp(r'\s+')))
      .where((word) => word.isNotEmpty)
      .length;
  final whole = _found + more + _word * words;
  return (whole < _longest ? whole : _longest) *
      text.scale(1).clamp(1, _slowest);
}

const _found = Duration(milliseconds: 2500);
const _faces = Duration(milliseconds: 1500);
const _word = Duration(milliseconds: 300);
const _longest = Duration(seconds: 10);
const _slowest = 1.5;

extension ReadingTime on FaceContent {
  /// How long a card that covers itself stays up to be read: a moment to
  /// find it and a time for each word on it, longer at a larger text size;
  /// and where it names a team, a look round the table for them.
  Duration readingTime(TextScaler text) => _timeFor(
    pages.map(_new),
    text,
    more: pages.any((page) => page.steps?.told != null)
        ? _faces
        : Duration.zero,
  );

  /// What is new on [page]: of a card that says what the turn told or did,
  /// that, and whether the card may have moved since; of a card taken
  /// tonight, how it wins too. The rest was read when the card was dealt.
  static String _new(FacePage page) => switch (page) {
    FacePage(report: true, steps: RoleSteps(:final text) && final steps) => [
      ?steps.over,
      ?steps.unseen,
      ?steps.told,
      ...text.night.lines,
      if (text.taken) ...text.wins.lines,
      if (text.past) ...text.morning.lines,
    ].join(' '),
    _ => page.spoken,
  };
}
