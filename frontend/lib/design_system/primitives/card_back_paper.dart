import 'package:material_ui/material_ui.dart';

import '../feel/press_paint.dart';
import '../skin/card_back_scope.dart';
import '../skin/skin.dart';
import 'art_picture.dart';
import 'deckle.dart';
import 'deckled_paper.dart';
import '../skin/elevation.dart';

/// A card back of dressed paper: a layer of red paper with the card's navy
/// paper laid on it a rim smaller, both deckled, the lower with a shadow cast
/// by the paper above it. The picture inside is the card's art as it is, its
/// own printed edge left outside the navy layer (`CardBack.frameInset`); the
/// edge of the card is two cut layers and their shadows, never a line. Given
/// a [press] (`Pressable`'s), the card casts [pressed] as far as the press
/// goes, by paint alone.
class CardBackPaper extends StatelessWidget {
  const CardBackPaper({
    super.key,
    required this.id,
    required this.elevation,
    this.over,
    this.press,
    this.pressed,
    this.decodeAt,
  });

  final Object id;

  /// What the whole card casts.
  final Elevation elevation;

  /// Laid over the picture (the hold ring), within its plain middle.
  final Widget? over;

  final Animation<double>? press;

  /// What the whole card casts all the way down.
  final Elevation? pressed;

  /// The box its picture is decoded for, whatever box it is drawn in (a card
  /// carried from a larger one keeps that one's sharp picture).
  final Size? decodeAt;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ground = context.ground;
    final parts = skin.parts;
    final art = context.cardBack;
    final inset = CardBackScope.of(context).frameInset;
    return LayoutBuilder(
      builder: (context, box) {
        final rim = (box.maxWidth * 0.035).clamp(2.0, 5.0);
        final top = DeckleBorder(
          seed: deckleSeed((id, 'top')),
          depth: parts.deckleDepth,
          step: parts.deckleStep,
        );
        Decoration under(Elevation elevation) => deckledPaper(
          context,
          fill: parts.cardRim,
          id: (id, 'rim'),
          elevation: elevation,
          depth: parts.deckleDepth,
          step: parts.deckleStep,
          edgeLine: false,
          side: BorderSide.none,
        );
        final press = this.press;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (press == null)
              DecoratedBox(decoration: under(elevation))
            else
              PressDecoration(
                press: press,
                rest: under(elevation),
                down: under(pressed ?? elevation),
                // A pick cuts its shadow in, as before.
                duration: Duration.zero,
              ),
            Padding(
              padding: EdgeInsets.all(rim),
              child: DecoratedBox(
                decoration: deckledPaper(
                  context,
                  fill: skin.night.ground,
                  id: (id, 'top'),
                  elevation: ground.elevation.badge,
                  depth: parts.deckleDepth,
                  step: parts.deckleStep,
                  edgeLine: false,
                  side: BorderSide.none,
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    DeckleClip(
                      shape: top,
                      child: ArtPicture(art, inset: inset, decodeAt: decodeAt),
                    ),
                    if (over case final over?)
                      ClipRect(clipper: DeckleMiddle(top), child: over),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
