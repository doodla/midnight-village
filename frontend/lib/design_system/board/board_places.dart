import 'dart:math' as math;
import 'dart:ui';

import 'board_names.dart';
import 'board_shape.dart';

export 'board_shape.dart';

/// Where everything stands on the village board, for one screen and one table:
/// the same for the whole evening, so a friend found once is found again.
/// Numbers only, in points from the screen's top left.
///
/// The other friends hang in two columns, in seat order: down the left, then
/// down the right. The viewer's own card hangs below, between them, and the
/// three center cards between the columns above it. Where names are too long
/// for that it takes the free place in the right column, or a row to itself.
class BoardPlaces {
  /// [longestName] and [longestLine] are in text sizes: the longest name on one
  /// line, and the widest line there is when every name takes the better break
  /// between two of its words. [inset] is what the phone keeps at the top.
  factory BoardPlaces({
    required Size size,
    required int friends,
    double textScale = 1,
    double longestName = 11 * letter,
    double? longestLine,
    double inset = 0,
  }) {
    final names = NameFit.of(
      size: size,
      friends: friends,
      textScale: textScale,
      whole: longestName,
      broken: longestLine ?? longestName,
    );
    late BoardPlaces places;
    BoardPlaces? hidden;
    for (final written in names.smaller()) {
      for (var shrink = 1.0; shrink > 0.25; shrink -= 0.1) {
        for (final own in _Own.values) {
          if (own == _Own.right && friends.isOdd) continue;
          places = BoardPlaces._lay(
            size: size,
            friends: friends,
            textScale: textScale,
            names: written,
            inset: inset,
            own: own,
            shrink: shrink,
          );
          if (!places.clear) continue;
          if (places.centerSeen) return places;
          hidden ??= places;
        }
      }
    }
    return hidden ?? places;
  }

  factory BoardPlaces._lay({
    required Size size,
    required int friends,
    required double textScale,
    required NameFit names,
    required double inset,
    required _Own own,
    required double shrink,
  }) {
    final shape = BoardShape.nearest(size);
    final stretch = size.height / shape.size.height;
    final (width, height) = (size.width, size.height);
    final sky = shape.sky * stretch;
    final top = shape.top * stretch;
    final bottom = shape.bottom * stretch;
    final big = BoardShape.tallOn(size);
    final left = (friends / 2).floor();
    final right = friends - 1 - left;
    final few = left < 3 && big;
    final free = width - BoardShape.lampBodyOn(size).right - 3;
    final margin = few
        ? (free - 98 * shrink).clamp(23.0, 38.0)
        : (big ? 23.0 : 12.0);

    final NameFit(size: nameSize, :lines, most: nameMost) = names;
    final aside = own == _Own.right;
    final rows = own == _Own.row && !few ? left + 1 : left;
    final nameHeight = _signHeight(nameSize, lines) - (big ? 0 : 2);
    // The rows of a small table, then the center cards with their paper, then
    // the viewer's own card, one under the other.
    final paper = _centerPaper(big);
    final hangs = paper.height - (big ? 14.0 : 9.0);
    final tall = bottom - top - nameHeight - hangs - 4;
    final step = few
        ? math.min(
            152.0,
            math.max(
              (tall - 1.66 * 122 * shrink) / left,
              (tall + 1.66 * (nameHeight - 1)) / (left + 1.66),
            ),
          )
        : math.min(big ? 152.0 : 999.0, (bottom - top) / rows);
    // The first card on the right hangs beside the lamp, never on it.
    final widest = math.max<double>(
      leastCard,
      math.min(
        free - margin,
        few
            ? 98 * shrink
            : (width - 2 * margin - (big ? 186 : 170)) / 2 * shrink,
      ),
    );
    final cardHeight = [
      if (few) 122.0 * shrink,
      widest / 0.76,
      step - nameHeight + 1,
    ].reduce(math.min);
    final cardWidth = math.min(
      math.max<double>(cardHeight * 0.8, leastCard),
      widest,
    );

    final leftX = margin + cardWidth / 2 + 2;
    final rightX = width - margin - cardWidth / 2;
    final firstY = top + cardHeight / 2 + (big ? 4 : 1);
    final ownAt = Offset(
      aside
          ? math.max(
              (leftX + cardWidth / 2 + width - margin) / 2 + (big ? 0 : 12),
              (width +
                      signsApart +
                      signRound +
                      nameSize * (1 + _ownName * letter)) /
                  2,
            )
          : width / 2,
      bottom - nameHeight - cardHeight / 2 + (big ? 4 : 2),
    );
    final between = rightX - leftX - cardWidth;
    var centerWidth = few
        ? cardWidth * 0.66
        : math.min(cardWidth * 0.9, (between - (big ? 36 : 26)) / 3);
    // Where the longest name reaches the paper on the center cards, card and
    // paper stand between one row's names and the next: the paper goes up over
    // its card first, as far as [centerSeen] lets it, then the cards are smaller, and
    // only where they would be too small does it go further.
    final longest = signRound + nameSize + names.widest;
    final reaches =
        !few &&
        math.max(signEdge + longest, leftX + longest / 2) >
            (width - paper.width) / 2;
    final high = cardHeight / cardWidth;
    double below(double card) => math.max(hangs, paper.height - card / 3);
    var drop = below(centerWidth * high);
    if (reaches) {
      final room = step - _signHeight(nameSize, lines);
      final card = math.min(
        centerWidth * high,
        math.max((room - paper.height) * 1.5, leastCenter * high),
      );
      centerWidth = card / high;
      drop = math.min(room - card, below(card));
    }
    final centerScale = centerWidth / cardWidth;
    final centerStep = few
        ? math.max(centerWidth + 16, leastTap)
        : math.max(centerWidth + (big ? 8 : 5), leastTap);
    final centerHalf = cardHeight * centerScale / 2;
    final ownTop = ownAt.dy - cardHeight / 2;
    var centerY = firstY + step * left - cardHeight / 2 + centerHalf + 2;
    if (!few && left < 3 && rows == left) {
      centerY = ownTop - centerHalf - drop - 4;
    } else if (!few) {
      for (var row = 0; row < left; row++) {
        final beside = firstY + step * row;
        final nameTop = beside + cardHeight / 2 - (big ? 9 : 6);
        final at = reaches
            ? math.min(beside, nameTop - drop - centerHalf)
            : beside;
        if (at + centerHalf + drop < ownTop) centerY = at;
      }
    }

    final titleScale = textScale.clamp(1.0, _titleMost);

    return BoardPlaces._(
      size: size,
      shape: shape,
      big: big,
      sky: sky,
      roofline: shape.roofline * stretch,
      hills: shape.hills * stretch,
      inset: inset,
      top: top,
      bottom: bottom,
      foot: shape.foot * stretch,
      card: Size(cardWidth, cardHeight),
      step: step,
      names: names,
      titleScale: titleScale,
      titleFoot: inset + _titleFoot(big, titleScale),
      friends: [
        for (var row = 0; row < left; row++) Offset(leftX, firstY + step * row),
        for (var row = 0; row < right; row++)
          Offset(rightX, firstY + step * row),
        ownAt,
      ],
      centerDrop: drop,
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
    required this.roofline,
    required this.hills,
    required this.inset,
    required this.top,
    required this.bottom,
    required this.foot,
    required this.card,
    required this.step,
    required this.names,
    required this.titleScale,
    required this.titleFoot,
    required this.friends,
    required this.centers,
    required this.centerDrop,
    required this.centerScale,
    required this.nail,
  });

