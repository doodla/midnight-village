import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';

import '../skin/dress.dart';
import '../skin/end_art.dart';
import '../skin/skin.dart';
import 'art_picture.dart';
import 'drawn.dart';
import 'paper_light.dart';

/// How death is marked on the end board, and how much of a card's portrait a
/// mark may hide. A mark is the black corner ribbon ([DeathRibbon], on a card
/// for good), which may cover no more than [maxCover] of a portrait, or the
/// HANGED stamp ([InkStamp], in the reveal's moment only), as wide as the card:
/// it lands on the card's back and hangs under the face (`EndReveal.stamps`),
/// so the face and the role's name are seen whatever is pinned to it.
abstract final class DeathMark {
  /// The most of a portrait's area a mark may lie over.
  static const maxCover = 0.35;

  /// How much of a rectangle [mark] lies over [portrait]: its share of the
  /// portrait's area, 0 to 1.
  static double coverOf(Rect portrait, Rect mark) {
    final over = portrait.intersect(mark);
    if (over.width <= 0 || over.height <= 0) return 0;
    return over.width * over.height / (portrait.width * portrait.height);
  }

  /// The ribbon's width on a portrait [portraitWidth] wide: a good third of
  /// it, at least 30 and at most 38 (it reads at arm's length).
  static double ribbonWidth(double portraitWidth) =>
      (portraitWidth * 0.38).clamp(30.0, 38.0);

  /// The ribbon is as tall as its picture says.
  static double ribbonHeight(double width) =>
      width * EndPiece.ribbon.pixels.height / EndPiece.ribbon.pixels.width;

  /// How much of a ribbon is inside the card it is pinned to, along each side:
  /// a little over a quarter, so 92% of it hangs outside, clear of the name.
  static const ribbonInside = 0.28;

  /// How far the ribbon is turned.
  static const ribbonTurn = 14 * math.pi / 180;

  /// The paper behind the ribbon, this much larger than it.
  static const ribbonBacking = 1.16;

  /// How far the ribbon's shadow falls (down, and sideways by the light).
  static const ribbonShadow = 2.5;

  /// Where the ribbon lies for a card at [card], whose portrait is
  /// [portraitWidth] wide: pinned on the top right corner, mostly outside it.
  static Rect ribbonRect(Rect card, double portraitWidth) {
    final width = ribbonWidth(portraitWidth);
    final height = ribbonHeight(width);
    return Rect.fromLTWH(
      card.right - width * ribbonInside,
      card.top - height * (1 - ribbonInside),
      width,
      height,
    );
  }
}

