import 'package:flutter/widgets.dart';

import '../primitives/clock_banner.dart';
import '../primitives/countdown.dart' show ClockZero;
import '../primitives/screen_frame.dart';
import '../skin/art_set.dart' show LayeredSceneId;
import '../skin/dress.dart';
import '../skin/ground.dart';

/// The night's frame, with no cards on it: the village behind the whole
/// screen and the clock banner across its top. The board (06, `NightBoard`)
/// lays its cards in it, and its wait (05, `NightWaitScreen`) is the frame
/// alone, so what arrives lands on a place already there.
class NightFrame extends StatelessWidget {
  const NightFrame({
    super.key,
    this.dress,
    required this.banner,
    this.stripExtra = 0,
    required this.body,
    this.actions = const [],
  });

  /// `ScreenFrame.dress`; null: as the screen above it.
  final Dress? dress;

  /// The [NightBanner] across its top.
  final Widget banner;

  /// Plain: how much taller than its layout the village strip is.
  final double stripExtra;
  final Widget body;
  final List<Widget> actions;

  /// The board's words (the title, the seconds, the names and captions)
  /// grow with the text size up to this: the cards are what the board
  /// shows, and larger words would leave no room for them.
  static const labelScale = 1.3;

  /// The button's words grow further, as far as a held face's.
  static const buttonScale = 1.6;

  /// The strip of the night village behind the title shows the picture from
  /// this row of pixels down: its roofs and spire, clear of the moon above,
  /// which would sit under the seconds.
  static const villageFrom = 360.0;

  @override
  Widget build(BuildContext context) {
    final dressed = (dress ?? DressScope.of(context)).isPaper;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: buttonScale,
      child: ScreenFrame(
        ground: GroundKind.night,
        dress: dress,
        fitsHeight: true,
        // Dressed up the village is the mood behind the whole screen.
        topScene: dressed ? null : LayeredSceneId.nightVillage,
        topSceneFrom: dressed ? null : villageFrom,
        topArtExtra: dressed ? 0 : stripExtra,
        topArtLayout: dressed ? TopArtLayout.scene : TopArtLayout.strip,
        topSlot: banner,
        body: MediaQuery.withClampedTextScaling(
          maxScaleFactor: labelScale,
          child: body,
        ),
        actions: actions,
      ),
    );
  }
}

/// The night's clock banner: the turn's [title], and what it says once the
/// clock stands at 0.
class NightBanner extends StatelessWidget {
  const NightBanner({
    super.key,
    this.clock,
    required this.title,
    this.titleAtZero,
    required this.countdown,
  });

  /// The clock banner's own key.
  final Key? clock;
  final String title;

  /// What the banner says, aloud too, while the clock reads 0; null: [title].
  final String? titleAtZero;

  /// Null: no number (no deadline is known).
  final Countdown? countdown;

  @override
  Widget build(BuildContext context) => ClockZero(
    countdown: countdown,
    builder: (context, ended) {
      final late = ended ? titleAtZero : null;
      return ClockBanner(
        key: clock,
        title: late ?? title,
        titleHeard: late != null,
        countdown: countdown,
      );
    },
  );
}