  /// About how wide one letter of a name is, as a share of the text's size: a
  /// name's width in text sizes when only its letters are counted.
  static const letter = 0.555;

  /// No name is written smaller than this at the plain text size, and at a
  /// larger one it grows along, up to [leastNameGrown].
  static const leastName = 14.0;

  /// As small as a name may be written to keep a word of it whole.
  static const leastWhole = 12.0;
  static const leastNameGrown = 18.0;

  /// No friend's card is narrower than this, and no center card than that.
  static const leastCard = 28.0;
  static const leastCenter = 20.0;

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
  static const signRound = signBefore + tokenMore + signGap + signAfter;

  static double _signHeight(double name, int lines) =>
      lines == 1 ? name + 11 : name * lines + 6;

  /// How near a sign comes to the screen's side.
  static const signEdge = 8.0;

  /// The least between two signs.
  static const signsApart = 6.0;

  /// The paper with "Center" on it.
  static Size _centerPaper(bool big) =>
      big ? const Size(72, 24) : const Size(68, 21);

  static double _titleTop(bool big) => big ? 10 : 6;
  static double _titleSize(bool big) => big ? 27 : 20;
  static double _titlePad(bool big) => big ? 18 : 10;
  static double _titleFoot(bool big, double scale) =>
      _titleTop(big) + _titleHeight(big, scale);
  static double _titleHeight(bool big, double scale) =>
      _titleSize(big) * scale * titleFigure + _titlePad(big);

  /// The number in the title against its words, and the most the title grows
  /// with the reader's text size.
  static const titleFigure = 1.32;
  static const _titleMost = 1.3;

  final Size size;

  /// The painting it stands on.
  final BoardShape shape;

  /// A tall phone, with room for the larger parts.
  final bool big;

  /// The roofs' upper edge, the cloth's upper and lower edge, and the height of
  /// the ground at the screen's foot (the button's place).
  final double sky;

  /// The edge the sky ends at, in the middle and over the hills on the right.
  final double roofline;
  final double hills;

  /// What the phone keeps for itself at the top.
  final double inset;
  final double top;
  final double bottom;
  final double foot;

  /// A friend's card, upright.
  final Size card;

  /// From one card in a column to the next.
  final double step;

  /// How every name is written, the reader's text size already in it.
  final NameFit names;

  /// How much the title has grown with the reader's text size, and the lower
  /// edge of its paper, which is as high for any title: nothing of the night may hide it.
  final double titleScale;
  final double titleFoot;

  /// The middle of each friend's card: the others in seat order, the viewer's
  /// own last.
  final List<Offset> friends;

