import 'dart:math' as math;
import 'dart:ui';

/// The three phone shapes the board is painted for. A phone takes the nearest
/// one, and the picture and its landmarks stretch to it together.
enum BoardShape {
  tall(Size(411, 915), sky: 152, top: 237, bottom: 796, foot: 88),
  short(Size(360, 640), sky: 84, top: 143, bottom: 556, foot: 62),
  low(Size(360, 560), sky: 74, top: 125, bottom: 482, foot: 56);

  const BoardShape(
    this.size, {
    required this.sky,
    required this.top,
    required this.bottom,
    required this.foot,
  });

  /// The screen it is painted for.
  final Size size;

  /// Landmarks in the painting, in its own points: where the roofs begin, the
  /// cloth's upper and lower edge, and the height of the ground under it.
  final double sky;
  final double top;
  final double bottom;
  final double foot;

  /// The height of the strip of roofs cut out of it.
  double get roofs => sky + 26;

  /// How it is written in a picture's file name.
  String get file => '${size.width.round()}x${size.height.round()}';

  static BoardShape nearest(Size screen) => values.reduce(
    (a, b) =>
        (b.size.aspectRatio - screen.aspectRatio).abs() <
            (a.size.aspectRatio - screen.aspectRatio).abs()
        ? b
        : a,
  );
}

/// Where everything stands on the village board, for one screen and one table:
/// the same for the whole evening, so a friend found once is found again.
/// Numbers only, in points from the screen's top left.
///
/// The other friends hang in two columns, in seat order: down the left, then
/// down the right. The viewer's own card hangs below, between them, and the
/// three center cards between the columns above it. Where names are too long
/// for that it takes the free place in the right column, or a row to itself.
class BoardPlaces {
  factory BoardPlaces({
    required Size size,
    required int friends,
    double textScale = 1,
    double longestName = 11 * letter,
  }) {
    BoardPlaces? last;
    for (final shrink in const [1.0, 0.9, 0.8, 0.7]) {
      for (final own in _Own.values) {
        if (own == _Own.right && friends.isOdd) continue;
        final places = BoardPlaces._lay(
          size: size,
          friends: friends,
          textScale: textScale,
          longestName: longestName,
          own: own,
          shrink: shrink,
        );
        if (places._clear(longestName)) return places;
        last ??= places;
      }
    }
    return last!;
  }

