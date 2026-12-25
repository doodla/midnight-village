import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../core/update/stale_smell.dart';

import '../faces/held_face.dart';
import '../faces/role_steps_plan.dart';
import '../load_once_bundle.dart';
import '../models/role.dart';
import '../skin/art_set.dart';
import '../skin/card_back.dart';
import '../skin/end_art.dart';
import '../skin/skin.dart';
import '../skin/werewolf_portrait.dart';
import 'death_mark.dart';
import 'deck_pile.dart';
import 'face_down_card.dart';
import 'role_card.dart';

/// The pictures a secret can show, at the sizes it shows them: every role's
/// portrait in a held face's portrait slot (`HeldFace`) and in every
/// thumbnail (the deck strips), and the card back in use ([back]: at start,
/// before any game, the fallback) at every face-down size. Only the back in
/// use: the other four are fetched by no one.
/// Decoding all of them before any is shown means the first hold never
/// shows an empty face, and revealing a role fetches nothing: no request for
/// one role's picture crosses the table's Wi-Fi at the moment a player looks
/// at their card.
List<(ArtImage, Size)> secretArt(
  Skin skin, {
  CardBack back = CardBack.fallback,
  WerewolfPortrait wolf = WerewolfPortrait.fallback,
}) => [
  for (final role in RoleId.values) ...[
    (skin.art.role(role, wolf: wolf), HeldFace.portraitBox),
    for (final size in RoleCardSize.values)
      if (size.thumbnail case final thumbnail?)
        (skin.art.role(role, wolf: wolf), thumbnail),
  ],
  for (final size in FaceDownSize.values) (skin.art.cardBack(back), size.mock),
  // On the card that dies with the Hunter.
  (
    skin.art.end.piece(EndPiece.ribbon),
    Size(RoleStepsPlan.ribbon, DeathMark.ribbonHeight(RoleStepsPlan.ribbon)),
  ),
  // A face that saw no card (the moon over the sleeping village).
  (skin.art.sleepingVillage, HeldFace.portraitBox),
];

/// The portraits of the deck in play ([roles], the Werewolf's [wolf]) in
/// every window a pile of the talk's deck may be given
/// (`DeckPile.portraitWidths`: the square picks one from the room left;
/// they round to one or two decodes each), and the faces of those that wake
/// on the night order's rail (`NightRail`).
List<(ArtImage, Size)> deckArt(
  Skin skin,
  Iterable<RoleId> roles,
  WerewolfPortrait wolf,
) => [
  for (final role in roles) ...[
    for (final width in DeckPile.portraitWidths(skin.parts))
      (skin.art.role(role, wolf: wolf), DeckPile.window(width)),
    if (nightOrder.contains(role))
      (skin.art.face(role, wolf: wolf), Size.square(skin.parts.railFace)),
  ],
];

/// The picture the app opens on: 01's village (`TopArtLayout.fill`), which
/// the opening wait shows too. Its bytes are read before [secretArt]'s
/// (`SkinLoader`), so it is not queued behind the secrets' pictures on a slow
/// line; it is not decoded here: 01 decodes it at the size it draws, from
/// those same bytes (`LoadOnceBundle`). Decoded here at full size, it was a
/// second, larger copy that no screen drew.
List<ArtImage> openingArt(Skin skin) => [skin.art.streetDoor];

/// Decodes the Werewolf portrait [wolf] at the sizes secrets show it, for the
/// game that is about to show it (the one in use, not the other two).
Future<void> precacheWerewolf(BuildContext context, WerewolfPortrait wolf) {
  final skin = context.skin;
  return precacheArt(
    [
      (skin.art.role(RoleId.werewolf, wolf: wolf), HeldFace.portraitBox),
      for (final size in RoleCardSize.values)
        if (size.thumbnail case final thumbnail?)
          (skin.art.role(RoleId.werewolf, wolf: wolf), thumbnail),
    ],
    devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    bundle: DefaultAssetBundle.of(context),
  );
}

/// Decodes card back [back] at every face-down size, for the game that is
/// about to show it: the one back in use, not the other four. Not awaited by
/// anyone; a card back never waits for it (an undecoded one draws a frame
/// late from the bundle).
Future<void> precacheCardBack(BuildContext context, CardBack back) {
  final skin = context.skin;
  final dpr = MediaQuery.devicePixelRatioOf(context);
  return precacheArt(
    [
      for (final size in FaceDownSize.values)
        (skin.art.cardBack(back), size.mock),
      // Every step a back can be decoded at (`ArtImage.decodeWidth`): a card
      // drawn at a size no mock has (the board's, a phone's) still has its
      // picture on its first frame.
      for (final box in skin.art.cardBack(back).decodeSteps(dpr))
        (skin.art.cardBack(back), box),
    ],
    devicePixelRatio: dpr,
    bundle: DefaultAssetBundle.of(context),
  );
}

