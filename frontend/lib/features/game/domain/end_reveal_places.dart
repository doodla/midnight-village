import 'dart:math' as math;
import 'dart:ui';

import 'end_board_cards.dart';
import 'end_board_metrics.dart';

// Where the reveal's pieces are (end_reveal.dart says when): a card's back in
// its slot, a dead card up big in the window, HANGED on it.

/// The sizes the reveal adds to the board's: how big a dead card is up in the
/// window, and how it is turned there.
abstract final class RevealMetrics {
  /// A dead card up is at most this share of the board's width (the mock's) ...
  static const bigWidthShare = 0.58;

  /// ... clear of the window's top and foot by this, of the board's planks,
  /// and of the next card up.
  static const bigMargin = 12.0;
  static const bigSide = EndMetrics.insetX;
  static const bigApart = 12.0;

  /// How far a dead card is turned at its biggest (the first one way, the
  /// next the other).
  static const bigTiltDegrees = 3.0;

  /// HANGED is about as wide as the card it is stamped on, and this tall;
  /// these are shares of the card's width.
  static const stampWide = 0.96;
  static const stampTall = 0.23;

  /// How far HANGED is turned on its card (radians, the way the card is).
  static const stampTurn = 0.05;

  /// It lands across the lower part of the back: its middle is this far up
  /// from the card's foot. As the card turns it goes down to hang just under
  /// that foot, where it covers neither the face nor the role's name.
  static const stampLands = 0.22;

  /// What of HANGED hangs under the card's foot.
  static final stampUnder =
      stampTall * math.cos(stampTurn) + stampWide * math.sin(stampTurn);

  /// In a window too low for that, HANGED is this share of its size and lies
  /// on the picture, between the eyes and the role's name, from the first.
  static const stampLow = 0.8;
}

/// Where HANGED goes on a card in its first place up: where it lands on the
/// back ([lands]) and where it is once the face is up ([hangs]), from the
/// card's top left corner, before either is turned. HANGED and its rays stay in
/// [room], the part of the window the card has to itself, and its rays off
/// [names], those on the cards that lie face down behind.
typedef RevealStampPlace = ({
  Rect lands,
  Rect hangs,
  Rect room,
  List<Rect> names,
});

/// The back of [c] face down, with a portrait [portrait] wide: as wide as the
/// portrait and its paper, or the name and its room, centred on the card.
/// Never wider or taller than the card.
Rect backOf(EndCard c, double portrait) {
  final width = math.min(
    c.rect.width,
    math.max(portrait + 2 * EndMetrics.portraitInset, c.nameWidth),
  );
  final height = math.min(
    c.rect.height,
    EndMetrics.cardHeight(portrait, header: c.header),
  );
  return Rect.fromCenter(center: c.rect.center, width: width, height: height);
}

/// A dead card's twin in its slot: as wide as the card, its portrait as wide
/// as the paper lets it, so the art fills the card.
Rect upOf(EndCard c) => Rect.fromCenter(
  center: c.rect.center,
  width: c.rect.width,
  height: EndMetrics.cardHeight(
    c.rect.width - 2 * EndMetrics.portraitInset,
    header: c.header,
  ),
);

/// A dead card up in the window, the part of the window it has to itself, and
/// whether what was asked for under it has room there.
typedef RevealPlace = ({Rect card, Rect room, bool under});

/// Where HANGED goes on the big card of [c] at [place].
RevealStampPlace stampOn(EndCard c, RevealPlace place, List<Rect> names) {
  final Size(:width, :height) = place.card.size;
  Rect at(double middle, [double share = 1]) => Rect.fromCenter(
    center: Offset(width / 2, middle),
    width: RevealMetrics.stampWide * width * share,
    height: RevealMetrics.stampTall * width * share,
  );
  final larger = width / upOf(c).width;
  final foot = height - EndMetrics.stripUp * larger;
  final half = RevealMetrics.stampUnder * width / 2;
  const low = RevealMetrics.stampLow;
  final onPicture = at(foot - c.stripHeight * larger - half * low, low);
  return (
    lands: place.under
        ? at(height - RevealMetrics.stampLands * width)
        : onPicture,
    hangs: place.under ? at(foot + half) : onPicture,
    room: place.room,
    names: names,
  );
}

