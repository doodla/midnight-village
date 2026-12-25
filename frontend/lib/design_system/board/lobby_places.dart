import 'dart:math' as math;
import 'dart:ui';

import 'board_places.dart';

/// Where everything hangs on the board while the table fills, for one screen:
/// the paper with the code and the paper with tonight's cards side by side, and
/// under them ten places for names, two to a row, filled from the top. The
/// places are there for ten from the start, so nobody moves when a friend
/// comes. Numbers only, in points from the screen's top left.
class LobbyPlaces {
  factory LobbyPlaces({
    required Size size,
    required double foot,
    double textScale = 1,

    /// Whether some name needs a second line here ([nameMost] at [leastName]).
    bool twoLines = false,
  }) {
    final shape = BoardShape.nearest(size);
    final (across, down) = (
      size.width / shape.size.width,
      size.height / shape.size.height,
    );
    final big = size.height > 720;
    final low = shape == BoardShape.low;
    final top = shape.top * down;
    // The cloth's lower edge, or the foot's upper one where that is higher.
    final bottom = math.min(shape.bottom * down, size.height - foot);
    final left = (big ? 46.0 : 39.0) * across;
    final right = size.width - (big ? 36.0 : 33.0) * across;
    final papers = top + (big ? 82 : (low ? 24 : 42)) * down;

    final least = leastName * textScale.clamp(1.0, mostScale);
    final wanted =
        (big ? 22.0 : (low ? 15.5 : 17.5)) * math.min(textScale, mostScale);
    final leastRow =
        _signHeight(least, twoLines ? 2 : 1) + (big ? 6 : (twoLines ? 0 : 2));

    // The code gives way to the names, never under what a phone reads.
    final under = big ? 12.0 : 6.0;
    final room = bottom - (big ? 10 : 2) - papers - under - rows * leastRow;
    final most = big ? 160.0 : (low ? 126.0 : 140.0);
    final code = math.min(most, math.max(leastCode, room - codeRound(big)));
    final quiet = (code / 33 * 3).ceilToDouble() + 3;
    final height = code + codeRound(big);
    final codeAt = Rect.fromLTWH(left, papers, code + 2 * quiet, height);
    final cardsAt = Rect.fromLTRB(
      codeAt.right + gap,
      papers,
      right,
      codeAt.bottom,
    );

    final names = codeAt.bottom + under;
    final row = math.max(
      leastRow,
      math.min((bottom - (big ? 10 : 2) - names) / rows, big ? 62.0 : 46.0),
    );
    final free = math.max(0, bottom - (big ? 10 : 2) - names - row * rows) / 2;
    final column = (right - left - gap) / 2;
    return LobbyPlaces._(
      size: size,
      big: big,
      top: top,
      code: codeAt,
      codeSide: code,
      codeQuiet: quiet,
      cards: cardsAt,
      nameSize: twoLines
          ? math.min(wanted, (row - 2) / 2)
          : math.min(wanted, row - (big ? 17 : 13)),
      nameLines: twoLines ? 2 : 1,
      names: [
        for (var i = 0; i < 2 * rows; i++)
          Rect.fromLTWH(
            i.isEven ? left : left + column + gap,
            names + free + row * (i ~/ 2),
            column,
            row,
          ),
      ],
      bottom: bottom,
    );
  }

  const LobbyPlaces._({
    required this.size,
    required this.big,
    required this.top,
    required this.code,
    required this.codeSide,
    required this.codeQuiet,
    required this.cards,
    required this.nameSize,
    required this.nameLines,
    required this.names,
    required this.bottom,
  });

  static const rows = 5;
  static const gap = 8.0;

  /// No name is written smaller than this; larger for a reader's larger text.
  static const leastName = 14.0;

  /// How far a reader's larger text enlarges what is written on the board: the
  /// papers hang where they hang, and past this nothing would fit them.
  static const mostScale = 1.25;

  /// The smallest the code's squares are drawn, side to side: read at 60
  /// points of a camera's picture by a decoder, tilted and soft.
  static const leastCode = 112.0;

  /// As `BoardPlaces` cuts a sign for a name of this size.
  static double _signHeight(double name, int lines) =>
      lines == 1 ? name + 11 : name * lines + 2;

  /// The letters of the code and the paper over and under it.
  static double codeRound(bool big) => big ? 76.0 : 63.0;

  final Size size;
  final bool big;

  /// The cloth's upper edge.
  final double top;

  /// The paper with the code, the side of its squares and the light paper
  /// round them.
  final Rect code;
  final double codeSide;
  final double codeQuiet;

  /// The paper with tonight's cards.
  final Rect cards;

  /// The size of every name, and on how many lines the longest stands.
  final double nameSize;
  final int nameLines;

  /// The ten places, first the viewer's own.
  final List<Rect> names;

  /// The lowest anything may hang; past it the papers are pushed up by hand
  /// ([overflow]).
  final double bottom;

  /// How much of the names lies under [bottom], at very large text on a low
  /// phone.
  double get overflow => math.max(0, names.last.bottom - bottom);
}