/// Decodes each picture in [uses] at the size `ArtPicture` will draw it, into
/// the image cache, and completes when all are in (or failed: a missing
/// picture costs that picture, not the app). [bundle] must be the one the
/// widget tree draws from (`DefaultAssetBundle`): a decoded picture is kept
/// under its bundle, so one decoded from another bundle is not found when it
/// is drawn. The app's is [appAssets], the default. A picture that does not
/// decode (the bytes were not a picture: a Wi-Fi sign-in page) is evicted
/// from the bundle, so the next draw reads it again.
///
/// [paced]: one picture at a time, for art decoded ahead of the screen that
/// draws it (`ArtAhead`) while another is up. Those of [uses] the screen up
/// now is already decoding are waited on first, so nothing is decoded beside
/// them; then each of the rest, in order, starts once the one before is in
/// and a frame has been drawn since, so no frame carries more than one
/// decode (in Chrome each ends with a resize on the main thread). One the
/// cache holds costs nothing; it stops at the first picture after [stop]
/// says so.
///
/// [together], with [paced]: for small pictures any of which may be drawn next
/// (02's emblems). Every file is asked for at once, and decoded in the order
/// they come. A silent or lost one holds up no other, and is no picture on
/// its way (`ImageCache.pendingImageCount`) until it is in. [bundle] keeps what
/// it read ([LoadOnceBundle]), so nothing is fetched twice; a lost one is asked
/// for again by whoever draws it.
Future<void> precacheArt(
  Iterable<(ArtImage, Size)> uses, {
  required double devicePixelRatio,
  AssetBundle? bundle,
  bool paced = false,
  bool together = false,
  bool Function()? stop,
}) {
  final configuration = ImageConfiguration(
    bundle: bundle ?? appAssets,
    devicePixelRatio: devicePixelRatio,
  );
  if (paced) {
    final decodes = <(String, int), (ImageProvider, String)>{
      for (final (image, box) in uses)
        (image.path, image.decodeWidth(box, devicePixelRatio)): (
          image.decodedFor(box, devicePixelRatio),
          image.path,
        ),
    };
    final run = together ? _asTheyCome : _oneByOne;
    return run(decodes.values, configuration, stop ?? () => false);
  }
  return Future.wait([
    for (final (image, box) in uses)
      _resolve(
        image.decodedFor(box, devicePixelRatio),
        configuration,
        image.path,
      ),
  ]);
}

/// Test hook: told the cache key of each picture a [precacheArt] `paced` run
/// decodes or waits on; null in the app.
@visibleForTesting
void Function(Object key)? debugPacedDecode;

Future<void> _oneByOne(
  Iterable<(ImageProvider, String)> decodes,
  ImageConfiguration config,
  bool Function() stop,
) async {
  final cache = PaintingBinding.instance.imageCache;
  final later = <(ImageProvider, String, Object)>[];
  for (final (provider, path) in decodes) {
    if (stop()) return;
    final Object key;
    try {
      key = await provider.obtainKey(config);
    } on Object {
      continue;
    }
    final status = cache.statusForKey(key);
    if (status.pending) {
      debugPacedDecode?.call(key);
      await _resolve(provider, config, path);
    } else if (!status.tracked) {
      later.add((provider, path, key));
    }
  }
  for (final (provider, path, key) in later) {
    if (stop()) return;
    if (cache.statusForKey(key).tracked) continue;
    debugPacedDecode?.call(key);
    await _resolve(provider, config, path);
    await SchedulerBinding.instance.endOfFrame;
  }
}

Future<void> _asTheyCome(
  Iterable<(ImageProvider, String)> decodes,
  ImageConfiguration config,
  bool Function() stop,
) {
  var turn = Future<void>.value();
  Future<void> decode(ImageProvider provider, String path) async {
    if (stop()) return;
    final Object key;
    try {
      key = await provider.obtainKey(config);
    } on Object {
      return;
    }
    final status = PaintingBinding.instance.imageCache.statusForKey(key);
    if (status.tracked && !status.pending) return;
    debugPacedDecode?.call(key);
    await _resolve(provider, config, path);
    await SchedulerBinding.instance.endOfFrame;
  }

  return Future.wait([
    for (final (provider, path) in decodes)
      config.bundle!
          .load(path)
          .then(
            (_) => turn = turn.then((_) => decode(provider, path)),
            onError: (Object _) {},
          ),
  ]);
}

Future<void> _resolve(
  ImageProvider provider,
  ImageConfiguration config,
  String path,
) {
  final done = Completer<void>();
  final stream = provider.resolve(config);
  late final ImageStreamListener listener;
  void finish() {
    if (done.isCompleted) return;
    done.complete();
    // The cache keeps the decoded image; this listener is no longer needed.
    scheduleMicrotask(() => stream.removeListener(listener));
  }

  listener = ImageStreamListener(
    (image, _) {
      image.dispose();
      finish();
    },
    onError: (_, _) {
      config.bundle?.evict(path);
      StaleSmell.report();
      finish();
    },
  );
  stream.addListener(listener);
  return done.future;
}
