import 'dart:math' as math;
import 'dart:ui';

import 'board_places.dart';

/// Where the first page's papers hang on the board, for one screen and one
/// text size: the title in the sky, the name under the lantern, and under it
/// the two ways to a table that is there (scan its code or type it), or the
/// typed code. Numbers only, in points from the screen's top left.
class FirstPlaces {
  FirstPlaces({
    required this.size,
    required double foot,
    double textScale = 1,

    /// A line under the name says how the last game went; not where something
    /// went wrong and the board is low.
    bool told = false,

    /// Something went wrong, said between the name and the ways.
    bool notice = false,
  }) : shape = BoardShape.nearest(size),
       text = textScale.clamp(1.0, 1.3) {
    final across = size.width / shape.size.width;
    final down = size.height / shape.size.height;
    left = (big ? 46.0 : 39.0) * across;
    right = size.width - (big ? 36.0 : 33.0) * across;
    final floor = math.min(shape.bottom * down, size.height - foot);
    bottom = floor - (text > 1 ? 70 : 48);
    notes = Rect.fromLTRB(left, bottom, right, floor);
    final top = (shape.top + (big ? 76 : (low ? 20 : 38))) * down;
    this.told = told && !(notice && low);
    final said = this.told ? (big ? 20.0 : 16.0) * text : 0.0;
    name = Rect.fromLTRB(left, top, right, top + nameHeight * text + said);
    final next = name.bottom + gap;
    final strip = Rect.fromLTRB(left, next, right, next + noticeHeight * text);
    under = strip;
    final from = notice ? strip.bottom + gap : next;
    final most = big ? 270.0 : (low ? 176.0 : 226.0);
    final height = math.min(most, bottom - from - (big ? 10 : 4));
    final middle = left + (right - left) * 0.6;
    scan = Rect.fromLTWH(left, from, middle - left, height);
    type = Rect.fromLTRB(middle + 8, from, right, from + height);
    code = Rect.fromLTRB(left, next, right, next + codeHeight);
  }

  final Size size;
  final BoardShape shape;

  /// How far the reader's larger text enlarges these papers.
  final double text;
  late final bool told;
  late final double left;
  late final double right;

  /// Where the papers end: the board's foot is the notes line's.
  late final double bottom;
  late final Rect notes;
  late final Rect name;

  /// Something that went wrong, right under the name.
  late final Rect under;
  late final Rect scan;
  late final Rect type;

  /// The typed code, in the place of the two ways.
  late final Rect code;

  /// Whether a whole line fits under the two ways.
  bool get hasRow => bottom - scan.bottom >= 26 * text;

  bool get big => size.height > 720;
  bool get low => shape == BoardShape.low;
  double get gap => big ? 14 : 8;
  double get nameHeight => big ? 74 : 56;
  double get noticeHeight => big ? 52 : 48;
  double get codeHeight => big ? 92 : 72;
  double get nameSize => (big ? 31 : 25) * math.min(text, 1.15);

  /// The title, over the roofs and under the phone's own bar ([bar] high).
  Rect title(double bar) {
    final sky = shape.sky * size.height / shape.size.height;
    final height = big ? 52.0 : (low ? 36.0 : 40.0);
    final wanted = big ? 34.0 : (low ? 12.0 : 16.0);
    final houses = sky - (big ? 34 : 24);
    return Rect.fromLTWH(
      16,
      math.max(math.min(wanted, houses - height), bar),
      size.width - 32,
      height,
    );
  }
}
