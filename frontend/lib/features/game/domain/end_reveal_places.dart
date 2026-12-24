import 'dart:math' as math;
import 'dart:ui';

import 'end_board_cards.dart';
import 'end_board_metrics.dart';

// Where the reveal's pieces are (end_reveal.dart says when): a card's back in
// its slot, a dead card up big in the window, HANGED on it.

/// The sizes the reveal adds to the board's: how big a dead card is up, and
/// how it is turned there.
abstract final class RevealMetrics {
  /// A dead card up is at most this share of the board's width (the mock's) ...
  static const bigWidthShare = 0.58;

  /// ... clear of the top and foot of its room by this, of the board's planks,
  /// and of the next card up.
  static const bigMargin = 12.0;
  static const bigSide = EndMetrics.insetX;
  static const bigApart = 12.0;

  /// The air between them once a Hunter's friend is up too: the twine from
  /// the one to the other is seen in it (where that leaves no name smaller).
  static const tieApart = 36.0;

  /// Where the window would leave a dead card under this tall, the cards
  /// stand in front of the board's foot too, down to "Play again" ...
  static const leastTall = 150.0;

  /// ... if that makes them larger by more than this, this far in from the
  /// board's sides.
  static const stageGain = 1.05;
  static const stageSide = 10.0;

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
  /// from the back's foot. As the card turns it goes down to hang just under
  /// the face's foot, where it covers neither the face nor the role's name.
  static const stampLands = 0.22;

  /// On a back under a long name, wide and low, it lands no wider than this
  /// share of the back's height, and so in its lower half.
  static const stampLow = 1.35;

  /// What of HANGED hangs under the card's foot: its room is kept under every
  /// card that is up.
  static final stampUnder =
      stampTall * math.cos(stampTurn) + stampWide * math.sin(stampTurn);
}

/// Where HANGED goes on a card in its first place up: where it lands on the
/// back ([lands]) and where it is once the face is up ([hangs]), from the
/// card's top left corner, before either is turned. It comes down from no
/// wider than [room], the part of the window the card has to itself.
typedef RevealStampPlace = ({Rect lands, Rect hangs, Rect room});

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

/// The twins of the dead: the one size they are all laid out at (as wide as
/// the widest of their backs: up, a card's size tells nothing) and the height
/// of the portrait in it.
typedef RevealTwin = ({Size size, double portrait});

/// The dead up big: their [twin], and each one's places, one for each wave it
/// is up in.
typedef RevealUp = ({RevealTwin twin, Map<int, List<RevealPlace>> places});

/// A dead card up, and the part of the room it has to itself.
typedef RevealPlace = ({Rect card, Rect room});

RevealStampPlace stampOn(RevealTwin twin, Rect back, RevealPlace place) {
  final Size(:width, :height) = place.card.size;
  final larger = width / twin.size.width;
  Rect at(double middle, double across) => Rect.fromCenter(
    center: Offset(width / 2, middle),
    width: RevealMetrics.stampWide * across,
    height: RevealMetrics.stampTall * across,
  );
  final across =
      larger * math.min(back.width, RevealMetrics.stampLow * back.height);
  final foot = (height + back.height * larger) / 2;
  return (
    lands: at(foot - RevealMetrics.stampLands * across, across),
    hangs: at(
      height -
          EndMetrics.stripUp * larger +
          RevealMetrics.stampUnder * width / 2,
      width,
    ),
    room: place.room,
  );
}

