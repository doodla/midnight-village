import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/widgets.dart' show StringCharacters;

part 'end_bold_heights.dart';
part 'end_bold_names.dart';
part 'end_bold_row.dart';
part 'end_bold_search.dart';
part 'end_bold_sizes.dart';
part 'end_bold_ways.dart';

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

  /// Below this no name goes to keep a word whole, and how much smaller the
  /// whole table's names get at a time.
  static const smallestName = 14.0, smaller = .5;

  static const nameLeft = 4.0, nameRight = 8.0, nameUpDown = 7.0;
  static const arrowLeft = 9.0, arrowRight = 17.0, arrowUpDown = 5.2;
  static const between = 5.0;

  static double nameSign(double nameSize) => nameSize + 4;

  static double nameHeight(double nameSize, int lines) =>
      math.max(nameSign(nameSize), lines * nameSize * nameLine) + nameUpDown;

  static double bow(double nameSize) => (nameSize + 9) * .7927;

  /// Two lines of [smallest] need more than a small phone's arrow has.
  static double arrowHeight(double nameSize, int lines) => lines == 1
      ? nameSize + 8
      : math.max(nameSize + 8, 2 * smallest * arrowLine + arrowUpDown);

  static double arrowText(double nameSize) => math.max(13, nameSize * .88);

  static double arrowSign(double nameSize) =>
      (arrowText(nameSize) + 3).roundToDouble();

  static double arrowTwoLines(double nameSize) => math.max(
    smallest,
    (arrowHeight(nameSize, 2) - arrowUpDown) / (2 * arrowLine),
  );

  /// From the lower edge of a name's paper up to its arrow's.
  static const arrowRest = 1.5;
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

  BoldBoard _withNames(double size) => BoldBoard(
    width: width,
    card: card,
    nameSize: size,
    seats: [...seats],
    middleWords: [...middleWords],
    noOne: noOne,
  );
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

  /// How many times hanged this evening.
  final int hangings;
}

/// What an arrow has room for; a vote for nobody never has a sign.
enum BoldSays { signAndName, nameAlone, nameOnTwoLines }

/// How a paper shows the evenings its friend hanged: a bow [each] for one or
/// two, one bow and the number ([counted]), or [leftOut] for want of room.
enum BoldBows { none, each, counted, leftOut }

class BoldArrow {
  const BoldArrow({
    required this.box,
    required this.red,
    required this.says,
    required this.lines,
    required this.textSize,
  });

  final Rect box;

  /// It killed: the one it points to hanged, or was shot by this Hunter.
  final bool red;
  final BoldSays says;
  final List<String> lines;
  final double textSize;
}

class BoldPlace {
  const BoldPlace({
    required this.paper,
    required this.lines,
    required this.textSize,
    required this.dead,
    required this.bows,
    required this.roleUp,
    this.arrow,
  });

  final Rect paper;
  final List<String> lines;

  /// The same for every name on the table, and at most [BoldBoard.nameSize].
  final double textSize;

  /// Hanged, or shot by a Hunter: the paper is red.
  final bool dead;
  final BoldBows bows;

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
/// 3. the widest arrow gives up its sign, then its name goes on two lines;
/// 4. two bows become one with the number;
/// 5. it lies over the edge of a card that stands up into the row;
/// 6. the shorter names go on two lines too;
/// 7. as few names as can go up their cards (or down, where a middle card's
///    role word is in the way), and each height is a row again;
/// 8. where a word would still be covered or off its card, bows are left out;
/// 9. then an arrow stands under its name's paper.
///
/// Where that breaks a name inside a word, every name on the table gets smaller
/// until none is ([_keepWordsWhole]).
///
/// [shots] has each Hunter who shot, and the seat shot.
List<BoldPlace> placeBoldVotes(
  BoldBoard board,
  List<BoldSeat> seats, {
  required Set<int> hanged,
  required BoldNames names,
  Map<int, int> shots = const {},
}) {
  // The phone readies its code for one kind of list: a constant one, in the
  // rehearsal or here, would have it do the work again.
  final its = board._withNames(board.nameSize);
  final stands = _keepWordsWhole(its, [...seats], names);
  bool red(int seat, BoldVote? vote) {
    final target = vote?.seat;
    if (target == null) return false;
    return hanged.contains(target) || shots[seat] == target;
  }

  return [
    for (final (i, s) in stands.indexed)
      s.place(
        dead: hanged.contains(i) || shots.containsValue(i),
        red: red(i, seats[i].vote),
        roleUp: _roleUp(s.piece, stands),
      ),
  ];
}

/// [name] on two lines: at the space or hyphen nearest its middle, else in
/// the middle.
List<String> breakName(String name) {
  final letters = name.characters.toList();
  return _cut(letters, _gapIn(letters));
}

List<String> _cut(List<String> letters, int? gap) {
  final cut = gap ?? (letters.length / 2).ceil();
  return [
    letters.take(cut).join().trimRight(),
    letters.skip(cut).join().trimLeft(),
  ];
}

/// Where [letters] go on after the space or hyphen nearest their middle; null
/// for one word.
int? _gapIn(List<String> letters) {
  final middle = letters.length / 2;
  int? cut;
  for (var i = 1; i < letters.length; i++) {
    if (letters[i - 1] != ' ' && letters[i - 1] != '-') continue;
    if (cut == null || (i - middle).abs() < (cut - middle).abs()) cut = i;
  }
  return cut;
}
