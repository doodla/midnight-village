import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/widgets.dart' show StringCharacters;

part 'end_bold_row.dart';

/// The width of [text] drawn at [size]. The reader's text scale is in the
/// sizes ([BoldBoard.nameSize]), never added here.
typedef MeasureText = double Function(String text, double size);

abstract final class BoldMetrics {
  /// Nothing comes nearer the board's edge.
  static const edge = 6.0;

  /// Between one arrow's point and the next name, and beside a card.
  static const gap = 6.0;

  /// How far an arrow starts under its name's paper.
  static const tuck = 4.0;

  /// How far a name's paper reaches up over its card.
  static const overCard = 10.0;

  /// Between a paper and the role word above it.
  static const wordGap = 1.0;

  /// A role word's rest, from its card's lower edge.
  static const wordRest = overCard + wordGap;

  static const longName = 12;

  /// A name this short is not broken: it would win no room.
  static const shortName = 8;

  static const nameLine = .92;
  static const arrowLine = .95;
  static const smallest = 12.0;

  static const nameLeft = 4.0, nameRight = 8.0, nameUpDown = 7.0;
  static const arrowLeft = 9.0, arrowRight = 17.0;
  static const between = 5.0;

  static double nameSign(double nameSize) => nameSize + 4;

  static double nameHeight(double nameSize, int lines) =>
      math.max(nameSign(nameSize), lines * nameSize * nameLine) + nameUpDown;

  static double bow(double nameSize) => (nameSize + 9) * .7927;

  static double arrowHeight(double nameSize) => nameSize + 8;

  static double arrowText(double nameSize) => math.max(13, nameSize * .88);

  static double arrowSign(double nameSize) =>
      (arrowText(nameSize) + 3).roundToDouble();

  /// The size of an arrow's name on two lines; none where they would be too
  /// small to read.
  static double? arrowTwoLines(double nameSize) {
    final size = (arrowHeight(nameSize) - 5.2) / (2 * arrowLine);
    return size < smallest ? null : size;
  }

  /// From the lower edge of a name's paper up to its arrow's top.
  static double arrowTop(double nameSize) => nameSize + 9.5;
}

/// The board's own places, all in its pixels.
class BoldBoard {
  const BoldBoard({
    required this.width,
    required this.card,
    required this.nameSize,
    required this.seats,
    required this.middleWords,
    required this.noOne,
  });

  final double width;
  final Size card;

  /// The size names are drawn at, the reader's text scale included.
  final double nameSize;

  /// The centre of each friend's card.
  final List<Offset> seats;

  /// The role words on the middle cards.
  final List<Rect> middleWords;

  /// What an arrow says of a vote for nobody.
  final String noOne;
}

class BoldVote {
  const BoldVote.seat(int this.seat);
  const BoldVote.noOne() : seat = null;

  final int? seat;
}

class BoldSeat {
  const BoldSeat({
    required this.name,
    required this.roleWord,
    this.vote,
    this.hangings = 0,
  });

  final String name;

  /// The size of the role word on the card.
  final Size roleWord;

  /// Null: did not vote, and has no arrow.
  final BoldVote? vote;

  /// How many times hanged this evening: a bow each, from three on one bow
  /// and the number.
  final int hangings;
}

enum BoldSays { signAndName, nameOnTwoLines, signAlone }

class BoldArrow {
  const BoldArrow({
    required this.box,
    required this.red,
    required this.says,
    required this.lines,
    required this.textSize,
  });

  final Rect box;

  /// The one it points to hanged.
  final bool red;

  /// A vote for nobody has its sign only where it stands alone.
  final BoldSays says;
  final List<String> lines;
  final double textSize;
}

class BoldPlace {
  const BoldPlace({
    required this.paper,
    required this.lines,
    required this.roleUp,
    this.arrow,
  });

  final Rect paper;
  final List<String> lines;

  /// From the card's lower edge up to its role word, so that nothing covers
  /// the word. On a small phone it can be more than the card has.
  final double roleUp;
  final BoldArrow? arrow;
}

/// Where each of [seats] has its name and vote arrow on the bold end board, in
/// seat order. The rule: a name lies centred under its card with its arrow at
/// its right end, and those that lie side by side are one row, packed left to
/// right. A row too wide gives way in this order, and stops as soon as it fits:
///
/// 1. names slide, as little as they can;
/// 2. names over [BoldMetrics.longName] letters go on two lines;
/// 3. arrows shrink, the widest first: name on two lines, then the sign alone;
/// 4. it lies over the edge of a card that stands up into the row;
/// 5. the shorter names go on two lines too;
/// 6. as few names as can go a paper's height up their cards (or down, where a
///    middle card's role word is in the way), and each height is a row again.
List<BoldPlace> placeBoldVotes(
  BoldBoard board,
  List<BoldSeat> seats, {
  required Set<int> hanged,
  required MeasureText measure,
}) {
  final pieces = [
    for (var i = 0; i < seats.length; i++)
      _Piece(board, seats, i, measure: measure),
  ];
  final crowded = [
    for (final row in _rowsOf(pieces))
      if (!_layRow(board, row, pieces)) row,
  ];
  double settle(Iterable<List<_Piece>> rows) {
    final settled = [
      for (final p in pieces)
        if (!crowded.any((row) => row.contains(p))) p,
    ];
    var cost = 0.0;
    for (final row in rows) {
      cost += _layOnHeights(board, row, settled);
      settled.addAll(row);
    }
    return cost;
  }

  final down = settle(crowded);
  if (down > 0 && settle(crowded.reversed) >= down) settle(crowded);
  return [for (final p in pieces) p.place(hanged, _roleUp(board, p, pieces))];
}

/// [name] on two lines: at the space or hyphen nearest its middle, else in
/// the middle.
List<String> breakName(String name) {
  final letters = name.characters.toList();
  final middle = letters.length / 2;
  var cut = 0;
  for (var i = 1; i < letters.length; i++) {
    if (letters[i - 1] != ' ' && letters[i - 1] != '-') continue;
    if (cut == 0 || (i - middle).abs() < (cut - middle).abs()) cut = i;
  }
  if (cut == 0) cut = middle.ceil();
  return [
    letters.take(cut).join().trimRight(),
    letters.skip(cut).join().trimLeft(),
  ];
}
