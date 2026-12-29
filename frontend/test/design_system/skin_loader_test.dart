import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/load_once_bundle.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/art_precache.dart';
import 'package:midnight_village/design_system/primitives/sliced_art.dart';
import 'package:midnight_village/design_system/skin/card_back.dart';
import 'package:midnight_village/design_system/skin/end_art.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin_loader.dart';

/// The app's bundle, noting every read; a read of a path in [held] waits
/// until the test lets it go.
class _Bundle extends AssetBundle {
  final asked = <String>[];
  final held = <String, Completer<void>>{};

  /// The pictures read (not the bundle's own manifest).
  List<String> get art => [
    for (final key in asked)
      if (key.contains('/skins/')) key,
  ];

  Future<void> _wait(String key) => held[key]?.future ?? Future.value();

  @override
  Future<ByteData> load(String key) async {
    asked.add(key);
    await _wait(key);
    return rootBundle.load(key);
  }

  @override
  Future<ui.ImmutableBuffer> loadBuffer(String key) async {
    asked.add(key);
    await _wait(key);
    return rootBundle.loadBuffer(key);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) =>
      rootBundle.loadString(key, cache: cache);

  @override
  Future<T> loadStructuredData<T>(
    String key,
    Future<T> Function(String value) parser,
  ) {
    asked.add(key);
    return rootBundle.loadStructuredData(key, parser);
  }
}

class _DelayedFirst extends _Bundle {
  final first = Completer<ByteData>();

  @override
  Future<ByteData> load(String key) {
    if (asked.isNotEmpty) return super.load(key);
    asked.add(key);
    return first.future;
  }
}

/// A bundle whose first read of each path fails.
class _Flaky extends AssetBundle {
  final asked = <String>[];

  @override
  Future<ByteData> load(String key) async {
    asked.add(key);
    if (asked.where((k) => k == key).length == 1) throw Exception('lost');
    return rootBundle.load(key);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) =>
      rootBundle.loadString(key, cache: cache);

  @override
  Future<T> loadStructuredData<T>(
    String key,
    Future<T> Function(String value) parser,
  ) => rootBundle.loadStructuredData(key, parser);
}

Future<Size?> _sliceSize(ImageStream stream) {
  final done = Completer<Size?>();
  final listener = ImageStreamListener((info, _) {
    final image = info.image;
    done.complete(
      Size(image.width.toDouble(), image.height.toDouble()) / info.scale,
    );
    info.dispose();
  }, onError: (_, _) => done.complete(null));
  stream.addListener(listener);
  return done.future.whenComplete(() => stream.removeListener(listener));
}

