import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../models/role.dart';
import '../night/night_pick.dart';
import '../primitives/art_precache.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import '../skin/werewolf_portrait.dart';
import 'standin_art.dart';

/// One slice of the board's picture: what of it is drawn ([from], as shares
/// of the picture) and where ([to]).
typedef BoardSlice = ({Rect from, Rect to});

/// A role of the deck in play, how many of it, and its words.
typedef StandinPile = ({RoleId role, int count, String label});

/// Where everything on the stand-in board is, for one phone and one table: the
/// same from the night to the end.
class StandinLayout {
  StandinLayout(
    this.size,
    this.ratio, {
    required this.others,
    required this.piles,
  });

  final Size size;
  final double ratio;

  /// Everyone else, in seat order: down the left side, then the right.
  final List<NightSeat> others;
  final List<StandinPile> piles;

  late final bool small = size.height < 720;
  late final bool least = size.height < 600;
  late final bool ten = others.length > 4;

  /// Logical pixels for one of the drawing's (1233 wide).
  late final double _unit = size.width / 1233;

  /// The cloth, between the two planks.
  late final double top = (small ? 305 : 415) * _unit;
  late final double foot = size.height - (small ? 385 : 505) * _unit;
  late final double middle = size.width / 2;

  double _whole(double y) => (y * ratio).round() / ratio;

  /// The picture's cloth is stretched or squeezed between these rows of it
  /// alone; the planks, the sky and the cobbles keep their shape.
  static const _clothFrom = 400.0;
  static const _clothTo = 960.0;

  /// The slices from the top down, each edge on a whole device pixel.
  late final List<BoardSlice> slices = () {
    final width = StandinArt.board.pixels.width;
    final height = StandinArt.board.pixels.height;
    final scale = size.width / width;
    final over = small ? 64.0 : 0.0;
    final under = small ? height - 70 : height;
    final a = _whole((_clothFrom - over) * scale);
    final b = _whole(size.height - (under - _clothTo) * scale);
    BoardSlice slice(double from, double to, double top, double bottom) => (
      from: Rect.fromLTRB(0, from / height, 1, to / height),
      to: Rect.fromLTRB(0, top, size.width, bottom),
    );
    return [
      slice(over, _clothFrom, 0, a),
      slice(_clothFrom, _clothTo, a, b),
      slice(_clothTo, under, b, size.height),
    ];
  }();

  /// A sign across, the same from the night to the end.
  late final double sign = least
      ? 40
      : small
      ? 46
      : ten
      ? 56
      : 72;

  /// A waiting or done mark on a sign, across.
  late final double seal = least ? 17 : 22;

  late final int _rows = (others.length / 2).ceil();

  /// Every name's words.
  TextStyle nameStyle(Skin skin) => least
      ? skin.typography.nameSmall
      : ten || small
      ? skin.typography.name
      : skin.typography.title;

  /// The words of a name as they are drawn: two on two lines.
  static String wordsOf(String name) => name.replaceFirst(' ', '\n');

  /// The middle of each of [others]' signs, with names' lines [line] tall.
  List<Offset> signsWith(double line) {
    final two = [
      if (_rows > 0) others[_rows - 1],
      if (_rows * 2 == others.length && _rows > 0) others.last,
    ].any((seat) => seat.name.contains(' '));
    final first = top + sign / 2 + (small ? 8 : 16);
    final last =
        foot - line * (two ? 2.1 : 1.25) - sign / 2 - (small ? 2.0 : 8.0);
    final step = _rows < 2
        ? 0.0
        : math.min(
            (last - first) / (_rows - 1),
            ten ? double.infinity : size.height * 0.3,
          );
    return [
      for (final (i, _) in others.indexed)
        Offset(
          size.width * (i < _rows ? StandinArt.left : StandinArt.right),
          first + step * (i < _rows ? i : i - _rows),
        ),
    ];
  }

