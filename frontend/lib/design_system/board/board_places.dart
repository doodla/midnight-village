import 'dart:math' as math;
import 'dart:ui';

import 'board_bands.dart';
import 'board_names.dart';
import 'board_shape.dart';
import 'board_title_place.dart';
import 'board_trio.dart';

export 'board_shape.dart';
export 'board_title_place.dart';

/// Where everything stands on the village board, for one screen and one table:
/// the same for the whole evening, so a friend found once is found again.
/// Numbers only, in points from the screen's top left.
///
/// The other friends hang in two columns, in seat order: down the left, then
/// down the right. The viewer's own card hangs below, in the middle, and the
/// three center cards over it ([BoardTrio]). Where the names beside it are too
/// long for that, it has the lowest row to itself.
class BoardPlaces {
  /// [longestName] and [longestLine] are in text sizes: the longest name on one
  /// line, and the widest line there is when the names that take two lines do
  /// ([BoardName.longest]). [written] is each friend's own, the viewer last;
  /// without it every name is as long as the longest. [inset] is what the phone
  /// keeps at the top.
  factory BoardPlaces({
    required Size size,
    required int friends,
    double textScale = 1,
    double longestName = 11 * letter,
    double? longestLine,
    List<NameLines>? written,
    double inset = 0,
  }) {
    final names = NameFit.of(
      size: size,
      friends: friends,
      textScale: textScale,
      whole: longestName,
      broken: longestLine ?? longestName,
      two: written == null
          ? (longestLine ?? longestName) < longestName
          : written.any((name) => name.lines > 1),
    );
    BoardPlaces? best;
    for (final fit in names.smaller()) {
      if (best != null && fit.size < leastName) break;
      for (final row in _OwnRow.values) {
        final places = BoardPlaces._largest(
          (shrink) => BoardPlaces._lay(
            size: size,
            friends: friends,
            textScale: textScale,
            names: fit,
            written: written,
            inset: inset,
            row: row,
            shrink: shrink,
          ),
        );
        if (places == null) continue;
        final gain = best == null ? 0 : places.card.height / best.card.height;
        if (best == null || gain > _worthIt) best = places;
      }
      if (best != null && best.card.height >= _goodHeight / best.title.scale) {
        break;
      }
    }
    return best ??
        BoardPlaces._lay(
          size: size,
          friends: friends,
          textScale: textScale,
          names: names,
          written: written,
          inset: inset,
          row: _OwnRow.shared,
          shrink: _leastShrink,
        );
  }

  /// The largest cards [lay] has room for; a little smaller where that makes
  /// room for the paper "Center". Null: there is no room at all.
  static BoardPlaces? _largest(BoardPlaces Function(double shrink) lay) {
    BoardPlaces? bare;
    for (var shrink = 1.0; shrink > _leastShrink; shrink -= 0.04) {
      if (bare != null && shrink < bare._shrink - _forPaper) break;
      final places = lay(shrink);
      if (places.card.height < _leastHeight) break;
      if (!places.clear) continue;
      if (places.centerSign != null) return places;
      bare ??= places;
    }
    return bare;
  }

