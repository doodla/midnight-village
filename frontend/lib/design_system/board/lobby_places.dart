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
    final papers = top + (big ? 82 : (low ? 9 : 38)) * down;
    // Every row takes a name on two lines from the start, so a long one that
    // comes late moves nobody.
    final leastRow = signHeight(leastName, 2) + 1;

    // The code gives way to the names, never under what a phone reads.
    final under = big ? 12.0 : (low ? 4.0 : 6.0);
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
      nameSize: math.min(
        (big ? 22.0 : (low ? 15.5 : 17.5)) * math.min(textScale, mostScale),
        row - (big ? 15 : 12),
      ),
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

  /// The paper under a name of [size] on so many [lines]: the words, and air
  /// over and under them.
  static double signHeight(double size, int lines, {bool big = false}) =>
      lines == 1
      ? size + (big ? 14 : 11)
      : size * lineHeight * lines + (big ? 9 : 6);

  /// Of a name on two lines.
  static const lineHeight = 0.94;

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

  /// The size of every name on one line, where the longest allows it.
  final double nameSize;

  /// The ten places, first the viewer's own.
  final List<Rect> names;

  /// The lowest anything may hang.
  final double bottom;

  /// How far the names of so many [friends] reach under [bottom], at very
  /// large text on a low phone; and where the view of them then ends, with half
  /// a row in it, so it is seen that there is more.
  double overflow(int friends) =>
      math.max(0, _last(friends).bottom - bottom).toDouble();

  double viewEnd(int friends) {
    if (overflow(friends) == 0) return bottom;
    final from = names.first.top;
    final row = names.first.height;
    return from + (((bottom - from) / row - 0.5).floor() + 0.5) * row;
  }

  Rect _last(int friends) => names[(friends - 1).clamp(0, names.length - 1)];
}
