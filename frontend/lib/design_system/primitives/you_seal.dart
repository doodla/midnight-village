import 'package:flutter/widgets.dart';

import '../skin/art_set.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/end_art.dart';
import '../skin/skin.dart';
import 'art_picture.dart';
import 'paper_light.dart';
import 'paper_piece.dart';

/// A blank seal of wax ([EndPiece.seal]) pressed with a player's sigil;
/// [size] across. The art's own wax is black ([YouSeal]), its sigil in grey
/// as if the wax had taken it; given a [wax] colour, the seal is that wax
/// with all of the art's shading, grain and drips kept, deepened by
/// [relief], and its sigil is the bone of the paper (a tag sealed done is
/// `PaperParts.doneWax`). Plain, it is the sigil alone.
class WaxSeal extends StatelessWidget {
  const WaxSeal({
    super.key,
    required this.token,
    required this.size,
    this.wax,
    this.relief = 1,
  });

  final TokenId? token;
  final double size;

  /// The wax's colour at the art's mean; null keeps the art's own.
  final Color? wax;

  /// How much deeper than the art's the [wax]'s shading is: 1 as drawn;
  /// more lights the rim and sinks the hollows.
  final double relief;

  /// The sigil's share of the seal's width.
  static const sigilShare = 0.52;

  /// How much of the sigil shows over the wax: it is pressed, not painted.
  static const sigilAlpha = 0.78;

  /// The seal art's mean luminance over its wax (0 to 1): a [wax] colour is
  /// what that mean becomes, every other shade in proportion.
  static const artLuminance = 0.157;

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

  /// A matrix that turns the art's wax to [wax]: each pixel's luminance over
  /// [artLuminance], its distance from that mean times [relief], times the
  /// colour.
  static ColorFilter tint(Color wax, {double relief = 1}) {
    List<double> row(double channel) {
      final k = channel * relief / artLuminance;
      return [
        0.2126 * k,
        0.7152 * k,
        0.0722 * k,
        0,
        channel * (1 - relief) * 255,
      ];
    }

    return ColorFilter.matrix(<double>[
      ...row(wax.r),
      ...row(wax.g),
      ...row(wax.b),
      0,
      0,
      0,
      1,
      0,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final paper = context.dress.isPaper;
    final sigil = token == null
        ? null
        : ClipOval(child: ArtPicture(skin.art.token(token!)));
    if (!paper) {
      return ExcludeSemantics(
        child: SizedBox.square(dimension: size, child: sigil),
      );
    }
    final lean = PaperLight.of(context);
    final inner = size * sigilShare;
    final art = ArtPicture(skin.art.end.piece(EndPiece.seal));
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
              if (wax case final wax?)
                ColorFiltered(
                  colorFilter: tint(wax, relief: relief),
                  child: art,
                )
              else
                art,
              if (sigil != null && wax != null)
                ColorFiltered(
                  colorFilter: printed(
                    PaperPiece.fillOf(context, PaperPart.scrap),
                  ),
                  child: SizedBox.square(dimension: inner, child: sigil),
                )
              else if (sigil != null)
                Opacity(
                  opacity: sigilAlpha,
                  child: ColorFiltered(
                    colorFilter: grey,
                    child: SizedBox.square(dimension: inner, child: sigil),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The wax seal that says which card is yours: the black [WaxSeal] pressed
/// with YOUR OWN sigil, [size] across (30 on the end board), and the one
/// thing on the board that differs from phone to phone. Plain, it is the
/// sigil alone. (Not `PaperSeal`: that one is the red seal stamped on a
/// given vote.)
class YouSeal extends StatelessWidget {
  const YouSeal({super.key, required this.token, this.size = 30});

  final TokenId? token;
  final double size;

  /// The sigil's share of the seal's width.
  static const sigilShare = WaxSeal.sigilShare;

  @override
  Widget build(BuildContext context) => WaxSeal(token: token, size: size);
}