  factory BoardPlaces._lay({
    required Size size,
    required int friends,
    required double textScale,
    required NameFit names,
    required List<NameLines>? written,
    required double inset,
    required _OwnRow row,
    required double shrink,
  }) {
    final title = BoardTitlePlace(size, textScale: textScale, inset: inset);
    final bands = BoardBands(size, title: title);
    final top = bands.down(bands.shape.top);
    final bottom = bands.down(bands.shape.bottom);
    final big = title.big;
    final width = size.width;
    final left = (friends / 2).floor();
    final right = math.max(0, friends - 1 - left);
    final few = left < 3;
    final lamp = bands.lampBody;
    final free = width - lamp.right - 3;
    final margin = few && big
        ? (free - 98 * shrink).clamp(23.0, 38.0)
        : (big ? 23.0 : 12.0);

    // From the cloth's edges to the first card and the last sign, and how far a
    // sign of one line hangs below its card.
    final (over, under) = big ? (4.0, 5.0) : (1.0, 4.0);
    final paper = Size(names.size * 3.3 + 20, names.size + 9);
    final hangs = _signHeight(names.size, 1) - _tuck(big);
    final room = bottom - top - over - under;
    final rows = row == _OwnRow.alone ? left + 1 : left;
    // How far under the last row the viewer's own hangs: level with it, or
    // with its sign just under the last names and its card up between them.
    final longest = names.lines == 1
        ? hangs
        : math.max(hangs, _signHeight(names.size, names.lines) - _tuck(big));
    final below = row == _OwnRow.tucked
        ? longest + signsApart + _tuck(big)
        : 0.0;
    final trio = paper.height + 4 * _apart;
    final widest = math.max<double>(
      leastCard,
      math.min(
        // The first card on the right hangs beside the lamp, never on it.
        free - margin,
        few ? 98 : (width - 2 * margin - (big ? 186 : 170)) / 2,
      ),
    );
    final height =
        shrink *
        math.min(
          widest / 0.76,
          few
              ? math.min(122, (room - trio - (left + 1) * hangs) / (left + 2))
              : (room - below) / rows - hangs,
        );
    final card = Size((height * 0.8).clamp(leastCard, widest), height);
    // A sign that has grown upward leaves the lamp in sight, however low the
    // card over it is.
    final beside = written == null || left >= written.length
        ? names.lines
        : names.linesOf(written[left]);
    final sign = _signHeight(names.size, beside);
    final lit = lamp.bottom - lamp.height * _lampFoot;
    final first = math.max(over, lit - top - height + sign - hangs);
    // The rows reach from the cloth's upper edge to its lower one.
    final step = math.min(
      big ? 152.0 : 999.0,
      few
          ? (room - trio - 2 * height - hangs) / math.max(1, left)
          : (room + over - first - below - height - hangs) /
                math.max(1, rows - 1),
    );

    final leftX = margin + card.width / 2 + 2;
    final rightX = width - margin - card.width / 2;
    final firstY = top + (few ? over : first) + height / 2;
    final places = BoardPlaces._(
      size: size,
      textScale: textScale,
      bands: bands,
      title: title,
      top: top,
      bottom: bottom,
      card: card,
      step: step,
      names: names,
      written: written,
      shrink: shrink,
      friends: [
        for (var row = 0; row < left; row++) Offset(leftX, firstY + step * row),
        for (var row = 0; row < right; row++)
          Offset(rightX, firstY + step * row),
        Offset(width / 2, bottom - under - hangs - height / 2),
      ],
      trio: null,
    );
    final own = places.friends.length - 1;
    BoardTrio? find(Size? paper) => BoardTrio.find(
      x: width / 2,
      card: card,
      apart: math.max(card.width + (big ? 8 : 5), leastTap),
      finger: leastTap,
      paper: paper,
      low: places.cardAt(own).top - _apart,
      high: top + room * (few ? 0 : _lower),
      rows: few
          ? const []
          : [for (var row = rows - 1; row >= 0; row--) firstY + step * row],
      taken: [
        (lamp, _apart),
        for (var i = 0; i <= own; i++) ...[
          (places.cardAt(i), _apart),
          (places.signAt(i, places.planned(i)), _apart),
        ],
      ],
      touched: [for (var i = 0; i <= own; i++) places.touchAt(i)],
    );
    return places._with(find(paper) ?? find(null));
  }

  const BoardPlaces._({
    required this.size,
    required this.textScale,
    required this.bands,
    required this.title,
    required this.top,
    required this.bottom,
    required this.card,
    required this.step,
    required this.names,
    required this.friends,
    required List<NameLines>? written,
    required double shrink,
    required BoardTrio? trio,
  }) : _written = written,
       _shrink = shrink,
       _trio = trio;

  BoardPlaces _with(BoardTrio? trio) => BoardPlaces._(
    size: size,
    textScale: textScale,
    bands: bands,
    title: title,
    top: top,
    bottom: bottom,
    card: card,
    step: step,
    names: names,
    friends: friends,
    written: _written,
    shrink: _shrink,
    trio: trio,
  );

  /// About how wide one letter of a name is, as a share of the text's size: a
  /// name's width in text sizes when only its letters are counted.
  static const letter = 0.555;

  /// No name is written smaller than this at the plain text size, and at a
  /// larger one it grows along, up to [leastNameGrown].
  static const leastName = 14.0;

