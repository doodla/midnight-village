import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../layout/set_words.dart';
import '../layout/space.dart';
import '../models/role.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/paper_parts.dart';
import '../skin/skin.dart';
import '../skin/werewolf_portrait.dart';
import 'art_picture.dart';
import 'paper_light.dart';
import 'paper_piece.dart';
import 'retained_art.dart';
import 'twine.dart';
import 'you_tag.dart';

/// 08's night order, on the board's right edge: a small moon, one round face
/// for each role of the deck in play that wakes, in the order they wake
/// ([nightOrder]; a role with several cards once), a small sun, and one thin
/// thread through them all. The Werewolf team's faces sit in its red paper.
/// With [you] (My night held: the player's own role, as dealt), that face is
/// lifted and outlined, a "You" tag under it; at rest it marks nobody.
///
/// Not a control: a screen reader hears one line, the roles in order. The
/// faces never grow with the text, nor does its width: the tag is set
/// smaller where large text would make it wider than an outlined face (never
/// under the label floor), so it is as wide at rest as held and nothing
/// moves when the note is held. It sits at the top of its room; where that
/// is short, the gaps close first, then the faces shrink. Nothing in it
/// moves.
class NightRail extends RetainedArt {
  const NightRail({super.key, required this.deck, this.you});

  /// The deck in play (public: the game's set-up).
  final Map<RoleId, int> deck;

  /// The player's own role, marked (My night held); null at rest.
  final RoleId? you;

  /// The roles of [deck] that wake, in the order they wake.
  static List<RoleId> rolesIn(Map<RoleId, int> deck) => [
    for (final role in nightOrder)
      if ((deck[role] ?? 0) > 0) role,
  ];

  /// What a screen reader hears: the roles in order, [you]'s said as yours.
  static String spoken(Map<RoleId, int> deck, {RoleId? you}) {
    final names = [
      for (final role in rolesIn(deck))
        _said(role, deck[role]!, mine: role == you),
    ];
    return '${SpokenCopy.nightOrder.fill({'roles': names.join(', ')})}';
  }

  /// How wide it is on [deck] at this text size: nothing where no role wakes.
  static double widthOf(BuildContext context, Map<RoleId, int> deck) =>
      rolesIn(deck).isEmpty ? 0 : _Rail.of(context).width;

  /// The least height it takes on [deck] at this text size, its gaps closed
  /// and its faces at their smallest, room kept for the "You" tag: below it
  /// the tag would be cut. Nothing where no role wakes.
  static double leastHeightOf(BuildContext context, Map<RoleId, int> deck) {
    final n = rolesIn(deck).length;
    if (n == 0) return 0;
    return _fixed(context.skin.parts, _Rail.of(context)) +
        n * Space.sm +
        (n + 1) * Space.xs;
  }

  static double _fixed(PaperParts parts, _Rail rail) =>
      2 * Space.sm + parts.railMoon + parts.railSun + rail.tagRoom + Space.xs;

  static String _said(RoleId role, int count, {required bool mine}) {
    final name = count > 1 ? role.pluralName : role.displayName;
    return mine ? '${SpokenCopy.nightOrderYou.fill({'role': name})}' : name;
  }

  @override
  bool sameDrawing(NightRail previous) =>
      previous.you == you && mapEquals(previous.deck, deck);

  @override
  Widget draw(BuildContext context) {
    final roles = rolesIn(deck);
    if (roles.isEmpty) return const SizedBox.shrink();
    final rail = _Rail.of(context);
    return SizedBox(
      width: rail.width,
      child: Semantics(
        container: true,
        label: spoken(deck, you: you),
        child: ExcludeSemantics(
          child: IgnorePointer(
            child: LayoutBuilder(
              builder: (context, box) =>
                  _laidOut(context, rail, roles, box.maxHeight),
            ),
          ),
        ),
      ),
    );
  }

  Widget _laidOut(
    BuildContext context,
    _Rail rail,
    List<RoleId> roles,
    double room,
  ) {
    final skin = context.skin;
    final parts = skin.parts;
    final ground = context.ground;
    final n = roles.length;
    final fixed = _fixed(parts, rail);
    var face = parts.railFace;
    var gap = Space.md;
    if (room.isFinite) {
      gap = ((room - fixed - n * face) / (n + 1)).clamp(Space.xs, Space.md);
      if (fixed + n * face + (n + 1) * gap > room) {
        face = math.max(
          Space.sm,
          math.min(face, (room - fixed - (n + 1) * gap) / n),
        );
      }
    }
    final x = rail.column / 2;
    final mine = you == null ? -1 : roles.indexOf(you!);
    var y = Space.sm;
    final moon = Offset(x, y + parts.railMoon / 2);
    y += parts.railMoon + gap;
    final faces = <Offset>[];
    for (var i = 0; i < n; i++) {
      faces.add(Offset(x, y + face / 2));
      y += face + (i == mine ? math.max(gap, rail.tagRoom + Space.xs) : gap);
    }
    final sun = Offset(x, y + parts.railSun / 2);
    final height = y + parts.railSun + Space.sm;
    final lean = PaperLight.of(context);
    final outline = face + 2 * (parts.railHalo + skin.shape.selectedRing);
    return ClipRect(
      child: SizedBox(
        height: room.isFinite ? math.min(height, room) : height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: TwinePainter(
                  route: TwineRoute(moon, Offset.lerp(moon, sun, 0.5)!, sun),
                  kind: TwineKind.move,
                  color: ground.text,
                  shadow:
                      ground.elevation.card.layers.firstOrNull?.color ??
                      ground.shadow,
                  lean: lean,
                  width: parts.railThread,
                  drop: parts.railThread,
                  alpha: parts.railThreadAlpha,
                ),
              ),
            ),
            _at(moon, parts.railMoon, _Cut(_Sky.moon, ground.text)),
            _at(sun, parts.railSun, _Cut(_Sky.sun, parts.railSunPaper)),
            for (final (i, role) in roles.indexed) ...[
              if (i == mine) ...[
                Positioned(
                  left: 0,
                  width: rail.column,
                  top: faces[i].dy + outline / 2,
                  child: Center(
                    child: YouTag(ink: ground.selection, compact: true),
                  ),
                ),
                _at(faces[i], outline, _Ring(ground.selection, face / 2)),
              ],
              _at(faces[i], face, RailFace(role, mine: i == mine)),
            ],
          ],
        ),
      ),
    );
  }

  static Widget _at(Offset centre, double side, Widget child) => Positioned(
    left: centre.dx - side / 2,
    top: centre.dy - side / 2,
    width: side,
    height: side,
    child: child,
  );
}