  /// The end's cards, over the signs at [places] and this phone's own at the
  /// foot, all one size: a step high at most, and as wide as a name where that
  /// is low. The last row stands on the cloth's foot, the others a step apart
  /// above it, so none covers another.
  List<Rect> endCards(List<Offset> places) {
    final step = _rows < 2 ? size.height : places[1].dy - places[0].dy;
    final height = math.min(step - 4, endBox.height);
    final width = math.min(endBox.width, height * 1.5);
    Rect card(double x, double y) =>
        Rect.fromCenter(center: Offset(x, y), width: width, height: height);
    final last = foot - height / 2;
    final down = math.min(
      (height - sign) / 2,
      last - places.map((at) => at.dy).reduce(math.max),
    );
    return [
      for (final at in places) card(at.dx, at.dy + down),
      card(middle, last),
    ];
  }

  /// The most room a card of the end takes, and what its pictures are decoded
  /// for.
  late final Size endBox = Size(size.width * 0.29, size.width * 0.36);

  /// -1 on the left side, 1 on the right.
  double sideOf(int index) => index < _rows ? -1 : 1;

  /// The coil's box, from its nail.
  late final Rect hank = () {
    final height = (foot - top) * (least ? 0.5 : 0.42);
    final pixels = StandinArt.hank.pixels;
    final width = height * pixels.width / pixels.height;
    return Rect.fromLTWH(
      middle - width / 2,
      top + (small ? 0 : 8),
      width,
      height,
    );
  }();

  /// How much of the coil is left when the rope runs from it.
  static const hankLeft = 0.86;

  late final double rope = least
      ? 6
      : small
      ? 7
      : 8.5;

  /// This phone's own sign on the vote.
  late final Rect own = () {
    final across = least
        ? 34.0
        : small
        ? 38.0
        : 46.0;
    return Rect.fromCenter(
      center: Offset(
        middle,
        foot -
            across / 2 -
            (small ? StandinArt.ownClearSmall : StandinArt.ownClear),
      ),
      width: across,
      height: across,
    );
  }();

  /// "My night"'s height on the talk.
  late final double note = least
      ? 38
      : small
      ? 42
      : 54;

  late final double noteTop = foot - note - (small ? 2.0 : 8.0);

  /// The role cards of the talk, two to a row, the last odd one alone.
  late final List<Rect> cards = () {
    final rows = (piles.length / 2).ceil();
    if (rows == 0) return const <Rect>[];
    final gap = least ? 4.0 : 7.0;
    final width = least
        ? 68.0
        : small
        ? 72.0
        : ten
        ? 82.0
        : 88.0;
    final room = noteTop - top - (small ? 10 : 24);
    final height = math.min(width * 1.24, (room - gap * (rows - 1)) / rows);
    final first =
        top +
        (small ? 6 : 12) +
        math.max(0, (room - rows * height - gap * (rows - 1)) / 2);
    return [
      for (final (i, _) in piles.indexed)
        Rect.fromLTWH(
          i == piles.length - 1 && piles.length.isOdd
              ? middle - width / 2
              : middle + (i.isOdd ? 2 : -width - 2),
          first + (i ~/ 2) * (height + gap),
          width,
          height,
        ),
    ];
  }();

  /// The two slips over the sky, and the button on the cobbles.
  late final double headTop = small ? 5 : 22;
  late final double headSide = size.width * 0.03;
  late final double buttonSide = size.width * 0.17;
  late final double buttonFoot = small ? 8 : 18;

  /// From the screen's side to the cloth.
  late final double clothSide = 60 * _unit;

  TextStyle titleStyle(Skin skin) =>
      least ? skin.typography.title : skin.typography.screenTitle;

  /// The size each picture is drawn at, which says the size to decode it at.
  Size get signsBox =>
      StandinArt.signs.pixels * (math.max(sign, own.width) / StandinArt.disc);
  Size get hankBox => hank.size;

  /// Whole: its pieces are cut in the picture's own pixels.
  static const ropeBox = Size.infinite;

  /// Every picture the board draws, for `precacheArt` while the screen before
  /// it is up.
  List<(ArtImage, Size)> art(Skin skin, WerewolfPortrait wolf) => [
    (StandinArt.board, size),
    (StandinArt.signs, signsBox),
    (StandinArt.hank, hankBox),
    (StandinArt.rope, ropeBox),
    ...portraitsAt(skin, [
      for (final (i, pile) in piles.indexed)
        // One decoded copy for the talk's card and the end's larger one.
        (
          pile.role,
          Size(
            math.max(cards[i].width, endBox.width),
            math.max(cards[i].height, endBox.height),
          ),
        ),
    ], wolf),
  ];
}