  /// As small as a name may be written to keep a word of it whole.
  static const leastWhole = 12.0;
  static const leastNameGrown = 18.0;

  /// No card is narrower than this.
  static const leastCard = 28.0;
  static const _leastHeight = 12.0;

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

  /// How far a sign of one line lies up over the lower edge of its card.
  static double _tuck(bool big) => big ? 9 : 6;

  /// The most of a card its own sign may cover.
  static const _covered = 0.5;

  /// The most of the lamp, from its foot up, a sign may cover.
  static const _lampFoot = 0.33;

  /// How near a sign comes to the screen's side.
  static const signEdge = 8.0;

  /// The least between two signs.
  static const signsApart = 6.0;

  /// The least between the center cards or their paper and anything else.
  static const _apart = 3.0;

  /// The center cards hang in the cloth's lower part, from this share of it.
  static const _lower = 0.4;

  static const _leastShrink = 0.2;

  /// Cards this high are large enough: no name is written smaller for more. To
  /// a reader of larger text the names matter more.
  static const _goodHeight = 40.0;

  /// How much larger the cards must be for another order of the rows.
  static const _worthIt = 1.12;

  /// How much smaller every card may be so that the paper "Center" has room.
  static const _forPaper = 0.12;

  final Size size;

  /// The reader's text size.
  final double textScale;

  /// How the painting lies on the screen, and the title's paper over it.
  final BoardBands bands;
  final BoardTitlePlace title;

  BoardShape get shape => bands.shape;

  /// A tall phone, with room for the larger parts.
  bool get big => title.big;

  /// The roofs' upper edge, the edge the sky ends at in the middle, and over
  /// the hills on the right.
  double get sky => bands.down(shape.sky);
  double get roofline => bands.down(shape.roofline);
  double get hills => bands.down(shape.hills);

  /// The cloth's upper and lower edge, and the height of the ground at the
  /// screen's foot (the button's place).
  final double top;
  final double bottom;
  double get foot => bands.foot;

  /// Every card but an open one, upright.
  final Size card;

  /// From one card in a column to the next.
  final double step;

  /// How every name is written, the reader's text size already in it.
  final NameFit names;
  final List<NameLines>? _written;
  final double _shrink;

  /// The middle of each friend's card: the others in seat order, the viewer's
  /// own last.
  final List<Offset> friends;
  final BoardTrio? _trio;

  /// The middle of the cards Left, Middle and Right.
  List<Offset> get centers => _trio?.centers ?? const [];

  CenterWords get centerWords => CenterWords(centers, card, textScale);

  /// The paper that says "Center" once for the three cards, wholly under them;
  /// null where it has no room.
  Rect? get centerSign => _trio?.paper;

  /// The nail in the cloth the rope hangs from.
  Offset get nail => Offset(size.width / 2, top + (big ? 79 : 42));

  /// The most room the name of [friend] takes on its sign, as planned.
  double planned(int friend) {
    if (_written case final written? when friend < written.length) {
      return math.min(names.widest, names.wide(written[friend].line));
    }
    return friend == friends.length - 1
        ? _ownName * letter * names.size
        : names.widest;
  }

  int _lines(int friend) {
    if (_written case final written? when friend < written.length) {
      return names.linesOf(written[friend]);
    }
    return friend == friends.length - 1 ? 1 : names.lines;
  }

  /// Whether nothing touches: a sign lies [tuck] over its own card's lower edge,
  /// and a finger's place may reach over another sign's end.
  bool get clear {
    if (_trio == null) return false;
    final own = friends.length - 1;
    final cards = [for (var i = 0; i <= own; i++) cardAt(i)];
    final signs = [for (var i = 0; i <= own; i++) signAt(i, planned(i))];
    final touches = [for (var i = 0; i <= own; i++) touchAt(i)];
    bool meet(Rect a, Rect b) => a.deflate(0.01).overlaps(b);
    bool apart(List<Rect> all, [double by = 0]) {
      for (var i = 0; i < all.length; i++) {
        for (var j = i + 1; j < all.length; j++) {
          if (meet(all[i].inflate(by), all[j])) return false;
        }
      }
      return true;
    }

    final lamp = bands.lampBody;
    if (!apart(cards) || !apart(touches) || !apart(signs, signsApart)) {
      return false;
    }
    for (var i = 0; i <= own; i++) {
      if (tuck(i) > card.height * _covered || meet(lamp, cards[i])) {
        return false;
      }
      final hung = signs[i].intersect(lamp);
      if (hung.width > 0 && hung.height > lamp.height * _lampFoot) return false;
      for (var j = 0; j <= own; j++) {
        if (i != j && meet(signs[i], cards[j])) return false;
      }
    }
    return true;
  }