/// The black ribbon of mourning pinned on a hanged card's top right corner:
/// the one death mark that stays. Paper shows it with a bone edge (so it
/// reads on the Werewolf team's red paper) and a shadow away from the light;
/// plain, it is the picture alone. [width] is the ribbon's (see
/// [DeathMark.ribbonWidth]); it is turned [DeathMark.ribbonTurn].
class DeathRibbon extends StatelessWidget {
  const DeathRibbon({super.key, required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final picture = skin.art.end.piece(EndPiece.ribbon);
    final height = DeathMark.ribbonHeight(width);
    final paper = context.dress.isPaper;
    final lean = PaperLight.of(context);
    Widget copy(Color color) => ColorFiltered(
      colorFilter: ColorFilter.mode(color, BlendMode.srcATop),
      child: ArtPicture(picture),
    );
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Transform.rotate(
          angle: DeathMark.ribbonTurn,
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              clipBehavior: Clip.none,
              fit: StackFit.expand,
              children: [
                if (paper) ...[
                  Transform.translate(
                    offset: Offset(
                      lean * DeathMark.ribbonShadow,
                      DeathMark.ribbonShadow,
                    ),
                    child: copy(context.ground.shadow),
                  ),
                  Transform.scale(
                    scale: DeathMark.ribbonBacking,
                    child: copy(skin.paper.paper),
                  ),
                ],
                ArtPicture(picture),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The word HANGED stamped on a card in the reveal's moment only (it lifts
/// off again as the ribbon is pinned), as the mock draws it: a plate of
/// dark ink with a double bone rule round it, the word in bone in the 12 pt
/// tag face, turned a little; in the reveal as large as the card asks ([size]),
/// its force beside it ([StampBurst]). The words are the caller's
/// (`copy.dart`).
///
/// The same stamp in an ink of its own ([plate], solid) and one rule
/// ([inner] off) marks a card on the end board ([CardStamp]) and a marked
/// Play again: a card is short, and the word keeps the reading floor.
class InkStamp extends StatelessWidget {
  const InkStamp({
    super.key,
    required this.label,
    this.turn = -0.07,
    this.size,
    this.plate,
    this.room = padding,
    this.style,
    this.inner = true,
  });

  final String label;

  /// How far it is turned, in radians.
  final double turn;

  /// The plate's size, its word as large as it holds and its rules as heavy
  /// as that asks (null: as large as its word and room).
  final Size? size;

  /// The plate's ink, solid (null: the night's, a little of the card
  /// through it).
  final Color? plate;

  /// The room round the word inside the inner rule.
  final EdgeInsets room;

  /// The word's type, in bone (null: the tag face).
  final TextStyle? style;

  /// The air and the inner rule inside the outer rule.
  final bool inner;

  /// The room round HANGED's word inside the inner rule.
  static const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 2);

  /// The room round a card's stamp's word: a card is narrow and short (the
  /// line's own leading is the air above and below).
  static const tight = EdgeInsets.symmetric(horizontal: 4);

  /// How much wider and taller than its word a stamp with [room] is.
  static double across(EdgeInsets room, {bool inner = true}) =>
      2 * _rules(inner) + room.horizontal;
  static double down(EdgeInsets room, {bool inner = true}) =>
      2 * _rules(inner) + room.vertical;
  static double _rules(bool inner) => inner ? rule + ruleGap + innerRule : rule;

  /// The outer rule, the air inside it, and the inner rule.
  static const rule = 1.5;
  static const ruleGap = 2.0;
  static const innerRule = 1.0;

  /// How much of the plate's ink shows (the card a little through it).
  static const plateAlpha = 0.88;

  /// How tall a stamp stands at its word's own size: a [size] this tall has
  /// the rules as they are.
  static const standing = 24.0;

  /// The line of a word that fills a [size]: capitals alone, no air round them.
  static const _capitals = 0.8;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final bone = skin.paper.paper;
    final size = this.size;
    final heavy = size == null ? 1.0 : size.height / standing;
    final type = (style ?? skin.typography.tag).copyWith(
      color: bone,
      height: size == null ? null : _capitals,
      leadingDistribution: size == null ? null : TextLeadingDistribution.even,
    );
    final radius = BorderRadius.circular(skin.shape.radiusTiny);
    final text = Text(
      label,
      maxLines: 1,
      softWrap: false,
      textAlign: TextAlign.center,
      style: type,
    );
    final word = Padding(
      padding: room,
      child: size == null
          ? Align(widthFactor: 1, heightFactor: 1, child: text)
          : FittedBox(child: text),
    );
    final drawn = DecoratedBox(
      decoration: BoxDecoration(
        color: plate ?? skin.night.ground.withValues(alpha: plateAlpha),
        borderRadius: radius,
        border: Border.all(color: bone, width: rule * heavy),
      ),
      child: inner
          ? Padding(
              padding: EdgeInsets.all(ruleGap * heavy),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: bone, width: innerRule * heavy),
                ),
                child: word,
              ),
            )
          : word,
    );
    return ExcludeSemantics(
      child: Transform.rotate(
        angle: turn,
        child: Drawn(
          DrawnKind.inkStamp,
          child: size == null
              ? drawn
              : SizedBox.fromSize(size: size, child: drawn),
        ),
      ),
    );
  }
}

