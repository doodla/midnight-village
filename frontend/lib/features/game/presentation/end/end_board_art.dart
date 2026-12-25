import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../../design_system/primitives/art_precache.dart';
import '../../../../design_system/primitives/layered_art.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/primitives/sliced_art.dart';
import '../../../../design_system/skin/art_set.dart';
import '../../../../design_system/skin/end_art.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/end_board_metrics.dart';
import 'try_wolves.dart';

/// The art the end board (10) draws at rest and no screen before it does:
/// the dawn's layers (the scene's own list, as `LayeredArt` draws it), the
/// cut pieces ([SliceArt.all], as `SlicedArt` draws them) and the uncut
/// ones ([EndArt.pictures]). The vote (09) warms them while it is up
/// ([warm]), so the board's first frame has its sky, banner, roof and
/// lantern and nothing is first fetched when it opens. It is the vote's
/// entry of `ArtAhead`, the list of what each screen decodes ahead.
/// `end_board_art_test.dart` holds every file the board paints at rest to it.
abstract final class EndBoardArt {
  /// Every file, by path.
  static List<String> files(Skin skin) {
    final art = skin.art;
    final dawn = art.layeredScene(LayeredSceneId.dawnGallows);
    return [
      for (final layer in dawn.files)
        art.layer(LayeredSceneId.dawnGallows, layer).path,
      for (final cut in SliceArt.all) art.end.piece(cut.piece).path,
      for (final piece in EndArt.pictures) art.end.piece(piece).path,
      if (TryWolves.on) ...[for (final a in TryWolves.art(skin)) a.path],
    ];
  }

  /// How tall the board's sky is on a screen [height] tall under a banner
  /// of two lines: the size the sky is decoded at, and the board's waiting
  /// frame's sky (`EndWaiting`).
  static double band(BuildContext context, double height) =>
      EndMetrics.boardTopFor(
        height,
        SliceArt.banner.natural.height,
        least: BannerSlice.leastTop(context, ''),
      ) +
      EndMetrics.roof;

  /// Test hook: told the files each [warm] reads; null in the app.
  @visibleForTesting
  static void Function(List<String> files)? debugWarmed;

  /// Reads every file once (the bundle keeps the bytes for the run) and
  /// decodes the sky, the cut pieces and the lantern at the sizes the board
  /// draws them. Not awaited: nothing waits for it, and the board is never
  /// held back for its art.
  static void warm(BuildContext context) {
    final skin = context.skin;
    final bundle = DefaultAssetBundle.of(context);
    final paths = files(skin);
    debugWarmed?.call(paths);
    for (final path in paths) {
      unawaited(bundle.load(path).then<void>((_) {}, onError: (Object _) {}));
    }
    final screen = MediaQuery.sizeOf(context);
    final width = screen.width.clamp(0, ScreenFrame.maxWidth).toDouble();
    LayeredArt.precache(
      context,
      LayeredSceneId.dawnGallows,
      Size(width, band(context, screen.height)),
    );
    for (final cut in SliceArt.all) {
      precacheImage(SlicedArt.imageOf(skin, cut), context, onError: (_, _) {});
    }
    unawaited(
      precacheArt(
        [
          (skin.art.end.piece(EndPiece.lantern), EndArt.lanternSize),
          if (TryWolves.on)
            for (final a in TryWolves.art(skin)) (a, TryWolves.decodeAt),
        ],
        devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
        bundle: bundle,
      ),
    );
  }
}