  /// How far the sign of [friend] lies up over the lower edge of its card: one
  /// of two lines grows upward where there is no room under it.
  double tuck(int friend) {
    final least = _tuck(big);
    if (_lines(friend) == 1) return least;
    final height = _signHeight(names.size, _lines(friend));
    final room = math.max(
      _signHeight(names.size, 1) - least,
      friend == friends.length - 1 ? 0 : step - card.height - 1,
    );
    return math.max(least, height - room);
  }

  double signHeight(int friend) => _signHeight(names.size, _lines(friend));

  /// The height of a paper with one line of a name's size.
  double get lineHeight => _signHeight(names.size, 1);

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
    width: card.width,
    height: card.height,
  );

  /// Whether the night's moon stands beside the title's paper, over the hills
  /// on the right: so it does wherever the sky between the largest paper and
  /// the roofs is too low for it. The reader's text size never moves it.
  bool get moonBeside =>
      2 * (roofline - 2 * _moonGap - title.lowest) < _moonMost;

  /// Empty where the phone keeps so much of the sky that a moon would be under
  /// [_moonLeast] high: there is none.
  Size get moon {
    if (!moonBeside) return Size(_moonMost * 54 / 61, _moonMost);
    final height = math.min(
      44.0,
      hills - bands.lift - title.inset - 3 * _moonGap,
    );
    return height < _moonLeast ? Size.zero : Size(height * 54 / 61, height);
  }

  /// The middle of the moon on a night.
  Offset get moonAtNight => moonBeside
      ? Offset(size.width - moon.width / 2 - 2 * _moonGap, hills - _moonGap)
      : Offset(
          size.width * 0.55,
          math.max(
            sky + 4 - (big ? 58 : 17),
            title.foot + _moonGap + moon.height / 2,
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
      friends[friend].dy + card.height / 2 - tuck(friend),
      width,
      signHeight(friend),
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
      math.max(card.height - tuck(friend) + signHeight(friend), leastTap),
    );
  }

  Rect touchCenter(int index) => Rect.fromCenter(
    center: centers[index],
    width: math.max(card.width, leastTap),
    height: math.max(card.height, leastTap),
  );

  /// How far a picked card comes up: its sign still holds its foot.
  double get lift => _tuck(big) - 1;

  /// Where a card held up to its player stands: under the title, over the names
  /// from side to side, and down to the first place where it cuts through none
  /// with [least] points for its words; where no place is so far down, to the
  /// last there is. It is the same whatever the card says.
  Rect hand(double least) {
    final top = title.foot + (big ? 6 : 3);
    final papers = [
      for (var i = 0; i < friends.length; i++) signAt(i, planned(i)),
      ?centerSign,
    ];
    bool whole(double foot) => papers.every(
      (paper) => foot <= paper.top - _clear || foot >= paper.bottom + _clear,
    );
    final feet = [
      for (final paper in papers) ...[
        paper.top - _clear,
        paper.bottom + _clear,
      ],
    ].where((foot) => foot > top && whole(foot)).toList()..sort();
    final foot = feet.firstWhere(
      (foot) => foot - top >= least,
      orElse: () => feet.last,
    );
    return Rect.fromLTRB(_handEdge, top, size.width - _handEdge, foot);
  }

  /// How much larger the words on the open card are than the phone's own: as
  /// much as it is wider than a card that holds them well.
  static double larger(Rect hand) => math.max(1, hand.width / _holdsWell);
  static const _holdsWell = 350.0;

  /// Nearer to the sides than any sign ([signEdge]), so none looks out.
  static const _handEdge = 5.0;
  static const _clear = 2.0;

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

/// Where the viewer's own card hangs: level with the last row, just under its
/// names, or in a row of its own.
enum _OwnRow { shared, tucked, alone }
