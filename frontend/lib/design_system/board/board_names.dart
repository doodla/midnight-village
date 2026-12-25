import 'dart:math' as math;
import 'dart:ui';

import 'board_places.dart';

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

  /// One line at the size wanted; or two, broken between words; or the larger
  /// of the two where neither fits whole. Under `leastName` only so that no
  /// word is parted, and down to `leastWhole`: a word too long for that too is
  /// parted, and written smaller still where two lines cannot hold it.
  factory NameFit.of({
    required Size size,
    required int friends,
    required double textScale,
    required double whole,
    required double broken,
  }) {
    final big = size.height > 720;
    final wanted = friends <= 7 ? (big ? 20.0 : 16.0) : (big ? 16.0 : 14.0);
    final liked = math.max(
      wanted * math.min(textScale, 1.25),
      math.min(BoardPlaces.leastName * textScale, BoardPlaces.leastNameGrown),
    );
    final room = _room(size.width);
    final one = room / (whole + 1);
    if (one >= liked) return NameFit._at(liked, 1, size.width, whole);
    final two = math.min(liked, room / (broken + 1));
    if (one >= two && one >= BoardPlaces.leastWhole) {
      return NameFit._at(one, 1, size.width, whole);
    }
    if (two >= BoardPlaces.leastWhole) {
      return NameFit._at(two, 2, size.width, broken);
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

  /// The most room any name takes on its sign.
  double get widest => line + rounding;

  /// The token beside a name of this size.
  double get token => size + BoardPlaces.tokenMore;

  /// These, then smaller ones for a board they are too large for.
  Iterable<NameFit> smaller() sync* {
    yield this;
    for (var next = size - 0.5; next >= BoardPlaces.leastName; next -= 0.5) {
      yield NameFit(
        size: next,
        lines: lines,
        most: most + size - next,
        line: line * next / size,
      );
    }
  }
}
