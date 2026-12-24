import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../models/role.dart';
import '../primitives/art_picture.dart';
import '../primitives/death_mark.dart';
import '../primitives/face_down_card.dart';
import '../primitives/fit_line.dart';
import '../primitives/night_rail.dart';
import '../primitives/paper_light.dart';
import '../primitives/swap_arrows.dart';
import '../primitives/twine.dart';
import '../skin/card_back_scope.dart';
import '../skin/skin.dart';
import '../skin/werewolf_portrait.dart';
import 'held_face.dart';
import 'role_steps.dart';
import 'role_steps_plan.dart';
import 'step_places.dart';

/// A card in the pictures of a role's card (`RoleStepsCard`): [label] on the
/// strip over its art, bone paper or the Werewolf team's red; face down
/// ([role] null) the game's card back. A role's art is whole, in a window of
/// its own shape, whatever the width the label asks for.
class StepCard extends StatelessWidget {
  const StepCard(
    this.role, {
    super.key,
    this.label,
    this.strip = 0,
    this.style,
    required this.rim,
    this.dead = false,
    this.aside = false,
  });

  final RoleId? role;
  final String? label;

  /// The strip's height; with no [label] the art stands in the [rim] alone.
  final double strip;
  final TextStyle? style;
  final double rim;

  /// With the ribbon of a player who dies.
  final bool dead;

  /// The [label] beside the art, not on a strip over it.
  final bool aside;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final parts = skin.parts;
    final up = role;
    final red = up?.team == TeamId.werewolf;
    final fill = up == null
        ? parts.cardRim
        : red
        ? parts.werewolfLostPaper
        : parts.winnerPaper;
    final radius = BorderRadius.circular(skin.shape.radiusTiny);
    final ink = up == null || red ? parts.onTeamTag : skin.paper.text;
    final name = label == null
        ? null
        : aside
        ? Center(
            child: FitWords(
              label!,
              textAlign: TextAlign.center,
              floor: ReadingFloor.act,
              style: style!.copyWith(color: ink),
            ),
          )
        : Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label!,
                maxLines: 1,
                softWrap: false,
                style: style!.copyWith(color: ink),
              ),
            ),
          );
    final art = AspectRatio(
      aspectRatio: context.roleArt(up ?? RoleId.villager).pixels.aspectRatio,
      child: ClipRRect(
        borderRadius: radius,
        child: up == null
            ? ArtPicture(
                context.cardBack,
                inset: CardBackScope.of(context).frameInset,
                decodeAt: FaceDownSize.board.mock,
              )
            : ArtPicture(context.roleArt(up), decodeAt: HeldFace.portraitBox),
      ),
    );
    final card = DecoratedBox(
      decoration: ShapeDecoration(
        color: fill,
        shadows: context.ground.elevation.badge.litBy(context),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
      child: aside
          ? Padding(
              padding: EdgeInsets.all(rim),
              child: Row(
                children: [
                  art,
                  Expanded(child: name ?? const SizedBox()),
                ],
              ),
            )
          : Padding(
              padding: EdgeInsets.fromLTRB(
                rim,
                name == null ? rim : 0,
                rim,
                rim,
              ),
              child: Column(
                children: [
                  if (name != null)
                    Container(
                      height: strip,
                      padding: EdgeInsets.only(
                        right: dead ? RoleStepsPlan.ribbonRoom : 0,
                      ),
                      child: name,
                    ),
                  Expanded(child: art),
                ],
              ),
            ),
    );
    if (!dead) return card;
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        card,
        Positioned(
          right: -RoleStepsPlan.ribbonOver.dx,
          top: -RoleStepsPlan.ribbonOver.dy,
          child: const DeathRibbon(width: RoleStepsPlan.ribbon),
        ),
      ],
    );
  }
}

/// One piece of the picture beside the portrait, in the box its plan gave it.
class StepPicture extends StatelessWidget {
  const StepPicture(this.piece, this.plan, {super.key, this.aside = false});

  final StepPiece piece;
  final RoleStepsPlan plan;

  /// A card's name beside its art ([StepCard.aside]).
  final bool aside;

  @override
  Widget build(BuildContext context) {
    final type = context.skin.typography;
    final ink = context.ground.text;
    return switch (piece) {
      LookPiece() => const _Look(),
      SwapPiece() => RotatedBox(
        quarterTurns: 1,
        child: CustomPaint(painter: SwapArrows(ink), size: Size.infinite),
      ),
      MoonPiece() => PaperMoon(ink),
      WordPiece(:final word) => Text(
        word,
        style: plan.type.style(StepWords.word, type).copyWith(color: ink),
      ),
      CardPiece(:final role, :final label, :final dead) => StepCard(
        role,
        label: label,
        strip: plan.stripOf(label),
        style: plan.type.style(RoleStepsPlan.labelHow(label), type),
        rim: plan.type.rim,
        dead: dead,
        aside: aside,
      ),
      CenterPiece(:final cards) => Row(
        spacing: RoleStepsPlan.centerGap,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final role in cards)
            Expanded(child: StepCard(role, rim: RoleStepsPlan.centerRim)),
        ],
      ),
    };
  }
}

/// A look's gapped arrow, level, across its box.
class _Look extends StatelessWidget {
  const _Look();

  static const _width = 2.0;
  static const _head = 7.0;
  static const _dash = 4.0;
  static const _gap = 3.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final from = Offset(0, box.maxHeight / 2);
      final to = Offset(box.maxWidth, box.maxHeight / 2);
      return CustomPaint(
        painter: TwinePainter(
          route: TwineRoute(from, Offset.lerp(from, to, 0.5)!, to),
          kind: TwineKind.look,
          color: context.ground.text,
          shadow: context.ground.shadow,
          lean: PaperLight.of(context),
          width: _width,
          drop: 0,
          dash: _dash,
          gap: _gap,
          head: true,
          headSize: _head,
        ),
      );
    },
  );
}

/// The Hunter's thread, down its box from the portrait to the card under it:
/// tied at both ends, no arrow.
class StepThread extends StatelessWidget {
  const StepThread({super.key});

  static const _width = 1.6;

  /// How far it hangs to the side, of its box.
  static const _sag = 0.22;

  /// How far it reaches up over the portrait's paper, and under the small
  /// card's edge.
  static const _over = RoleStepsPlan.portraitRim + 6;
  static const _under = 4.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => CustomPaint(
      painter: TwinePainter(
        route: TwineRoute(
          Offset(box.maxWidth * (0.5 + _sag / 2), -_over),
          Offset(box.maxWidth * (0.5 - _sag), (box.maxHeight - _over) / 2),
          Offset(box.maxWidth / 2, box.maxHeight + _under),
        ),
        kind: TwineKind.move,
        color: context.ground.text,
        shadow: context.ground.shadow,
        lean: PaperLight.of(context),
        width: _width,
        drop: 1,
      ),
    ),
  );
}
