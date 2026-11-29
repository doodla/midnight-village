import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/update/stale_smell.dart';

import '../faces/held_face.dart';
import '../load_once_bundle.dart';
import '../models/role.dart';
import '../skin/art_set.dart';
import '../skin/card_back.dart';
import '../skin/end_art.dart';
import '../skin/skin.dart';
import '../skin/werewolf_portrait.dart';
import 'deck_pile.dart';
import 'face_down_card.dart';
import 'role_card.dart';

/// The pictures a secret can show, at the sizes it shows them: every role's
/// portrait at every size a role is drawn ([_roleArt]), and the card back in
/// use ([back]: at start, before any game, the fallback) at every face-down
/// size. Only the back in use: the other four are fetched by no one.
/// Decoding all of them before any is shown means the first hold never
/// shows an empty face, the talk's deck (08) arrives with every portrait,
/// and revealing a role fetches nothing: no request for one role's picture
/// crosses the table's Wi-Fi at the moment a player looks at their card.
List<(ArtImage, Size)> secretArt(
  Skin skin, {
  CardBack back = CardBack.fallback,
  WerewolfPortrait wolf = WerewolfPortrait.fallback,
}) => [
  for (final role in RoleId.values) ..._roleArt(skin, role, wolf),
  for (final size in FaceDownSize.values) (skin.art.cardBack(back), size.mock),
  // A face that saw no card (the moon over the sleeping village).
  (skin.art.sleepingVillage, HeldFace.portraitBox),
];

/// [role]'s portrait at every size it is drawn before the end: in a held
/// face's portrait slot (`HeldFace`), in every thumbnail (the deck strips)
/// and in each window a pile of the talk's deck may be given
/// (`DeckPile.portraitWidths`: the square picks its size from the room left,
/// so every one it can pick is decoded).
List<(ArtImage, Size)> _roleArt(Skin skin, RoleId role, WerewolfPortrait wolf) {
  final art = skin.art.role(role, wolf: wolf);
  return [
    (art, HeldFace.portraitBox),
    for (final size in RoleCardSize.values)
      if (size.thumbnail case final thumbnail?) (art, thumbnail),
    for (final width in DeckPile.portraitWidths(skin.parts))
      (art, DeckPile.window(width)),
  ];
}

/// Every sigil a player can be given, and the wax seal yours is pressed in
/// (`YouSeal`), at every step they can be decoded at
/// (`ArtImage.decodeSteps`): the table's rows (02), the talk's tags (08) and
/// the vote's slips (09) draw a sigil at sizes of their own, and a player
/// who joins is drawn on the frame the join arrives, so every sigil is
/// decoded at start, not when its player sits down. All are small.
List<(ArtImage, Size)> sigilArt(Skin skin, double devicePixelRatio) => [
  for (final image in [
    for (final token in TokenId.values) skin.art.token(token),
    skin.art.end.piece(EndPiece.seal),
  ])
    for (final box in image.decodeSteps(devicePixelRatio)) (image, box),
];

/// The picture the app opens on: 01's village (`TopArtLayout.fill`), which
/// the opening wait shows too. Its bytes are read before [secretArt]'s
/// (`SkinLoader`), so it is not queued behind the secrets' pictures on a slow
/// line; it is not decoded here: 01 decodes it at the size it draws, from
/// those same bytes (`LoadOnceBundle`). Decoded here at full size, it was a
/// second, larger copy that no screen drew.
List<ArtImage> openingArt(Skin skin) => [skin.art.streetDoor];

/// The Werewolf portrait [wolf] at every size a role is drawn, for the game
/// that is about to show it (the one in use, not the other two).
List<(ArtImage, Size)> werewolfArt(Skin skin, WerewolfPortrait wolf) =>
    _roleArt(skin, RoleId.werewolf, wolf);

/// Decodes [werewolfArt] for the game about to show it.
Future<void> precacheWerewolf(BuildContext context, WerewolfPortrait wolf) =>
    _warmArt(context, werewolfArt(context.skin, wolf));

/// Decodes card back [back] at every face-down size, for the game that is
/// about to show it: the one back in use, not the other four. Not awaited by
/// anyone; a card back never waits for it (an undecoded one draws a frame
/// late from the bundle).
Future<void> precacheCardBack(BuildContext context, CardBack back) {
  final art = context.skin.art.cardBack(back);
  return _warmArt(context, [
    for (final size in FaceDownSize.values) (art, size.mock),
    // Every step a back can be decoded at (`ArtImage.decodeWidth`): a card
    // drawn at a size no mock has (the board's, a phone's) still has its
    // picture on its first frame.
    for (final box in art.decodeSteps(MediaQuery.devicePixelRatioOf(context)))
      (art, box),
  ]);
}

/// [uses] through [precacheArt] at this screen's pixel ratio, from the
/// bundle the tree draws from.
Future<void> _warmArt(BuildContext context, Iterable<(ArtImage, Size)> uses) =>
    precacheArt(
      uses,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      bundle: DefaultAssetBundle.of(context),
    );

/// Decodes each picture in [uses] at the size `ArtPicture` will draw it, into
/// the image cache, and completes when all are in (or failed: a missing
/// picture costs that picture, not the app). [bundle] must be the one the
/// widget tree draws from (`DefaultAssetBundle`): a decoded picture is kept
/// under its bundle, so one decoded from another bundle is not found when it
/// is drawn. The app's is [appAssets], the default. A picture that does not
/// decode (the bytes were not a picture: a Wi-Fi sign-in page) is evicted
/// from the bundle, so the next draw reads it again.
Future<void> precacheArt(
  Iterable<(ArtImage, Size)> uses, {
  required double devicePixelRatio,
  AssetBundle? bundle,
}) {
  final configuration = ImageConfiguration(
    bundle: bundle ?? appAssets,
    devicePixelRatio: devicePixelRatio,
  );
  // Sizes that round to the same step are one decode (`decodeWidth`).
  final decodes = {
    for (final (image, box) in uses)
      image.decodedFor(box, devicePixelRatio): image.path,
  };
  return Future.wait([
    for (final MapEntry(key: provider, value: path) in decodes.entries)
      _resolve(provider, configuration, path),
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
