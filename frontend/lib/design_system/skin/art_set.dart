import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../models/role.dart';
import 'art_resize_stub.dart'
    if (dart.library.js_interop) 'art_resize_web.dart';
import 'card_back.dart';
import 'end_art.dart';
import 'werewolf_portrait.dart';

/// The emblems players are known by at the table, one per seat: the people's
/// ten, then the practice players' (each the thing it is named for: Teapot's
/// is [teapot]), never handed to a person.
enum TokenId {
  crow,
  key,
  moth,
  bell,
  thorn,
  antler,
  hare,
  lantern,
  spindle,
  scythe,
  scarecrow(practice: true),
  teapot(practice: true),
  broom(practice: true),
  kettle(practice: true),
  haystack(practice: true),
  bucket(practice: true),
  candle(practice: true),
  weathervane(practice: true),
  wheelbarrow(practice: true);

  const TokenId({this.practice = false});

  /// A practice player's token (the server hands it out with the name).
  final bool practice;

  /// The tokens people are given.
  static List<TokenId> get people => [
    for (final t in values)
      if (!t.practice) t,
  ];

  /// The token the server names, or null for one this app does not know (a
  /// newer server's): `PlayerToken` then draws a plain disc.
  static TokenId? fromServer(String? name) => values.asNameMap()[name];
}

/// The scene pictures (flat). 04's village and the dawn gallows are not here: they
/// are layered ([LayeredSceneId]).
enum Scene {
  table('table'),
  streetDoor('street_door'),
  sleepingVillage('sleeping_village');

  const Scene(this.fileName);

  final String fileName;

  /// Under the feet of the one before the door, as shares of [streetDoor].
  static const doorstep = Offset(506 / 768, 846 / 1024);
}

/// The dawn's own pieces (`SkyStage`), each at its size in pixels; the rest of
/// its stage is the layered scenes'.
enum DawnPiece {
  /// The sun, rays and all, cut from paper.
  sun('sun_warm', Size(420, 420));

  const DawnPiece(this.file, this.pixels);

  final String file;
  final Size pixels;
}

/// The friends' street (`FriendHouse`): three houses with their windows dark,
/// one wall width, five lit glasses and an ember, any of which lies over any of
/// them. Sizes in pixels.
enum HousePiece {
  low('house_low', Size(380, 347)),
  tall('house_tall', Size(380, 372)),
  broad('house_broad', Size(380, 296)),
  light1('light_1', Size(184, 178)),
  light2('light_2', Size(184, 178)),
  light3('light_3', Size(184, 178)),
  light4('light_4', Size(184, 178)),
  light5('light_5', Size(184, 178)),
  ember('ember', Size(184, 178));

  const HousePiece(this.file, this.pixels);

  final String file;
  final Size pixels;

  /// The houses, in the order a street takes them.
  static const houses = [low, tall, broad];

  /// The lit glasses.
  static const lights = [light1, light2, light3, light4, light5];
}

/// The far street of the sky's stage (`SkyStage`): the hill the friends'
/// houses stand on, and the roofs it is seen over. Two pixels a point there.
enum FarPiece {
  hill('hill', Size(780, 240)),
  roofs('roofs', Size(780, 812));

  const FarPiece(this.file, this.pixels);

  final String file;
  final Size pixels;
}

/// The two header pictures that are drawn in layers, each cut of paper laid
/// on its own (the stage of a turn of the sky draws some of them alone).
enum LayeredSceneId {
  /// 04's village at night: the plate, the moon and the clouds.
  nightVillage,

  /// The dawn gallows: the sky, the sun, the hills, the birds and the roofs.
  dawnGallows,
}

/// One piece of a [LayeredScene], in draw order.
@immutable
sealed class SceneEntry {
  const SceneEntry();
}

/// One cut of paper: a picture with its own alpha, laid where it belongs on
/// the scene's canvas.
@immutable
class SceneLayer extends SceneEntry {
  const SceneLayer(
    this.file, {
    required this.size,
    this.anchor = Offset.zero,
    this.clipTo,
  });

  /// The file's name in the scene's folder, without `.webp`.
  final String file;

  /// The file's size in pixels (checked against the file by the contract
  /// test).
  final Size size;

  /// Where the file's top left sits on the scene's canvas, in canvas pixels.
  /// A layer that slides sideways carries paper beyond the canvas, so its
  /// anchor can be negative.
  final Offset anchor;

  /// The [file] of an earlier layer this one is drawn over only where that
  /// one has paint (a shadow cast on the moon), the two moving apart as
  /// they are given.
  final String? clipTo;
}