/// The rail's measures at this text size.
class _Rail {
  const _Rail({required this.column, required this.tagRoom});

  /// Its width, the room to the board's edge aside.
  final double column;

  double get width => column + Space.sm;

  /// The room the "You" tag takes under a face.
  final double tagRoom;

  static _Rail of(BuildContext context) {
    final skin = context.skin;
    final parts = skin.parts;
    final words = SetWords.of(context, NightCopy.you, skin.typography.tag);
    final ring = parts.railHalo + skin.shape.selectedRing;
    final tagRoom = ring + words.height + parts.backingBleed.dy;
    return _Rail(column: parts.railFace + 2 * ring, tagRoom: tagRoom);
  }
}

/// One role's face on 08's rail, cut round, on a disc of its team's paper
/// (the Werewolf team's red, as its card's; the rest the ground's own paper,
/// which stands off it): lifted when it is [mine].
class RailFace extends StatelessWidget {
  const RailFace(this.role, {super.key, required this.mine});

  final RoleId role;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final parts = context.skin.parts;
    final paper = role.team == TeamId.werewolf
        ? parts.werewolfLostPaper
        : context.ground.paper;
    return LayoutBuilder(
      builder: (context, box) {
        final picture = Padding(
          padding: EdgeInsets.all(
            parts.railRim * box.maxWidth / parts.railFace,
          ),
          child: ClipOval(
            child: ArtPicture(
              context.roleFace(role),
              decodeAt: Size.square(parts.railFace),
            ),
          ),
        );
        if (!context.dress.isPaper) {
          return DecoratedBox(
            decoration: BoxDecoration(color: paper, shape: BoxShape.circle),
            child: picture,
          );
        }
        return PaperPiece(
          part: PaperPart.disc,
          id: role,
          fill: paper,
          lifted: mine,
          child: picture,
        );
      },
    );
  }
}

/// The outline round "your" face (of [radius]): a ring of paper
/// `PaperParts.railHalo` out from it, filling the rest of its box.
class _Ring extends StatelessWidget {
  const _Ring(this.color, this.radius);

  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _RingPainter(color, radius + context.skin.parts.railHalo),
  );
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.color, this.inner);

  final Color color;
  final double inner;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addOval(Rect.fromCircle(center: centre, radius: size.width / 2))
        ..addOval(Rect.fromCircle(center: centre, radius: inner)),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.color != color || old.inner != inner;
}

/// The rail's moon by itself, in [color], as large as its box: a night slept
/// through, on a role's card.
class PaperMoon extends StatelessWidget {
  const PaperMoon(this.color, {super.key});

  final Color color;

  @override
  Widget build(BuildContext context) => _Cut(_Sky.moon, color);
}

enum _Sky { moon, sun }

/// The moon or the sun, cut from paper with its shadow.
class _Cut extends StatelessWidget {
  const _Cut(this.kind, this.color);

  final _Sky kind;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      shape: _CutShape(kind, context.skin.parts),
      color: color,
      shadows: context.ground.elevation.badge.litBy(context),
    ),
  );
}

/// A crescent opening to the upper right (a disc with a bite out of it), or
/// a sun of rays round a disc (`PaperParts.railMoonBite`, `railRays`).
class _CutShape extends ShapeBorder {
  const _CutShape(this.kind, this.parts);

  final _Sky kind;
  final PaperParts parts;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final r = rect.shortestSide / 2;
    final c = rect.center;
    if (kind == _Sky.moon) {
      return Path.combine(
        PathOperation.difference,
        Path()..addOval(Rect.fromCircle(center: c, radius: r)),
        Path()..addOval(
          Rect.fromCircle(
            center: c + parts.railMoonBiteAt * r,
            radius: r * parts.railMoonBite,
          ),
        ),
      );
    }
    final rays = parts.railRays;
    final core = r * (1 - parts.railRayShare);
    final star = Path();
    for (var i = 0; i < 2 * rays; i++) {
      final angle = math.pi * i / rays - math.pi / 2;
      final reach = i.isEven ? r : core;
      final p = c + Offset(math.cos(angle), math.sin(angle)) * reach;
      i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
    }
    star.close();
    return Path.combine(
      PathOperation.union,
      star,
      Path()..addOval(Rect.fromCircle(center: c, radius: core)),
    );
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;
}
