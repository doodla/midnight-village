import 'dart:math' as math;

import 'package:flutter/widgets.dart' show StringCharacters;

/// The faces the end's words are set in.
enum BoldFace { name, role, foot, strong }

/// The width of a text in a face at a size, the reader's text size in it.
typedef BoldMeasure = double Function(BoldFace face, String text, double size);

/// [text] on as few lines as [room] takes, parted between its words only, the
/// lines as even as they come; null where a word is wider than the room.
List<String>? boldLines(
  String text,
  double room, {
  required double Function(String text) wide,
}) {
  final words = text.split(RegExp(r'\s+'));
  if (words.any((word) => wide(word) > room)) return null;
  List<String> fill(double room) {
    final lines = <String>[];
    for (final word in words) {
      final on = lines.isEmpty ? word : '${lines.last} $word';
      if (lines.isNotEmpty && wide(on) <= room) {
        lines.last = on;
      } else {
        lines.add(word);
      }
    }
    return lines;
  }

  final most = fill(room);
  if (most.length < 2) return most;
  // As narrow as the same number of lines allows.
  var low = words.map(wide).reduce(math.max), high = room;
  while (high - low > 1) {
    final middle = (low + high) / 2;
    fill(middle).length <= most.length ? high = middle : low = middle;
  }
  return fill(high);
}

/// [boldLines], a word too wide for a line parted inside it.
List<String> boldLinesBroken(
  String text,
  double room, {
  required double Function(String text) wide,
}) {
  final parts = <String>[];
  for (final word in text.split(RegExp(r'\s+'))) {
    var part = '';
    for (final letter in word.characters) {
      if (part.isNotEmpty && wide(part + letter) > room) {
        parts.add(part);
        part = '';
      }
      part += letter;
    }
    parts.add(part);
  }
  return boldLines(
    parts.join(' '),
    math.max(room, _widest(parts, wide)),
    wide: wide,
  )!;
}

double _widest(List<String> parts, double Function(String) wide) =>
    parts.map(wide).reduce(math.max);

/// Words set for a place: their lines and their size.
class BoldText {
  const BoldText(this.lines, this.size);

  final List<String> lines;
  final double size;

  double height(double line) => lines.length * size * line;
}