/// A stamp on an end board's card, square to the card, in its own [ink]:
/// the room the board planned for it (`EndCard.wordRect`), its word set
/// smaller where that is tighter than its word (never under the reading
/// floor: the board plans no less).
class CardStamp extends StatelessWidget {
  const CardStamp({super.key, required this.label, required this.ink});

  final String label;
  final Color ink;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: InkStamp(
      label: label,
      turn: 0,
      plate: ink,
      room: InkStamp.tight,
      inner: false,
    ),
  );
}

/// The force of a stamp hitting a card: bone lines out from where it hit
/// ([from]), seeded so they are the same each time. They begin clear of
/// everything in [clear] (the card and the stamp: a line never crosses a word
/// of theirs), run to the sides and down, and end inside [room], short of the
/// [names] behind. A line with no room for [shortest] is not drawn, and fewer
/// than [fewest] are no force: then there are none. The canvas is the card's,
/// turned [turn] about its middle; [room] and [names] are upright, from the
/// card's top left.
class StampBurst extends CustomPainter {
  const StampBurst({
    required this.ink,
    required this.from,
    required this.clear,
    required this.room,
    this.names = const [],
    required this.turn,
  });

  final Color ink;
  final Offset from;
  final Rect clear;
  final Rect room;
  final List<Rect> names;
  final double turn;

  static const lines = 26;
  static const lineWidth = 3.0;
  static const shortest = 8.0;
  static const fewest = 6;

  /// A line starts this far off what it keeps clear of, and is at most this
  /// share of its width long.
  static const off = 6.0;
  static const reach = 0.24;

  /// How far above level the lines at the two sides begin (radians).
  static const _above = 0.35;

  /// The lines, from and to, on a card of [size].
  List<(Offset, Offset)> linesOn(Size size) {
    final random = math.Random(lines);
    final middle = size.center(Offset.zero);
    final box = clear.inflate(off);
    final inside = room.deflate(lineWidth / 2);
    bool fits(Offset p) {
      final d = p - middle;
      final c = math.cos(turn), s = math.sin(turn);
      final at = middle + Offset(d.dx * c - d.dy * s, d.dx * s + d.dy * c);
      return inside.contains(at) && !names.any((n) => n.contains(at));
    }

    final drawn = <(Offset, Offset)>[];
    for (var i = 0; i < lines; i++) {
      final angle =
          -_above +
          (math.pi + 2 * _above) * (i + 0.5 * random.nextDouble()) / lines;
      final long = reach * clear.width * (0.45 + 0.55 * random.nextDouble());
      final dir = Offset(math.cos(angle), math.sin(angle));
      final start = from + dir * _way(box, dir);
      var length = 0.0;
      while (length <= long && fits(start + dir * length)) {
        length += 1;
      }
      if (length < shortest) continue;
      drawn.add((start, start + dir * (length - 1)));
    }
    return drawn.length < fewest ? const [] : drawn;
  }

  /// How far [from] is from the edge of [box] along [dir].
  double _way(Rect box, Offset dir) {
    final x = dir.dx == 0
        ? double.infinity
        : ((dir.dx > 0 ? box.right : box.left) - from.dx) / dir.dx;
    final y = dir.dy == 0
        ? double.infinity
        : ((dir.dy > 0 ? box.bottom : box.top) - from.dy) / dir.dy;
    return math.min(x, y);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = ink
      ..strokeWidth = lineWidth
      ..strokeCap = StrokeCap.round;
    for (final (a, b) in linesOn(size)) {
      canvas.drawLine(a, b, paint);
    }
  }

  @override
  bool shouldRepaint(StampBurst old) =>
      ink != old.ink ||
      from != old.from ||
      clear != old.clear ||
      room != old.room ||
      !listEquals(names, old.names) ||
      turn != old.turn;
}