void main() {
  final skin = SkinId.fallback.skin;
  final door = skin.art.streetDoor.path;

  test('each skin names its exact file at every pixel ratio', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    for (final id in SkinId.values) {
      final folder = '${id.skin.art.folder}/';
      final files = manifest.listAssets().where((p) => p.startsWith(folder));
      expect(files, isNotEmpty);
      for (final file in files) {
        final variants = manifest.getAssetVariants(file)!;
        expect(variants, hasLength(1), reason: file);
        expect(variants.single.key, file);
        expect(variants.single.targetDevicePixelRatio ?? 1, 1, reason: file);
      }
    }
  });

  test('the app opens on its village first: no secret\'s picture is asked '
      'for until it is in, then every one is, with the card back in use '
      '(and no other back)', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final bundle = _Bundle();
    final doorIn = Completer<void>();
    bundle.held[door] = doorIn;

    const back = CardBack.quilt;
    final prepared = SkinLoader(
      bundle: bundle,
      devicePixelRatio: () => 3,
    ).prepare(skin, back: back);
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(bundle.art, [door]);

    doorIn.complete();
    await prepared.timeout(const Duration(seconds: 20));

    expect(bundle.art.first, door);
    expect(
      bundle.asked.where((p) => p.contains('/roles/')).toSet(),
      hasLength(RoleId.values.length),
      reason: 'every secret is still decoded at start',
    );
    // The back the last game used (here the quilt), after the village; the
    // other four are read only when a game names them.
    final backs = [for (final b in CardBack.values) skin.art.cardBack(b).path];
    expect(bundle.art.where(backs.contains).toSet(), {
      skin.art.cardBack(back).path,
    });
  });

  test('the whole start reads only the pictures, once each, without '
      'waiting for the asset manifest', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final inner = _Bundle();
    await SkinLoader(
      bundle: LoadOnceBundle(inner),
      devicePixelRatio: () => 3,
    ).prepare(skin, back: CardBack.eye).timeout(const Duration(seconds: 20));

    expect(inner.art, isNotEmpty);
    expect(inner.asked, inner.art);
    expect(inner.art.toSet(), hasLength(inner.art.length));
    expect(inner.art.first, door);
  });

  test(
    '01\'s picture is read first but not decoded by the start: 01 decodes '
    'it at the size it draws (no full-size copy that nothing draws)',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      final bundle = LoadOnceBundle(_Bundle());
      await SkinLoader(
        bundle: bundle,
        devicePixelRatio: () => 3,
      ).prepare(skin).timeout(const Duration(seconds: 20));

      final full = await skin.art.streetDoor
          .decodedFor(Size.infinite, 3)
          .obtainKey(ImageConfiguration(bundle: bundle, devicePixelRatio: 3));
      expect(PaintingBinding.instance.imageCache.containsKey(full), isFalse);
    },
  );

  test('each picture is read once, whatever sizes it is decoded at', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final inner = _Bundle();
    final once = LoadOnceBundle(inner);
    final portrait = skin.art.role(RoleId.seer).path;

    final reads = await Future.wait([
      once.loadBuffer(portrait),
      once.loadBuffer(portrait),
      once
          .load(portrait)
          .then(
            (b) => ui.ImmutableBuffer.fromUint8List(b.buffer.asUint8List()),
          ),
    ]);

    expect(inner.asked, [portrait]);
    expect(reads.map((b) => b.length).toSet(), hasLength(1));
    expect(reads.first.length, greaterThan(0));
    for (final b in reads) {
      b.dispose();
    }
  });

  test('a read that failed is asked again', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final inner = _Flaky();
    final once = LoadOnceBundle(inner);
    final portrait = skin.art.role(RoleId.seer).path;

    await expectLater(once.load(portrait), throwsException);
    final bytes = await once.load(portrait);

    expect(bytes.lengthInBytes, greaterThan(0));
    expect(inner.asked, [portrait, portrait]);
  });

  test('a late failure cannot discard the replacement secret bytes', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final inner = _Bundle();
    final once = LoadOnceBundle(inner);
    final portrait = skin.art.role(RoleId.seer).path;
    final pending = Completer<void>();
    inner.held[portrait] = pending;
    final first = expectLater(once.load(portrait), throwsStateError);
    once.evict(portrait);
    inner.held.remove(portrait);
    final replacement = await once.load(portrait);
    pending.completeError(StateError('lost the first read'));
    await first;
    expect(await once.load(portrait), same(replacement));
    expect(inner.asked, [portrait, portrait]);
  });

  for (final failure in ['read', 'decode']) {
    test('late $failure failure during precache keeps the replacement for '
        'another portrait size', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final inner = _DelayedFirst();
      final once = LoadOnceBundle(inner);
      final portrait = skin.art.role(RoleId.seer);
      Future<void> warm(Size box) =>
          precacheArt([(portrait, box)], devicePixelRatio: 1, bundle: once);

      final old = warm(Size.infinite);
      expect(inner.asked, [portrait.path]);
      once.evict(portrait.path);
      final replacement = await once.load(portrait.path);
      // A second listener may join the old stream after the replacement.
      final joined = warm(Size.infinite);
      if (failure == 'read') {
        inner.first.completeError(StateError('lost the first read'));
      } else {
        inner.first.complete(ByteData(8));
      }
      await Future.wait([old, joined]);
      await warm(const Size.square(24));
      expect(await once.load(portrait.path), same(replacement));
      expect(inner.asked, [portrait.path, portrait.path]);
    });

    test(
      'a late slice $failure error cannot evict a new pending slice',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final inner = _DelayedFirst();
        final once = LoadOnceBundle(inner);
        final config = ImageConfiguration(bundle: once);
        final provider = SlicedArt.imageOf(skin, SliceArt.roof);
        final key = await provider.obtainKey(config);
        final path = skin.art.end.piece(EndPiece.roof).path;
        final cache = PaintingBinding.instance.imageCache;
        final old = _sliceSize(provider.resolve(config));
        expect(cache.evict(key), isTrue);
        once.evict(path);
        final held = inner.held[path] = Completer<void>();
        final fresh = _sliceSize(provider.resolve(config));
        if (failure == 'read') {
          inner.first.completeError(FlutterError('lost read'));
        } else {
          inner.first.complete(ByteData(8));
        }
        expect(await old, isNull);
        expect(cache.statusForKey(key).pending, isTrue);
        held.complete();
        expect(await fresh, SliceArt.roof.natural);
        await once.load(path);
        expect(inner.asked, [path, path]);
      },
    );
  }

  for (final pressure in [false, true]) {
    final when = pressure ? 'under memory pressure' : 'without a cache clear';
    test('a corrupt slice can be read and decoded again $when', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final inner = _SignInPage();
      final config = ImageConfiguration(bundle: LoadOnceBundle(inner));
      final provider = SlicedArt.imageOf(skin, SliceArt.roof);
      final key = await provider.obtainKey(config);
      final cache = PaintingBinding.instance.imageCache;
      final stream = provider.resolve(config);
      // The old widget can still be listening when its retry starts.
      final held = ImageStreamListener((image, _) => image.dispose());
      stream.addListener(held);
      addTearDown(() => stream.removeListener(held));
      final old = _sliceSize(stream);
      if (pressure) cache.clear();
      expect(await old, isNull);
      expect(cache.statusForKey(key).tracked, isFalse);
      inner.signedIn = true;
      expect(await _sliceSize(provider.resolve(config)), SliceArt.roof.natural);
      expect(inner.asked, hasLength(2));
    });
  }

  test('precached with no bundle named, a picture is decoded under the '
      "app's bundle, the one the screens draw from", () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final [door] = openingArt(skin);
    final box = HeldFace.portraitBox;
    final drawn = door.decodedFor(box, 3);

    await precacheArt([(door, box)], devicePixelRatio: 3);

    final key = await drawn.obtainKey(
      const ImageConfiguration(
        bundle: null,
        devicePixelRatio: 3,
      ).copyWith(bundle: appAssets),
    );
    expect(PaintingBinding.instance.imageCache.containsKey(key), isTrue);
  });

  test('bytes that do not decode (a Wi-Fi sign-in page answered for the '
      'picture) are not kept: the next read asks again', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final inner = _SignInPage();
    final once = _Once(inner);
    final door = skin.art.streetDoor;

    await precacheArt(
      [(door, Size.infinite)],
      devicePixelRatio: 1,
      bundle: once,
    );
    expect(inner.asked, [door.path]);
    expect(once.evicted, [door.path]);

    // The network is back: the picture is read again, and decodes.
    inner.signedIn = true;
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await precacheArt(
      [(door, Size.infinite)],
      devicePixelRatio: 1,
      bundle: once,
    );
    expect(inner.asked, [door.path, door.path]);
  });
}

/// The app's bundle, noting what is evicted from it.
class _Once extends LoadOnceBundle {
  _Once(super.inner);

  final evicted = <String>[];

  @override
  void evict(String key) {
    evicted.add(key);
    super.evict(key);
  }
}

/// A bundle that answers every read with a web page until [signedIn].
class _SignInPage extends AssetBundle {
  final asked = <String>[];
  var signedIn = false;

  @override
  Future<ByteData> load(String key) async {
    asked.add(key);
    if (signedIn) return rootBundle.load(key);
    final page = Uint8List.fromList(
      '<html>Sign in to the Wi-Fi</html>'.codeUnits,
    );
    return ByteData.sublistView(page);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) =>
      rootBundle.loadString(key, cache: cache);

  @override
  Future<T> loadStructuredData<T>(
    String key,
    Future<T> Function(String value) parser,
  ) => rootBundle.loadStructuredData(key, parser);

  // The asset manifest is the app's own (only pictures are answered badly).
  @override
  Future<T> loadStructuredBinaryData<T>(
    String key,
    FutureOr<T> Function(ByteData data) parser,
  ) => rootBundle.loadStructuredBinaryData(key, parser);
}
