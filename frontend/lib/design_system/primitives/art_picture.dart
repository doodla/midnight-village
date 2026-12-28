import 'package:flutter/widgets.dart';

import '../skin/art_set.dart';
import 'asked_again.dart';
import 'retained_art.dart';

/// The one way a skin's picture is drawn: cropped to cover the space it is
/// given, around its focus, and decoded at the size it is shown (times the
/// screen's pixel ratio, rounded up to one of a few steps), never at the
/// asset's full size when it is shown small. See [ArtImage.decodedFor].
class ArtPicture extends RetainedArt {
  const ArtPicture(
    this.image, {
    super.key,
    this.focus,
    this.decodeAt,
    this.inset = 0,
    this.opacity,
    this.tint,
  });

  final ArtImage image;

  /// Overrides the picture's own focus.
  final Alignment? focus;

  /// Decodes the picture for this box whatever box it is drawn in: a secret's
  /// picture, whose box follows its words, is always the one decoded ahead
  /// of the reveal (`secretArt`), so revealing it fetches nothing.
  final Size? decodeAt;

  /// A share of the picture's width cut off every side (a dressed card shows
  /// the inside of its print, framed in paper); the picture itself is as it
  /// was.
  final double inset;

  /// How much of the picture shows, drawn into its own paint (never a
  /// layer): a picture that fades in over another.
  final Animation<double>? opacity;

  /// Its shape alone in this colour, drawn into its own paint: a picture's
  /// paper shadow.
  final Color? tint;

  /// Test hook (`test/flutter_test_config.dart`); null in the app: under test
  /// a picture that is not in the bundle fails the test that shows it.
  @visibleForTesting
  static void Function(ArtImage image)? debugBeforeDraw;

  @override
  bool sameDrawing(ArtPicture previous) =>
      previous.image.path == image.path &&
      previous.image.pixels == image.pixels &&
      previous.image.focus == image.focus &&
      previous.focus == focus &&
      previous.decodeAt == decodeAt &&
      previous.inset == inset &&
      identical(previous.opacity, opacity) &&
      previous.tint == tint;

  @override
  Widget draw(BuildContext context) {
    debugBeforeDraw?.call(image);
    final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    return LayoutBuilder(
      builder: (context, constraints) => _cropped(
        AskedAgain(
          image.path,
          builder: (key, lost) => Image(
            key: key,
            image: image.decodedFor(decodeAt ?? constraints.biggest, ratio),
            fit: BoxFit.cover,
            alignment: focus ?? image.focus,
            opacity: opacity,
            color: tint,
            colorBlendMode: tint == null ? null : BlendMode.srcIn,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            errorBuilder: lost,
          ),
        ),
      ),
    );
  }

  Widget _cropped(Widget picture) => inset <= 0
      ? picture
      : ClipRect(
          child: Transform.scale(scale: 1 / (1 - 2 * inset), child: picture),
        );
}
