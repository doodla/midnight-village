import 'dart:math' as math;
import 'dart:ui';

/// The sizes of the end on the painted board, in points. What a board's own
/// size gives is `BoardPlaces`', what names and arrows take is `BoldMetrics`'.
abstract final class BoldEnd {
  /// A card: the paper round its portrait, and that paper's corner.
  static const rim = 2.5;
  static const rimCorner = 3.0;

  /// The role's word on its paper, and the small "Doppelganger" over it.
  static const role = 12.0;
  static const roleFew = 14.5;
  static const roleLine = 1.2;
  static const roleSide = 5.0;
  static const roleEnds = 1.0;
  static const roleCorner = 2.0;

  /// How near a role's word comes to the screen's side, and to the next word.
  static const roleEdge = 3.0;
  static const roleApart = 2.0;

  /// How far a center card's word lies in from the card's edge, as the card's
  /// own share: the middle one's from the top, where three words side by side
  /// have no room, the others' from the foot.
  static const middleDown = 4.5;
  static const middleUp = 13.5;

  /// The rope: its thickness, and the table that gets the thinner one.
  static const rope = 11.0;
  static const ropeThin = 8.0;
  static const ropeThinFrom = 8;
  static const ropeCorner = 7.0;
  static const ropeOut = 0.55;
  static const ropeOver = 0.5;
  static const ropeShade = Offset(2, 5);

  /// How far over the cloth's edge a rope begins, and how far down its card's
  /// side it ends.
  static const ropeAbove = 7.0;
  static const ropeAboveBig = 13.0;
  static const ropeSide = 0.25;

  /// The rope's picture: a row of rope, then the same row's shadow, and what
  /// each rope leaves of it so that no two look alike.
  static const ropeRow = 46.0;
  static const ropeShadeRow = 78.0;
  static const ropeNext = 137.0;

  /// The coiled rope of a day nobody hanged.
  static const hankOver = 8.0;
  static const hankUnder = 6.0;
  static const hankWide = 1.15;
  static const hankLeast = 40.0;

  /// The winner's sprig, by the card's width.
  static const sprigShare = 0.6;
  static const sprigLeast = 32.0;
  static const sprigMost = 46.0;
  static const sprigWide = 0.8;
  static const sprigUp = 0.3;
  static const sprigOut = 0.24;
  static const sprigTurn = -8 * math.pi / 180;

  static const hole = 30.0;
  static const holeShare = 0.5;
  static const holeDown = 0.3;

  /// An arrow: its point, and the paper line round it.
  static const point = 12.0;
  static const arrowLine = 1.6;
  static const ring = 1.0;

  /// A mark's stamp: its words, what it lies over its name's paper, and how
  /// near it comes to the screen's side.
  static const stamp = 12.0;
  static const stampTall = 18.0;
  static const stampOver = 3.0;
  static const stampEdge = 4.0;
  static const stampTurn = 2.5 * math.pi / 180;
  static const stampRoom = 7.0;
  static const portraitAt = -0.6;

  /// The banner: its paper, the flat part of it words may lie on, and its
  /// words.
  static const bannerMost = 392.0;
  static const bannerAside = 10.0;
  static const banner = 88.0;
  static const bannerBig = 128.0;
  static const bannerTop = 4.5;
  static const bannerTopBig = 10.0;
  static const bannerSize = 17.0;
  static const bannerSizeBig = 23.0;
  static const bannerLeast = 14.0;
  static const bannerLine = 1.08;
  static const bannerSmaller = 0.5;

  /// How far the words may shrink to keep each sentence on one line.
  static const bannerWhole = 0.75;

  /// What a taller paper keeps free under its words, where its ends curl in.
  static const bannerCurl = 8.0;
  static const bannerPixels = Size(1460, 477);
  static const bannerFlat = Rect.fromLTRB(250, 133, 1210, 330);
  static const bannerSlice = Rect.fromLTRB(300, 140, 1130, 330);

  /// The foot's papers, as shares of the screen's width.
  static const cog = (0.018, 0.115);
  static const leave = (0.147, 0.174);
  static const what = (0.335, 0.232);
  static const again = (0.585, 0.385);
  static const footTop = 6.0;
  static const footTopBig = 15.0;
  static const footTall = 46.0;
  static const footTallBig = 54.0;
  static const againTall = 50.0;
  static const againTallBig = 66.0;
  static const againTop = 6.0;
  static const againTopBig = 11.0;

  /// The amber paper's thickness, seen at its lower edge.
  static const againEdge = 7.0;
  static const footSide = 6.0;
  static const footLine = 1.12;
  static const footText = 14.0;
  static const footTextBig = 16.0;
  static const leaveText = 15.5;
  static const leaveTextBig = 17.0;
  static const againText = 18.0;
  static const againTextBig = 21.0;
  static const startsText = 14.0;

  /// "Play again" is at least this much larger than who starts.
  static const againOver = 1.2;
  static const footLeast = 12.0;

  /// The check beside a marked "Play again", by the words' size.
  static const check = 0.8;
  static const checkGap = 0.3;
  static const nameLeast = 14.0;
  static const smaller = 0.5;
  static const tap = 44.0;
}