/// The sun's path across a scene, in canvas pixels: a quadratic curve, and
/// how far along it (0 to 1, by length) the sun is at the start of the talk
/// and at its end.
@immutable
class SceneArc {
  const SceneArc({
    required this.start,
    required this.control,
    required this.end,
    required this.rise,
    required this.set,
  });

  final Offset start;
  final Offset control;
  final Offset end;

  /// Where the sun stands at 0 of the talk and at 1 of it.
  final double rise;
  final double set;
}

/// A place in the draw order the screen fills itself: the talk's sun and the
/// dotted path it climbs, which the hills hide the ends of.
@immutable
class SceneSlot extends SceneEntry {
  const SceneSlot(this.name, {this.arc, this.sprite});

  final String name;
  final SceneArc? arc;

  /// The picture drawn at the arc's point; its [SceneLayer.anchor] is
  /// where its top left sits from that point.
  final SceneLayer? sprite;
}

/// A picture drawn in layers, bottom to top: the cuts of paper a header is
/// made of, each laid on one canvas. Drawn at rest (no scene), they make the
/// flat picture they were cut from, to within the encoding
/// (`layered_scene_test.dart`).
@immutable
class LayeredScene {
  const LayeredScene({
    required this.folder,
    required this.canvas,
    required this.focus,
    required this.layers,
  });

  /// The scene's folder under `layers/`.
  final String folder;

  /// The size of the picture the layers were cut from, in pixels.
  final Size canvas;

  /// Where in the canvas the box it covers keeps in view (CSS's
  /// `object-position`).
  final Alignment focus;

  /// Bottom to top.
  final List<SceneEntry> layers;

  /// The layers that are files, in draw order (the sun's sprite included).
  Iterable<SceneLayer> get files sync* {
    for (final entry in layers) {
      switch (entry) {
        case SceneLayer():
          yield entry;
        case SceneSlot(:final sprite?):
          yield sprite;
        case SceneSlot():
          break;
      }
    }
  }
}

/// One cut of the candle picture: its file in `candle/`, where its top left
/// lies on the cut's canvas, and its size, in pixels.
@immutable
class CandleCut {
  const CandleCut(this.file, this.at, this.size);

  final String file;
  final Offset at;
  final Size size;
}

/// The clock's candle, cut from the candle picture so the wax can burn down:
/// a plain stick with its drips, and the flame. Positions are in pixels of
/// one canvas.
@immutable
class CandleArt {
  const CandleArt({
    required this.view,
    required this.wax,
    required this.flame,
    required this.wick,
    required this.stickBottom,
    required this.stickTop,
  });

  /// The part of the canvas the candle is drawn in: the wax's width, flame
  /// to foot.
  final Rect view;
  final CandleCut wax;
  final CandleCut flame;

  /// Where the flame's foot rests, on the wick's tip.
  final Offset wick;

  /// The row the stick stands on (its foot, cut square above the picture's
  /// holder) and the row of its top at rest: the stick burns down between
  /// them.
  final double stickBottom;
  final double stickTop;

  /// The width of a candle [height] high.
  double widthFor(double height) => height * view.width / view.height;
}

/// One picture: its asset, its size in pixels, and the point in it that must
/// stay in view when it is cropped (CSS's `object-position`).
///
/// A picture is always drawn through [decodedFor] (the `ArtPicture`
/// primitive does it), which decodes it no larger than it is shown, so a
/// 44-wide thumbnail does not hold a 576-wide portrait in memory. Sizes are
/// rounded up to a few steps (the full width, a half, a quarter), so the
/// pictures precached at start (`precacheArt`) are the ones later drawn.
@immutable
class ArtImage {
  const ArtImage(
    this.path, {
    required this.pixels,
    this.focus = Alignment.center,
  });

  final String path;

  /// The asset's size in pixels (checked against the files by
  /// skin_contract_test.dart).
  final Size pixels;
  final Alignment focus;

  /// The focus that cuts a low [window] of this picture round [middle], a
  /// share of its height; a window that shows its whole height has none.
  Alignment focusRound(double middle, Size window) {
    final seen = pixels.aspectRatio / window.aspectRatio;
    if (!(seen < 1)) return Alignment.center;
    final from = (middle - seen / 2).clamp(0.0, 1 - seen);
    return Alignment(0, 2 * from / (1 - seen) - 1);
  }

  /// How many halvings below the full size a picture may be decoded at.
  static const _steps = 2;

