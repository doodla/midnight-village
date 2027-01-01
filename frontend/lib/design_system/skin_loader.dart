import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/healing/healing.dart';
import 'load_once_bundle.dart';
import 'primitives/art_precache.dart';
import 'skin/art_resize_stub.dart'
    if (dart.library.js_interop) 'skin/art_resize_web.dart';
import 'skin/art_set.dart';
import 'skin/werewolf_portrait.dart';
import 'skin/card_back.dart';
import 'skin/skin.dart';

/// Gets a skin ready to draw before anything is drawn in it: first the
/// bytes of the picture the app opens on (`openingArt`: 01's village, which
/// the opening wait shows too; 01 decodes it), then the small pictures the
/// next screen may draw (a table's emblems), then the art its secrets show
/// (`secretArt`), decoded. The app does this at start, so the first screen's
/// picture does not queue behind the secrets' and no hold shows an empty
/// card.
class SkinLoader {
  SkinLoader({AssetBundle? bundle, double Function()? devicePixelRatio})
    : _bundle = bundle ?? appAssets,
      _ratio = devicePixelRatio ?? _screenRatio;

  final AssetBundle _bundle;
  final double Function() _ratio;

  /// The bundle it reads from: the app's ([appAssets]) unless given, the
  /// one the screens draw from, so what it reads and decodes is what they
  /// find.
  AssetBundle get bundle => _bundle;

  static double _screenRatio() {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    return views.isEmpty ? 1 : views.first.devicePixelRatio;
  }

  /// Reads the opening picture, then decodes the art [skin]'s secrets show
  /// with the card back [back] (the game this device was last in, if any;
  /// otherwise the fallback, the one outside a game), at this screen's pixel
  /// ratio. If [opening] is supplied, leave the first frame to the village
  /// before decoding anything else. A returning table can start its own warm
  /// immediately, even if the village has not arrived.
  ///
  /// [soon]: small pictures the screen after the opening draws (a table's
  /// emblems), asked for ahead of the secrets', which nobody needs before a
  /// deal: a line that carries a few files at a time brings the first asked
  /// for first. Not waited for.
  ///
  /// [before]: what else must be on the line before any of these (a read the
  /// player waits for), if there is such a thing once the opening picture is in.
  Future<void> prepare(
    Skin skin, {
    Future<void>? opening,
    CardBack back = CardBack.fallback,
    WerewolfPortrait wolf = WerewolfPortrait.fallback,
    List<(ArtImage, Size)> soon = const [],
    Future<void>? Function()? before,
  }) async {
    warmArtDecoder();
    await Future.wait([
      for (final image in openingArt(skin))
        _bundle.load(image.path).then((_) {}, onError: (Object _) {}),
    ]);
    // Give the visible picture the decoder first. This is only the
    // background warm-up. A table already in play requests the whole
    // secret set immediately from the same bundle.
    if (opening != null) {
      // A missing frame report must not prevent worker installation.
      await opening.timeout(const HealTiming().lostAfter, onTimeout: () {});
    }
    if (before?.call() case final asked?) await asked;
    unawaited(
      precacheArt(
        soon,
        devicePixelRatio: _ratio(),
        bundle: _bundle,
        paced: true,
        together: true,
      ),
    );
    await precacheArt(
      secretArt(skin, back: back, wolf: wolf),
      devicePixelRatio: _ratio(),
      bundle: _bundle,
    );
  }
}
