import 'dart:math' as math;
import 'dart:ui';

import 'board_places.dart';

/// How a name is written, whatever the table: its widest line in text sizes, and
/// on how many lines.
typedef NameLines = ({double line, int lines});

/// The room a name has on its sign, and the size it is written at: one for all
/// the names of a table. The night's comes from [BoardPlaces.names]; a place
/// with cells of its own gives its own.
class NameFit {
  const NameFit({
    required this.size,
    required this.lines,
    required this.most,
    required this.line,
  });

  /// One line at the size wanted, or [two] where a long name has several words:
  /// the longest line then sets the size. Under `leastName` only so that no
  /// word is parted, and down to `leastWhole`: a word too long for that too is
  /// parted, and written smaller still where two lines cannot hold it.
  factory NameFit.of({
    required Size size,
    required int friends,
    required double textScale,
    required double whole,
    required double broken,
    bool two = false,
  }) {
    final big = size.height > 720;
    final wanted = friends <= 7 ? (big ? 20.0 : 16.0) : (big ? 16.0 : 14.0);
    final liked = math.max(
      wanted * math.min(textScale, 1.25),
      math.min(BoardPlaces.leastName * textScale, BoardPlaces.leastNameGrown),
    );
    final room = _room(size.width);
    final lines = two ? 2 : 1;
    final longest = two ? broken : whole;
    final fits = math.min(liked, room / (longest + 1));
    if (fits >= BoardPlaces.leastWhole) {
      return NameFit._at(fits, lines, size.width, longest);
    }
    // Half a letter is lost where a word is parted.
    final parted = math.min(BoardPlaces.leastName, room / (whole / 2 + 2));
    return NameFit._at(parted, 2, size.width, whole);
  }

  factory NameFit._at(double size, int lines, double width, double longest) {
    final most = _room(width) - size;
    return NameFit(
      size: size,
      lines: lines,
      most: most,
      line: math.min(longest * size, most),
    );
  }

  /// Half the screen for one sign, less its paper round the name and the token
  /// and what its width is rounded up by.
  static double _room(double width) =>
      width / 2 -
      BoardPlaces.signEdge -
      BoardPlaces.signsApart / 2 -
      BoardPlaces.signRound -
      rounding;

  final double size;
  final int lines;

  /// How wide a line may be, and how wide the widest is planned.
  final double most;
  final double line;

  /// The give a name is laid out with past [line], so that it breaks where the
  /// plan broke it, and the most a sign adds to the width that comes of it.
  static const give = 0.5;
  static const rounding = give + 2;

  /// The most room any name takes on its sign, and one whose widest line is
  /// [line] text sizes.
  double get widest => line + rounding;
  double wide(double line) => line * size + rounding;

  /// On how many lines [name] is written: one too long for its line is parted.
  int linesOf(NameLines name) =>
      name.line * size > line + give ? lines : name.lines;

  /// The token beside a name of this size.
  double get token => size + BoardPlaces.tokenMore;

  /// These, then smaller ones for a board they are too large for. Under
  /// `leastName` only where no card has a place otherwise.
  Iterable<NameFit> smaller() sync* {
    yield this;
    final first = (size * 2).ceil() / 2 - 0.5;
    for (var next = first; next >= BoardPlaces.leastWhole; next -= 0.5) {
      yield NameFit(
        size: next,
        lines: lines,
        most: most + size - next,
        line: line * next / size,
      );
    }
  }
}