  factory BoardPlaces._lay({
    required Size size,
    required int friends,
    required double textScale,
    required double longestName,
    required _Own own,
    required double shrink,
  }) {
    final shape = BoardShape.nearest(size);
    final stretch = size.height / shape.size.height;
    final (width, height) = (size.width, size.height);
    final sky = shape.sky * stretch;
    final top = shape.top * stretch;
    final bottom = shape.bottom * stretch;
    final big = height > 720;
    final left = (friends / 2).floor();
    final right = friends - 1 - left;
    final few = left < 3 && big;
    final margin = few ? 38.0 : (big ? 23.0 : 12.0);

    final wanted = friends <= 7 ? (big ? 20.0 : 16.0) : (big ? 16.0 : 14.0);
    final oneLine = (width / 2 - signEdge - 1 - _signRound) / (longestName + 1);
    final lines = oneLine < leastName ? 2 : 1;
    final nameSize = lines == 2
        ? leastName
        : math.min(wanted * math.min(textScale, 1.25), oneLine);
    final aside = own == _Own.right;
    final rows = own == _Own.row && !few ? left + 1 : left;
    final nameHeight = _signHeight(nameSize, lines) - (big ? 0 : 2);
    final step = few
        ? 152.0
        : math.min(big ? 152.0 : 999.0, (bottom - top) / rows);
    final widest = few
        ? 98.0
        : (width - 2 * margin - (big ? 186 : 170)) / 2 * shrink;
    final cardHeight = math.min(
      few ? 122.0 : widest / 0.76,
      step - nameHeight + 1,
    );
    final cardWidth = math.min(math.max<double>(cardHeight * 0.8, 28), widest);

    final leftX = margin + cardWidth / 2 + 2;
    final rightX = width - margin - cardWidth / 2;
    final firstY = top + cardHeight / 2 + (big ? 4 : 1);
    final ownAt = Offset(
      aside
          ? math.max(
              (leftX + cardWidth / 2 + width - margin) / 2 + (big ? 0 : 12),
              width / 2 + (_signRound + nameSize * (1 + _ownName * letter)) / 2,
            )
          : width / 2,
      bottom - nameHeight - cardHeight / 2 + (big ? 4 : 2),
    );
    final between = rightX - leftX - cardWidth;
    final centerWidth = few
        ? cardWidth * 0.66
        : math.min(cardWidth * 0.9, (between - (big ? 36 : 26)) / 3);
    final centerScale = centerWidth / cardWidth;
    final centerStep = few
        ? centerWidth + 16
        : math.max(centerWidth + (big ? 8 : 5), leastTap);
    final centerHalf = cardHeight * centerScale / 2;
    final ownTop = ownAt.dy - cardHeight / 2;
    var centerY = firstY + step * left - cardHeight / 2 + centerHalf + 2;
    if (!few && left < 3 && rows == left) {
      centerY = ownTop - centerHalf - 10;
    } else if (!few) {
      for (var row = 0; row < left; row++) {
        if (firstY + step * row + centerHalf < ownTop - 4) {
          centerY = firstY + step * row;
        }
      }
    }

    return BoardPlaces._(
      size: size,
      shape: shape,
      big: big,
      sky: sky,
      top: top,
      bottom: bottom,
      foot: shape.foot * stretch,
      card: Size(cardWidth, cardHeight),
      step: step,
      nameSize: nameSize,
      nameLines: lines,
      nameMost: width / 2 - signEdge - 1 - _signRound - nameSize,
      friends: [
        for (var row = 0; row < left; row++) Offset(leftX, firstY + step * row),
        for (var row = 0; row < right; row++)
          Offset(rightX, firstY + step * row),
        ownAt,
      ],
      centers: [
        for (var i = -1; i <= 1; i++)
          Offset(width / 2 + i * centerStep, centerY),
      ],
      centerScale: centerScale,
      nail: Offset(width / 2, top + (big ? 79 : 42)),
    );
  }

  const BoardPlaces._({
    required this.size,
    required this.shape,
    required this.big,
    required this.sky,
    required this.top,
    required this.bottom,
    required this.foot,
    required this.card,
    required this.step,
    required this.nameSize,
    required this.nameLines,
    required this.nameMost,
    required this.friends,
    required this.centers,
    required this.centerScale,
    required this.nail,
  });

  /// About how wide one letter of a name is, as a share of the text's size: a
  /// name's width in text sizes when only its letters are counted.
  static const letter = 0.555;

  /// No name is written smaller than this.
  static const leastName = 13.0;

  /// The least a finger is given.
  static const leastTap = 48.0;

  /// A name sign: its paper round the name, the gap after the friend's token,
  /// and how much wider than the letters' size the token is.
  static const signBefore = 4.0;
  static const signGap = 5.0;
  static const signAfter = 8.0;
  static const tokenMore = 4.0;

  /// Letters in the viewer's own sign, "You", with one to spare.
  static const _ownName = 4;
  static const _signRound = signBefore + tokenMore + signGap + signAfter;

  static double _signHeight(double name, int lines) =>
      lines == 1 ? name + 11 : name * lines + 6;

  /// How near a sign comes to the screen's side.
  static const signEdge = 3.0;

  final Size size;

  /// The painting it stands on.
  final BoardShape shape;

  /// A tall phone, with room for the larger parts.
  final bool big;

  /// The roofs' upper edge, the cloth's upper and lower edge, and the height of
  /// the ground at the screen's foot (the button's place).
  final double sky;
  final double top;
  final double bottom;
  final double foot;

  /// A friend's card, upright.
  final Size card;

  /// From one card in a column to the next.
  final double step;

  /// The size every name is written at, the reader's text size already in it.
  final double nameSize;

  /// One line, or two where one cannot hold the longest name; and how wide a
  /// line may be.
  final int nameLines;
  final double nameMost;

  /// The middle of each friend's card: the others in seat order, the viewer's
  /// own last.
  final List<Offset> friends;

  /// The middle of the cards Left, Middle and Right.
  final List<Offset> centers;

  /// A center card's size against [card].
  final double centerScale;

  /// The nail in the cloth the rope hangs from.
  final Offset nail;

