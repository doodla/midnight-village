import 'dart:async';

import 'package:flutter/widgets.dart';

import 'load_once_bundle.dart';
import 'opening_pace.dart';
import 'primitives/art_precache.dart';
import 'primitives/role_card.dart';
import 'skin/art_set.dart';
import 'skin/werewolf_portrait.dart';
import 'skin/card_back.dart';
import 'skin/skin.dart';

/// Gets a skin ready to draw: the bytes of the picture the app opens on
/// (`openingArt`: 01's village, which the opening wait shows too; 01 decodes
/// it), then the art its secrets show (`secretArt`), decoded, so the first
/// screen's picture does not queue behind the secrets' and no hold shows an
/// empty card.
///
/// A phone with no seat to go back to has time: its secrets' art is read at
/// once, as ever, and decoded behind 01, once that is on the glass
/// ([pictureDrawn]), one picture a frame and none under a finger, 02's deck
/// strip first: it is the next to show any. The moment the player taps Start
/// or Join, or a table or a game is named ([hurry]), or the app is hidden,
/// what is left is decoded at once.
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

  static final _waiting = <Completer<void>>{};

  /// The phone is leaving the opening for a table or a game: the secrets' art
  /// still to be decoded behind 01 is decoded now, all of it, the same for
  /// every phone whatever its card. Nothing once all is in.
  static void hurry() {
    for (final hurried in _waiting) {
      if (!hurried.isCompleted) hurried.complete();
    }
  }

  /// Every secret's picture is decoded (or failed), after [prepare].
  Future<void> get decoded => _decoded.future;
  final _decoded = Completer<void>();

  /// Reads the opening picture, then readies the art [skin]'s secrets show
  /// with the card back [back] (the game this device was last in, if any;
  /// otherwise the fallback, the one outside a game), at this screen's pixel
  /// ratio. The secrets' art is asked for once the opening picture is in (or
  /// failed: it costs that picture, and 01 asks again).
  ///
  /// Completes when the start is in, and the page may fetch what serves the
  /// next visits: every picture decoded; or, [behindOpening], every picture
  /// read and 01 drawn, the decoding still going on behind it ([decoded]).
  Future<void> prepare(
    Skin skin, {
    CardBack back = CardBack.fallback,
    WerewolfPortrait wolf = WerewolfPortrait.fallback,
    bool behindOpening = false,
  }) async {
    final uses = secretArt(skin, back: back, wolf: wolf);
    if (behindOpening) return _behindOpening(skin, _stripFirst(uses));
    await Future.wait([for (final image in openingArt(skin)) _read(image)]);
    await _decode(uses);
    _decoded.complete();
  }

  /// Every role's picture in 02's deck strip, then the rest: one order for
  /// every phone.
  static List<(ArtImage, Size)> _stripFirst(List<(ArtImage, Size)> uses) {
    final strip = RoleCardSize.thumbSmall.thumbnail;
    return [
      ...uses.where((use) => use.$2 == strip),
      ...uses.where((use) => use.$2 != strip),
    ];
  }

  Future<void> _behindOpening(Skin skin, List<(ArtImage, Size)> uses) async {
    final hurried = Completer<void>();
    bool stop() => hurried.isCompleted;
    _waiting.add(hurried);
    final hidden = AppLifecycleListener(onHide: hurry);
    final finger = FingerWatch();

    final opening = [
      for (final image in openingArt(skin)) (image, _read(image)),
    ];
    // Whatever goes wrong there costs the wait for 01, never the pictures.
    final drawn = Future.wait([
      for (final (image, read) in opening)
        pictureDrawn(
          image,
          read: read,
          devicePixelRatio: _ratio,
          bundle: _bundle,
          stop: stop,
        ),
    ]).then((_) {}, onError: (Object _) {});
    await Future.wait([for (final (_, read) in opening) read]);
    // Read now, not when each is decoded: a bundle that keeps no bytes (not
    // the web's) reads its own files, and has nothing to be ahead of.
    final reads = _bundle is LoadOnceBundle
        ? Future.wait([
            for (final image in {for (final (i, _) in uses) i}) _read(image),
          ])
        : Future<void>.value();
    await Future.any([drawn, hurried.future]);

    final decoding =
        Future.any([
          _decode(uses, paced: true, before: finger.lifted, stop: stop),
          hurried.future,
        ]).then((_) => stop() ? _decode(uses) : null).whenComplete(() {
          _waiting.remove(hurried);
          hidden.dispose();
          finger.dispose();
          _decoded.complete();
        });
    await (stop() ? decoding : Future.any([reads, decoding]));
  }

  /// Reads [image]'s file, for whoever decodes it; whether it came.
  Future<bool> _read(ArtImage image) =>
      _bundle.load(image.path).then((_) => true, onError: (Object _) => false);

  Future<void> _decode(
    List<(ArtImage, Size)> uses, {
    bool paced = false,
    Future<void> Function()? before,
    bool Function()? stop,
  }) => precacheArt(
    uses,
    devicePixelRatio: _ratio(),
    bundle: _bundle,
    paced: paced,
    before: before,
    stop: stop,
  );
}