  /// The width, in pixels, to decode this picture at to cover a [box] of
  /// logical pixels at [devicePixelRatio]: the smallest step that is still
  /// sharp, in whole device pixels (so each box of [decodeSteps] gives its
  /// own step at any ratio). An unbounded box gets the full size.
  int decodeWidth(Size box, double devicePixelRatio) {
    final full = pixels.width;
    if (!box.isFinite || box.isEmpty) return full.round();
    final cover = math.max(box.width / full, box.height / pixels.height);
    final needed = (full * cover * devicePixelRatio).round();
    var width = full;
    for (var step = 0; step < _steps && width / 2 >= needed; step++) {
      width /= 2;
    }
    return width.round();
  }

  /// A box of logical pixels for each width [decodeWidth] can give at
  /// [devicePixelRatio]: decoding at each covers every size it is drawn at.
  Iterable<Size> decodeSteps(double devicePixelRatio) sync* {
    var width = pixels.width;
    for (var step = 0; step <= _steps; step++) {
      yield Size(width, pixels.height * width / pixels.width) /
          devicePixelRatio;
      width /= 2;
    }
  }

  /// The image to draw for a [box] of logical pixels at [devicePixelRatio].
  /// The asset bundle comes from the image configuration (the widget tree's
  /// `DefaultAssetBundle`). A skin names exact files and chooses its own
  /// decode widths. Resolving a variant here would put a manifest request
  /// ahead of the opening pictures and repeat that lookup on every screen.
  ImageProvider decodedFor(Size box, double devicePixelRatio) {
    final width = decodeWidth(box, devicePixelRatio);
    return _DecodedOnce(artAsset(path, width), width);
  }

  @override
  bool operator ==(Object other) =>
      other is ArtImage &&
      other.path == path &&
      other.pixels == pixels &&
      other.focus == focus;

  @override
  int get hashCode => Object.hash(path, pixels, focus);
}

/// [ResizeImage] asks for a picture's own size before it says the [width]; the
/// web's engine decodes the whole picture to answer, throws that away and
/// decodes it again (`instantiateImageCodecWithSize`). Our widths are known,
/// so the file is opened with the width at once.
class _DecodedOnce extends ResizeImage {
  const _DecodedOnce(super.imageProvider, int width)
    : super(width: width, allowUpscaling: false);

  /// [ResizeImage] drops the error of an asset list that cannot be read: its
  /// key never comes, and whoever waits for it waits for ever. Here it fails.
  @override
  Future<ResizeImageKey> obtainKey(ImageConfiguration configuration) =>
      imageProvider
          .obtainKey(configuration)
          .then((_) => super.obtainKey(configuration));

  @override
  ImageStreamCompleter loadImage(
    ResizeImageKey key,
    ImageDecoderCallback decode,
  ) => super.loadImage(
    key,
    (buffer, {getTargetSize}) => ui.instantiateImageCodecFromBuffer(
      buffer,
      targetWidth: width,
      allowUpscaling: false,
    ),
  );
}

/// All the pictures of a skin, in one folder laid out as
/// `roles/<role>.webp`, `tokens/<token>.webp`, `scenes/<scene>.webp` and
/// `layers/<scene>/<layer>.webp`.
@immutable
class ArtSet {
  const ArtSet({
    required this.folder,
    required this.rolePixels,
    required this.facePixels,
    required this.tokenPixels,
    required this.scenePixels,
    required this.cardBackPixels,
    required this.layered,
    required this.candleCut,
    required this.portraitFocus,
    this.sceneFocus = const {},
  });

  final String folder;

  /// Files of the skin's folder no screen draws any more, kept because a phone
  /// that still runs an older build asks for them: the web app's service
  /// worker drops a file the new build does not list the moment the new build
  /// arrives, while a tab or installed app left open keeps running the old
  /// code, which asks the server for it and is answered with the app's page
  /// (a Werewolf with no picture, 23 November 2026). Each is a copy of the
  /// file that replaced it; one is dropped only once no phone runs a build
  /// that draws it. Never drawn by this build (`skin_contract_test.dart`).
  static const retired = {'roles/werewolf.webp': 'roles/werewolf_lunge.webp'};

  /// Files of the skin's folder no screen draws any more and nothing
  /// replaces, held in the bundle for the same reason as [retired] (the
  /// night's whole candle picture, gone 28 November 2026, and its holder,
  /// gone from the clock's candle 29 November 2026): each leaves with a dated line under
  /// "removedOnPurpose" in `tool/release_assets.json` once no phone runs a
  /// build that draws it.
  static const held = {'candle/holder.webp', 'scenes/candle.webp'};

  /// Every role portrait's size in pixels.
  final Size rolePixels;