  /// Whether nothing touches when the longest name stands anywhere.
  bool _clear(double longestName) {
    final name = math.min(longestName * nameSize, nameMost);
    final own = friends.length - 1;
    final cards = [
      for (var i = 0; i <= own; i++) cardAt(i),
      for (var i = 0; i < centers.length; i++) centerAt(i),
    ];
    final signs = [
      for (var i = 0; i < own; i++) signAt(i, name),
      signAt(own, _ownName * letter * nameSize),
    ];
    bool meet(Rect a, Rect b) => a.deflate(0.01).overlaps(b);
    for (var i = 0; i < cards.length; i++) {
      for (var j = i + 1; j < cards.length; j++) {
        if (meet(cards[i], cards[j])) return false;
      }
    }
    for (var i = 0; i < signs.length; i++) {
      for (var j = i + 1; j < signs.length; j++) {
        if (meet(signs[i], signs[j])) return false;
      }
      final under = signs[i];
      final below = Rect.fromLTRB(
        under.left,
        under.top + tuck,
        under.right,
        under.bottom,
      );
      for (final card in cards) {
        if (meet(below, card)) return false;
      }
    }
    return true;
  }

  /// How far a name sign lies up over the lower edge of its card.
  double get tuck => big ? 9 : 6;

  /// The title's sign: its letters' size at the plain text size, and how far
  /// from the screen's top it hangs.
  double get titleSize => big ? 27 : 20;
  double get titleTop => big ? 10 : 6;

  double get token => nameSize + tokenMore;
  double get signHeight => _signHeight(nameSize, nameLines);

  /// The width of a sign whose name is [name] wide.
  double signWidth(double name) =>
      signBefore + token + signGap + name + signAfter;

  Rect cardAt(int friend) => Rect.fromCenter(
    center: friends[friend],
    width: card.width,
    height: card.height,
  );

  Rect centerAt(int index) => Rect.fromCenter(
    center: centers[index],
    width: card.width * centerScale,
    height: card.height * centerScale,
  );

  /// The sign of [friend], [name] wide: under the middle of the card, slid in
  /// where it would leave the screen.
  Rect signAt(int friend, double name) {
    final width = signWidth(name);
    final least = width / 2 + signEdge;
    final x = friends[friend].dx.clamp(
      least,
      math.max(least, size.width - least),
    );
    return Rect.fromLTWH(
      x - width / 2,
      friends[friend].dy + card.height / 2 - tuck,
      width,
      signHeight,
    );
  }

  /// What a finger may touch for [friend]: the card and its sign, no smaller
  /// than [leastTap].
  Rect touchAt(int friend) {
    final whole = cardAt(friend);
    return Rect.fromLTWH(
      friends[friend].dx - math.max(card.width, leastTap) / 2,
      whole.top,
      math.max(card.width, leastTap),
      math.max(card.height - tuck + signHeight, leastTap),
    );
  }

  Rect touchCenter(int index) => Rect.fromCenter(
    center: centers[index],
    width: math.max(card.width * centerScale, leastTap),
    height: math.max(card.height * centerScale, leastTap),
  );

  /// Where a card held up to its player stands: its foot near the cloth's lower
  /// edge, so the friends' names above it stay in sight.
  Rect get hand {
    final width = math.min(size.width * 0.56, (bottom - top) * 0.72 * 0.8);
    final height = width / 0.8;
    final foot = bottom - (big ? 13 : 6);
    return Rect.fromLTWH(
      (size.width - width) / 2,
      foot - height,
      width,
      height,
    );
  }

  /// The angle a card hangs at, in turns of the board's own hand: [friend] as
  /// in [friends], a center card after the last of ten.
  static double tilt(int friend) => _tilts[friend % _tilts.length];
  static double centerTilt(int index) => tilt(index + 11);
  static const _degree = math.pi / 180;
  static const _tilts = <double>[
    -1.6 * _degree, 1.1 * _degree, -0.7 * _degree, 1.4 * _degree, //
    -1.2 * _degree, 1.5 * _degree, -1.1 * _degree, 0.8 * _degree,
    -1.5 * _degree, 0.5 * _degree, 0, -1.4 * _degree, 0.6 * _degree,
    1.3 * _degree,
  ];
}

/// Where the viewer's own card hangs: between the columns, in the right one's
/// free place, or in a row to itself.
enum _Own { between, right, row }
