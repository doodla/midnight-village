import 'package:flutter/widgets.dart';

import '../skin/art_set.dart';
import '../skin/dress.dart';
import '../skin/end_art.dart';
import '../skin/skin.dart';
import 'art_picture.dart';
import 'paper_light.dart';

/// The wax seal that says which one is yours: black wax ([EndPiece.seal])
/// pressed with YOUR OWN sigil, in grey as if the wax had taken it; [size]
/// across (30 on the end board). On your card at the end and on "My night".
/// Plain, it is the sigil alone. (Not `PaperSeal`: that one is the red seal
/// stamped on a given vote.)
class YouSeal extends StatelessWidget {
  const YouSeal({super.key, required this.token, this.size = 30});

  final TokenId? token;
  final double size;

  /// The sigil's share of the seal's width.
  static const sigilShare = 0.52;

  /// How much of the sigil shows over the wax: it is pressed, not painted.
  static const sigilAlpha = 0.78;

  /// A matrix that takes the colour out of a picture.
  static const grey = ColorFilter.matrix(<double>[
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  /// A sigil's art as its shape alone, printed in [ink]: its light figure
  /// kept, the dark disc and rim it is drawn on gone.
  static ColorFilter printed(Color ink) => ColorFilter.matrix(<double>[
    0, 0, 0, 0, ink.r * 255, //
    0, 0, 0, 0, ink.g * 255,
    0, 0, 0, 0, ink.b * 255,
    0.2126 * _figure, 0.7152 * _figure, 0.0722 * _figure, 0, -90 * _figure,
  ]);

  /// The figure is the art's light: nothing at 90 of 255, whole by 180.
  static const _figure = 255 / 90;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final sigil = token == null
        ? null
        : ClipOval(child: ArtPicture(skin.art.token(token!)));
    if (!context.dress.isPaper) {
      return ExcludeSemantics(
        child: SizedBox.square(dimension: size, child: sigil),
      );
    }
    final lean = PaperLight.of(context);
    return ExcludeSemantics(
      child: IgnorePointer(
        child: SizedBox.square(
          dimension: size,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              // The seal's shadow: a disc of it, away from the light.
              Transform.translate(
                offset: Offset(lean * 2, 2),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: context.ground.shadow,
                  ),
                  child: SizedBox.square(dimension: size * 0.92),
                ),
              ),
              ArtPicture(skin.art.end.piece(EndPiece.seal)),
              if (sigil != null)
                Opacity(
                  opacity: sigilAlpha,
                  child: ColorFiltered(
                    colorFilter: grey,
                    child: SizedBox.square(
                      dimension: size * sigilShare,
                      child: sigil,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