  /// The middle of the cards Left, Middle and Right.
  final List<Offset> centers;

  /// How far the paper "Center" hangs below the middle one.
  final double centerDrop;

  /// A center card's size against [card].
  final double centerScale;

  /// The nail in the cloth the rope hangs from.
  final Offset nail;

  /// Whether nothing touches when the longest name stands anywhere, and no card
  /// hangs on the lamp: a name's sign lies [tuck] over its own card's lower edge
  /// and the paper "Center" over its three cards, and a finger's place may reach
  /// over a sign's end.
  bool get clear {
    final own = friends.length - 1;
    final cards = [
      for (var i = 0; i <= own; i++) cardAt(i),
      for (var i = 0; i < centers.length; i++) centerAt(i),
    ];
    final signs = [
      for (var i = 0; i < own; i++) signAt(i, names.widest),
      signAt(own, _ownName * letter * names.size),
    ];
    final touches = [
      for (var i = 0; i <= own; i++) touchAt(i),
      for (var i = 0; i < centers.length; i++) touchCenter(i),
    ];
    bool meet(Rect a, Rect b) => a.deflate(0.01).overlaps(b);
    bool apart(List<Rect> all, [double by = 0]) {
      for (var i = 0; i < all.length; i++) {
        for (var j = i + 1; j < all.length; j++) {
          if (meet(all[i].inflate(by), all[j])) return false;
        }
      }
      return true;
    }

    return card.width >= leastCard &&
        card.width * centerScale >= leastCenter &&
        apart(cards) &&
        !cards.any((card) => meet(BoardShape.lampBodyOn(size), card)) &&
        apart(touches) &&
        apart(signs, signsApart) &&
        ![
          ...signs,
          ...cards.take(own + 1),
        ].any((other) => meet(centerSign, other)) &&
        !signs.any((sign) {
          final below = Rect.fromLTRB(
            sign.left,
            sign.top + tuck,
            sign.right,
            sign.bottom,
          );
          return cards.any((card) => meet(below, card));
        });
  }

  /// Whether the paper "Center" covers no more than the lower third of the
  /// middle card. The lowest phones have no room for that with many friends.
  bool get centerSeen {
    final card = centerAt(1);
    return card.bottom - centerSign.top <= card.height / 3 + 0.01;
  }

  /// How far a name sign lies up over the lower edge of its card.
  double get tuck => big ? 9 : 6;

  /// The title's sign: its letters' size at the plain text size, and how far
  /// from the screen's top it hangs.
  double get titleSize => _titleSize(big);
  double get titleTop => _titleTop(big);
  double get titleHeight => _titleHeight(big, titleScale);

  double get signHeight => _signHeight(names.size, names.lines);

  /// The width of a sign whose name is [name] wide.
  double signWidth(double name) =>
      signBefore + names.token + signGap + name + signAfter;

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

  /// The paper that says "Center" once for the three cards: over the lower edge
  /// of the middle one, and its letters' size, the same at any text size.
  Rect get centerSign {
    final paper = _centerPaper(big);
    return Rect.fromLTWH(
      centers[1].dx - paper.width / 2,
      centerAt(1).bottom + centerDrop - paper.height,
      paper.width,
      paper.height,
    );
  }

  double get centerSignSize => big ? 15 : 14;

  /// Whether the night's moon stands beside the title's paper, over the hills
  /// on the right: so it does wherever the sky between the largest paper and
  /// the roofs is too low for it. The reader's text size never moves it.
  bool get moonBeside =>
      2 * (roofline - 2 * _moonGap - inset - _titleFoot(big, _titleMost)) <
      _moonMost;

  /// Empty where the phone keeps so much of the sky that a moon would be under
  /// [_moonLeast] high: there is none.
  Size get moon {
    if (!moonBeside) return Size(_moonMost * 54 / 61, _moonMost);
    final height = math.min(44.0, hills - inset - 3 * _moonGap);
    return height < _moonLeast ? Size.zero : Size(height * 54 / 61, height);
  }

  /// The middle of the moon on a night.
  Offset get moonAtNight => moonBeside
      ? Offset(size.width - moon.width / 2 - 2 * _moonGap, hills - _moonGap)
      : Offset(
          size.width * 0.55,
          math.max(
            sky + 4 - (big ? 58 : 17),
            titleFoot + _moonGap + moon.height / 2,
          ),
        );

  double get _moonMost => big ? 61 : 41;
  static const _moonLeast = 14.0;
  static const _moonGap = 2.0;

  /// The widest the title's paper may be: beside it at least half the moon is
  /// free.
  double get titleWidest =>
      size.width -
      (moonBeside && !moon.isEmpty ? moon.width + 6 * _moonGap : 4 * _moonGap);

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
  /// edge, so the friends' names above it stay in sight, and its top always
  /// under the title's paper.
  Rect get hand {
    final foot = bottom - (big ? 13 : 6);
    final width = [
      size.width * 0.56,
      (bottom - top) * 0.72 * 0.8,
      (foot - titleFoot - 8) * 0.8,
    ].reduce(math.min);
    final height = width / 0.8;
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