  /// Every night role's face's size in pixels (`faces/<role>.webp`: a square
  /// cut of its portrait around the face, for the talk's night order).
  final Size facePixels;

  /// Every token's size in pixels.
  final Size tokenPixels;

  /// Each scene's size in pixels.
  final Map<Scene, Size> scenePixels;

  /// Every card back's size in pixels (`scenes/card_back_<name>.webp`).
  final Size cardBackPixels;

  /// The layered scenes, in `layers/<folder>/<file>.webp`.
  final Map<LayeredSceneId, LayeredScene> layered;

  /// The clock's candle, in `candle/<file>.webp`.
  final CandleArt candleCut;

  /// Where a role portrait's face is, wherever it is cropped.
  final Alignment portraitFocus;

  final Map<Scene, Alignment> sceneFocus;

  /// [role]'s portrait. The Werewolf has three ([WerewolfPortrait]); [wolf]
  /// says which. Screens never pass it: they draw `context.roleArt(role)`.
  ArtImage role(
    RoleId role, {
    WerewolfPortrait wolf = WerewolfPortrait.fallback,
  }) => ArtImage(
    role == RoleId.werewolf
        ? '$folder/roles/werewolf_${wolf.fileName}.webp'
        : '$folder/roles/${role.name}.webp',
    pixels: rolePixels,
    focus: portraitFocus,
  );

  /// The face of night role [role] (one of [nightOrder]), the Werewolf's from
  /// portrait [wolf]. Screens draw `context.roleFace(role)`.
  ArtImage face(
    RoleId role, {
    WerewolfPortrait wolf = WerewolfPortrait.fallback,
  }) => ArtImage(
    role == RoleId.werewolf
        ? '$folder/faces/werewolf_${wolf.fileName}.webp'
        : '$folder/faces/${role.name}.webp',
    pixels: facePixels,
  );

  ArtImage token(TokenId token) =>
      ArtImage('$folder/tokens/${token.name}.webp', pixels: tokenPixels);

  /// Every emblem somebody at a table can have: the people's, and with
  /// [practice] the practice players' too.
  List<ArtImage> emblems({required bool practice}) => [
    for (final id in practice ? TokenId.values : TokenId.people) token(id),
  ];

  ArtImage scene(Scene scene) => ArtImage(
    '$folder/scenes/${scene.fileName}.webp',
    pixels: scenePixels[scene]!,
    focus: sceneFocus[scene] ?? Alignment.center,
  );

  /// The picture of card back [back]. Screens never call this: a card back
  /// is drawn from `context.cardBack`, the game's one back (`CardBackScope`).
  ArtImage cardBack(CardBack back) => ArtImage(
    '$folder/scenes/card_back_${back.fileName}.webp',
    pixels: cardBackPixels,
  );

  /// The layered scene [id].
  LayeredScene layeredScene(LayeredSceneId id) => layered[id]!;

  /// One layer's picture, at its own size in pixels.
  ArtImage layer(LayeredSceneId id, SceneLayer layer) => ArtImage(
    '$folder/layers/${layered[id]!.folder}/${layer.file}.webp',
    pixels: layer.size,
  );

  /// One cut of the candle, at its own size in pixels.
  ArtImage candleSprite(CandleCut cut) =>
      ArtImage('$folder/candle/${cut.file}.webp', pixels: cut.size);

  /// The end board's ornaments (`end/`).
  EndArt get end => EndArt(folder);

  /// A piece of the dawn's stage (`dawn/`).
  ArtImage dawn(DawnPiece piece) =>
      ArtImage('$folder/dawn/${piece.file}.webp', pixels: piece.pixels);

  /// A piece of the friends' street (`village/`).
  ArtImage house(HousePiece piece) =>
      ArtImage('$folder/village/${piece.file}.webp', pixels: piece.pixels);

  /// A piece of the far street (`village/`).
  ArtImage far(FarPiece piece) =>
      ArtImage('$folder/village/${piece.file}.webp', pixels: piece.pixels);

  /// [token]'s emblem alone, one dark shape: the sign in a friend's window.
  ArtImage sign(TokenId token) => ArtImage(
    '$folder/village/sign_${token.name}.webp',
    pixels: const Size.square(128),
  );

  /// Every sign there is, to decode ahead: a friend's own is the server's.
  List<ArtImage> get signs => [for (final token in TokenId.values) sign(token)];

  ArtImage get table => scene(Scene.table);
  ArtImage get streetDoor => scene(Scene.streetDoor);
  ArtImage get sleepingVillage => scene(Scene.sleepingVillage);
}