/// Where each of the dead stands while it is up: all that are up in a wave
/// share one room ([_share]). That is the window's; where it is too low for
/// big cards and [playAt] says how far under the board's top "Play again"
/// begins, the room down to there, in front of the board's foot. Their
/// portraits are cut lower where a full one would leave the names smaller than
/// they lie in the slots.
RevealUp bigOf(
  EndBoardPlan plan,
  List<List<EndCard>> waves,
  Map<int, Rect> backs,
  double backPortrait,
  double scroll,
  double? playAt,
) {
  final window = Rect.fromLTRB(
    RevealMetrics.bigSide,
    math.max(scroll + RevealMetrics.bigMargin, RevealMetrics.bigSide),
    plan.boardWidth - RevealMetrics.bigSide,
    math.min(
      scroll + plan.seenAtTop - RevealMetrics.bigMargin,
      plan.boardHeight - RevealMetrics.bigSide,
    ),
  );
  final dead = [for (final wave in waves) ...wave];
  final wide = dead.map((c) => backs[c.id]!.width).fold(0.0, math.max);
  final header = dead.map((c) => c.header).fold(0.0, math.max);
  final full = wide - 2 * EndMetrics.portraitInset;
  RevealTwin twinOf(double portrait) => (
    size: Size(wide, EndMetrics.cardHeight(portrait, header: header)),
    portrait: EndMetrics.portraitHeight(portrait),
  );

  RevealUp upIn(Rect room) {
    RevealUp standing(RevealTwin twin) {
      final places = <int, List<RevealPlace>>{};
      final ids = <int>[];
      for (final wave in waves) {
        final up = [...ids];
        ids.addAll([for (final c in wave) c.id]);
        List<RevealPlace> apart(double gap) => _share(
          room,
          ids.length,
          twin.size,
          widest: RevealMetrics.bigWidthShare * plan.boardWidth,
          gap: gap,
        );
        var at = apart(
          up.isEmpty ? RevealMetrics.bigApart : RevealMetrics.tieApart,
        );
        if (up.isNotEmpty && at.first.card.width < twin.size.width) {
          at = apart(RevealMetrics.bigApart);
        }
        // Those already up move over and the new come in by the shortest
        // ways, so none passes another.
        if (up.isNotEmpty) {
          _shorten(at, up.length, [
            for (final id in up) places[id]!.last.card.center,
            for (final c in wave) backs[c.id]!.center,
          ]);
        }
        for (final (i, id) in ids.indexed) {
          places.putIfAbsent(id, () => []).add(at[i]);
        }
      }
      return (twin: twin, places: places);
    }

    final whole = standing(twinOf(full));
    if (_least(whole).width >= wide) return whole;
    final low = standing(twinOf(backPortrait));
    return _least(low).width > _least(whole).width ? low : whole;
  }

  final inWindow = upIn(window);
  if (playAt == null || _least(inWindow).height >= RevealMetrics.leastTall) {
    return inWindow;
  }
  final onStage = upIn(
    Rect.fromLTRB(
      RevealMetrics.stageSide,
      scroll - EndMetrics.bannerBelow + RevealMetrics.bigMargin,
      plan.boardWidth - RevealMetrics.stageSide,
      scroll + playAt - RevealMetrics.bigMargin,
    ),
  );
  return _least(onStage).width >
          _least(inWindow).width * RevealMetrics.stageGain
      ? onStage
      : inWindow;
}

/// Swaps the places of [at] until no two of them would be nearer the other
/// way round to where their cards come [from]; the first [up], already shown
/// with HANGED on them, move the least.
void _shorten(List<RevealPlace> at, int up, List<Offset> from) {
  double far(int card, int place) =>
      (at[place].card.center - from[card]).distance * (card < up ? 4 : 1);
  for (var again = true; again;) {
    again = false;
    for (var i = 0; i < at.length; i++) {
      for (var j = i + 1; j < at.length; j++) {
        if (far(i, j) + far(j, i) < far(i, i) + far(j, j) - 0.01) {
          final other = at[i];
          at[i] = at[j];
          at[j] = other;
          again = true;
        }
      }
    }
  }
}

/// The smallest the cards of [up] stand.
Size _least(RevealUp up) => up.places.values
    .expand((at) => at)
    .map((p) => p.card.size)
    .reduce((a, b) => b.width < a.width ? b : a);

/// [n] cards of the shape of [card] sharing [room] as large as they go: side
/// by side or stacked, whichever leaves them larger, none wider than [widest].
/// Each is whole in its own share of the room, turned, with HANGED under it.
List<RevealPlace> _share(
  Rect room,
  int n,
  Size card, {
  required double widest,
  required double gap,
}) {
  const turn = RevealMetrics.bigTiltDegrees * math.pi / 180;
  final under = RevealMetrics.stampUnder;
  final tall = card.height / card.width;
  Size cellOf(int columns) {
    final rows = (n / columns).ceil();
    return Size(
      (room.width - gap * (columns - 1)) / columns,
      (room.height - gap * (rows - 1)) / rows,
    );
  }

  double widthIn(Size cell) => [
    widest,
    cell.width / (math.cos(turn) + tall * math.sin(turn)),
    cell.height / (math.sin(turn) + (tall + under) * math.cos(turn)),
  ].reduce(math.min);
  var columns = 1;
  for (var k = 2; k <= n; k++) {
    if (widthIn(cellOf(k)) > widthIn(cellOf(columns))) columns = k;
  }
  final cell = cellOf(columns);
  final width = widthIn(cell);
  return [
    for (var i = 0; i < n; i++)
      () {
        final row = i ~/ columns;
        final inRow = math.min(columns, n - row * columns);
        final along = i % columns - (inRow - 1) / 2;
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
          card: Rect.fromCenter(
            center: own.center.translate(0, -under * width / 2),
            width: width,
            height: width * tall,
          ),
        );
      }(),
  ];
}