/// The name's strip on [back], the back of [c].
Rect nameOn(EndCard c, Rect back) => EndMetrics.turnedAbout(
  Rect.fromLTWH(back.left, back.top, back.width, c.header),
  back.center,
  EndMetrics.angleOf(c.id, hanged: false),
);

/// Where each dead card stands while it is up: all that are up in a wave
/// share the window ([_share]), so a card has a place for each wave it is up
/// in.
Map<int, List<RevealPlace>> bigOf(
  EndBoardPlan plan,
  List<List<EndCard>> waves,
  Map<int, Rect> up,
  double scroll,
) {
  final room = Rect.fromLTRB(
    RevealMetrics.bigSide,
    math.max(scroll + RevealMetrics.bigMargin, RevealMetrics.bigSide),
    plan.boardWidth - RevealMetrics.bigSide,
    math.min(
      scroll + plan.seenAtTop - RevealMetrics.bigMargin,
      plan.boardHeight - RevealMetrics.bigSide,
    ),
  );
  final widest = RevealMetrics.bigWidthShare * plan.boardWidth;
  final places = <int, List<RevealPlace>>{};
  final standing = <int>[];
  for (final (i, wave) in waves.indexed) {
    standing.addAll([for (final c in wave) c.id]);
    // HANGED is off the first wave's cards before the next comes up.
    final at = _share(
      room,
      [for (final id in standing) up[id]!.size],
      widest: widest,
      under: i == 0 ? RevealMetrics.stampUnder : 0,
    );
    for (final (i, id) in standing.indexed) {
      places.putIfAbsent(id, () => []).add(at[i]);
    }
  }
  return places;
}

/// [cards] (their sizes in their slots) sharing [room] as large as they go:
/// side by side or stacked, whichever leaves them larger, all of one width,
/// none wider than [widest] and none smaller than it is. Each is whole in its
/// own share of the room, turned and with [under] (a share of its width)
/// under it; in a window too low for that, the card alone, in the middle.
List<RevealPlace> _share(
  Rect room,
  List<Size> cards, {
  required double widest,
  required double under,
}) {
  const turn = RevealMetrics.bigTiltDegrees * math.pi / 180;
  const gap = RevealMetrics.bigApart;
  final n = cards.length;
  Size cellOf(int columns) {
    final rows = (n / columns).ceil();
    return Size(
      (room.width - gap * (columns - 1)) / columns,
      (room.height - gap * (rows - 1)) / rows,
    );
  }

  double widthIn(Size cell) => cards.fold(widest, (least, c) {
    final tall = c.height / c.width;
    return [
      least,
      cell.width / (math.cos(turn) + tall * math.sin(turn)),
      cell.height / (math.sin(turn) + (tall + under) * math.cos(turn)),
    ].reduce(math.min);
  });
  var columns = 1;
  for (var k = 2; k <= n; k++) {
    if (widthIn(cellOf(k)) > widthIn(cellOf(columns))) columns = k;
  }
  final cell = cellOf(columns);
  final width = widthIn(cell);
  return [
    for (final (i, c) in cards.indexed)
      () {
        final row = i ~/ columns;
        final inRow = math.min(columns, n - row * columns);
        final along = i % columns - (inRow - 1) / 2;
        final w = math.max(c.width, width);
        final tall = w * c.height / c.width;
        final fits =
            cell.height >=
            w * math.sin(turn) + (tall + under * w) * math.cos(turn) - 0.01;
        final own = Rect.fromCenter(
          center: Offset(
            room.center.dx + along * (cell.width + gap),
            room.top + row * (cell.height + gap) + cell.height / 2,
          ),
          width: cell.width,
          height: cell.height,
        );
        return (
          room: own,
          under: fits,
          card: Rect.fromCenter(
            center: own.center.translate(0, fits ? -under * w / 2 : 0),
            width: w,
            height: tall,
          ),
        );
      }(),
  ];
}
