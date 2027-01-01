import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/update/stale_smell.dart';

import '../faces/held_face.dart';
import '../faces/role_steps_plan.dart';
import '../layout/space.dart';
import '../load_once_bundle.dart';
import '../models/role.dart';
import '../skin/art_resize_stub.dart'
    if (dart.library.js_interop) '../skin/art_resize_web.dart';
import '../skin/art_set.dart';
import '../skin/card_back.dart';
import '../skin/card_back_scope.dart';
import '../skin/end_art.dart';
import '../skin/skin.dart';
import '../skin/werewolf_portrait.dart';
import 'death_mark.dart';
import 'deck_pile.dart';
import 'face_down_card.dart';
import 'foot_row.dart';
import 'role_card.dart';

/// What the start decodes: the settings' cog, which stands on every screen,
/// and the pictures a secret can show, at the sizes it shows them: every role's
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
  // Stands on every screen, so it pops in on none: the settings' cog, at the
  // size its opener draws it.
  (skin.art.cog, const Size.square(Sizes.finger - 2 * FootRow.clear)),
];

/// A returning player can land on their card while 01's picture is still
/// pending or after a failed warm-up. As soon as the table names the game,
/// start every missing secret file, using this game's back and Werewolf.
/// Keep retries independent of what is shown until the player leaves.
VoidCallback? warmGameArt(
  Skin skin, {
  required AssetBundle bundle,
  required double devicePixelRatio,
  required CardBack back,
  required WerewolfPortrait wolf,
}) {
  if (bundle is! LoadOnceBundle) return null;
  final uses = secretArt(skin, back: back, wolf: wolf);
  final config = ImageConfiguration(
    bundle: bundle,
    devicePixelRatio: devicePixelRatio,
  );
  return bundle.warmTogether(uses.map((use) => use.$1.path), (path) async {
    final sizes = uses.where((use) => use.$1.path == path);
    final decoded = await Future.wait([
      for (final (provider, _) in _decodes(sizes, devicePixelRatio))
        _resolve(provider, config),
    ]);
    return decoded.contains(true);
  });
}

/// Keep the same requests protected while a leaving screen is still
/// mounted. The table may already name another game (or none), but the
/// pictures on this screen can still retry until the change settles.
class GameArtScope extends StatefulWidget {
  const GameArtScope({super.key, required this.child});

  final Widget child;

  @override
  State<GameArtScope> createState() => _GameArtScopeState();
}

class _GameArtScopeState extends State<GameArtScope> {
  VoidCallback? _release;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final old = _release;
    final bundle = DefaultAssetBundle.of(context);
    _release = bundle is LoadOnceBundle
        ? warmGameArt(
            context.skin,
            bundle: bundle,
            devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
            back: CardBackScope.of(context),
            wolf: WerewolfPortraitScope.of(context),
          )
        : null;
    old?.call();
  }

  @override
  void dispose() {
    _release?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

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
/// and a frame has passed since. That keeps the last step of each decode
/// in its own frame even when the web worker is unavailable. A picture the
/// cache holds costs nothing. Stop after [stop] says so.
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
  final decodes = _decodes(uses, devicePixelRatio);
  if (paced) {
    final run = together ? _asTheyCome : _oneByOne;
    return run(decodes, configuration, stop ?? () => false);
  }
  final from = configuration.bundle;
  return Future.wait([
    for (final (provider, path) in decodes)
      if (from is LoadOnceBundle)
        from.precache(path, () => _resolve(provider, configuration))
      else
        _resolve(provider, configuration),
  ]);
}

List<(ImageProvider, String)> _decodes(
  Iterable<(ArtImage, Size)> uses,
  double devicePixelRatio,
) {
  // Several boxes may decode to the same width. Share one provider,
  // listener and completion per cache key even when warming all at once.
  final seen = <(String, int)>{};
  return [
    for (final (image, box) in uses)
      if (seen.add((image.path, image.decodeWidth(box, devicePixelRatio))))
        (image.decodedFor(box, devicePixelRatio), image.path),
  ];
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
  final later = <(ImageProvider, Object)>[];
  for (final (provider, _) in decodes) {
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
      await _resolve(provider, config);
    } else if (!status.tracked) {
      later.add((provider, key));
    }
  }
  for (final (provider, key) in later) {
    if (stop()) return;
    if (cache.statusForKey(key).tracked) continue;
    debugPacedDecode?.call(key);
    await _resolve(provider, config);
    await yieldForArt();
  }
}

Future<void> _asTheyCome(
  Iterable<(ImageProvider, String)> decodes,
  ImageConfiguration config,
  bool Function() stop,
) {
  var turn = Future<void>.value();
  Future<void> decode(ImageProvider provider) async {
    if (stop()) return;
    final key = await provider.obtainKey(config);
    final status = PaintingBinding.instance.imageCache.statusForKey(key);
    if (status.tracked && !status.pending) return;
    debugPacedDecode?.call(key);
    await _resolve(provider, config);
    await yieldForArt();
  }

  return Future.wait([
    for (final (provider, path) in decodes)
      config.bundle!
          .load(path)
          .then(
            (_) => turn = turn.then((_) => decode(provider)),
            onError: (Object _) {},
          ),
  ]);
}

Future<bool> _resolve(ImageProvider provider, ImageConfiguration config) {
  final done = Completer<bool>();
  final stream = provider.resolve(config);
  late final ImageStreamListener listener;
  void finish(bool success) {
    if (done.isCompleted) return;
    done.complete(success);
    // The cache keeps the decoded image; this listener is no longer needed.
    scheduleMicrotask(() => stream.removeListener(listener));
  }

  listener = ImageStreamListener(
    (image, _) {
      image.dispose();
      finish(true);
    },
    onError: (_, _) {
      StaleSmell.report();
      finish(false);
    },
  );
  stream.addListener(listener);
  return done.future;
}
