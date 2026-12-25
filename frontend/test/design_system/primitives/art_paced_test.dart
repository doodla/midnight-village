// Art decoded ahead (`precacheArt(paced: true)`, `ArtAhead`) costs the
// screen up now no frame: it waits for the pictures that screen is decoding,
// then decodes one picture a frame. Those read `together` are decoded one a
// frame too, in the order their files come.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/load_once_bundle.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/art_precache.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';

import '../../helpers/real_wait.dart';

/// The app's bundle, noting each picture read, in the frame it was read in;
/// a read of [held] waits until the test lets it go.
class _Held extends AssetBundle {
  final asked = <(String, int)>[];
  var frame = 0;
  String? held;
  final _release = Completer<void>();

  void release() => _release.complete();

  @override
  Future<ByteData> load(String key) async {
    await _note(key);
    return rootBundle.load(key);
  }

  @override
  Future<ui.ImmutableBuffer> loadBuffer(String key) async {
    await _note(key);
    return rootBundle.loadBuffer(key);
  }

  Future<void> _note(String key) async {
    if (key.contains('/skins/')) asked.add((key, frame));
    if (key == held) await _release.future;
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

/// A file comes when the test completes it in [come].
class _Later extends CachingAssetBundle {
  final asked = <String>[];
  final come = <String, Completer<ByteData>>{};

  @override
  Future<ByteData> load(String key) {
    if (!key.contains('/skins/')) return rootBundle.load(key);
    asked.add(key);
    return come.putIfAbsent(key, Completer.new).future;
  }

  /// The app's asset list cannot be read, the first time.
  bool listLost = false;

  @override
  Future<T> loadStructuredBinaryData<T>(
    String key,
    FutureOr<T> Function(ByteData data) parser,
  ) {
    if (!listLost) return super.loadStructuredBinaryData(key, parser);
    listLost = false;
    return Future.error(FlutterError('lost: $key'));
  }
}

void main() {
  testWidgets('a paced run waits for the picture the screen is decoding, '
      'then decodes the rest one a frame', (tester) async {
    final art = SkinId.fallback.skin.art;
    final [screens, first, second] = [
      for (final role in [RoleId.seer, RoleId.robber, RoleId.villager])
        art.role(role),
    ];
    const box = Size(144, 108);
    final bundle = _Held()..held = screens.path;
    final config = ImageConfiguration(bundle: bundle, devicePixelRatio: 1);
    imageCache
      ..clear()
      ..clearLiveImages();
    await tester.pumpWidget(const SizedBox());

    final stream = screens.decodedFor(box, 1).resolve(config);
    final listener = ImageStreamListener((image, _) => image.dispose());
    stream.addListener(listener);
    addTearDown(() => stream.removeListener(listener));
    var done = false;
    await tester.runAsync(() async {
      precacheArt(
        [(first, box), (screens, box), (second, box)],
        devicePixelRatio: 1,
        bundle: bundle,
        paced: true,
      ).whenComplete(() => done = true).ignore();
    });
    Future<void> frame() async {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      bundle.frame++;
    }

    for (var i = 0; i < 5; i++) {
      await frame();
    }
    expect(
      [for (final (path, _) in bundle.asked) path],
      [screens.path],
      reason: 'a picture was decoded beside the one the screen is decoding',
    );

    bundle.release();
    for (var i = 0; i < 100 && !done; i++) {
      await frame();
    }
    expect(done, isTrue);
    final [_, (one, oneAt), (two, twoAt)] = bundle.asked;
    expect([one, two], [first.path, second.path]);
    expect(twoAt, greaterThan(oneAt), reason: 'two decodes in one frame');
  });

  testWidgets('files asked for at once are decoded in the order they come, '
      'one a frame, each read once', (tester) async {
    const box = Size.square(26);
    final art = SkinId.fallback.skin.art;
    final emblems = [for (final token in TokenId.people) art.token(token)];
    final files = _Later();
    final bundle = LoadOnceBundle(files);
    final config = ImageConfiguration(bundle: bundle, devicePixelRatio: 3);
    imageCache
      ..clear()
      ..clearLiveImages();
    await tester.pumpWidget(const SizedBox());

    var frame = 0;
    final decoded = <(Object, int)>[];
    debugPacedDecode = (key) => decoded.add((key, frame));
    addTearDown(() => debugPacedDecode = null);
    var done = false;
    precacheArt(
      [for (final emblem in emblems) (emblem, box)],
      devicePixelRatio: 3,
      bundle: bundle,
      paced: true,
      together: true,
    ).whenComplete(() => done = true).ignore();
    expect(files.asked, [for (final emblem in emblems) emblem.path]);
    expect(imageCache.pendingImageCount, 0);

    for (final emblem in emblems.reversed) {
      final bytes = await tester.runAsync(() => rootBundle.load(emblem.path));
      files.come[emblem.path]!.complete(bytes);
    }
    await untilReal(tester, () {
      frame++;
      return done;
    }, what: 'every file to be decoded');
    expect(
      [for (final (key, _) in decoded) key],
      [
        for (final emblem in emblems.reversed)
          await emblem.decodedFor(box, 3).obtainKey(config),
      ],
    );
    final frames = {for (final (_, frame) in decoded) frame};
    expect(frames, hasLength(emblems.length), reason: 'two in one frame');
    expect(files.asked, hasLength(emblems.length));
  });

  testWidgets('files asked for at once: an asset list that cannot be read '
      'costs one picture, not those after it', (tester) async {
    final art = SkinId.fallback.skin.art;
    final emblems = [for (final token in TokenId.people) art.token(token)];
    final files = _Later()..listLost = true;
    imageCache
      ..clear()
      ..clearLiveImages();
    await tester.pumpWidget(const SizedBox());

    var decoded = 0;
    debugPacedDecode = (_) => decoded++;
    addTearDown(() => debugPacedDecode = null);
    var done = false;
    precacheArt(
      [for (final emblem in emblems) (emblem, const Size.square(26))],
      devicePixelRatio: 3,
      bundle: LoadOnceBundle(files),
      paced: true,
      together: true,
    ).whenComplete(() => done = true).ignore();
    for (final emblem in emblems) {
      final bytes = await tester.runAsync(() => rootBundle.load(emblem.path));
      files.come[emblem.path]!.complete(bytes);
    }
    await untilReal(tester, () => done, what: 'the run to end');
    expect(decoded, emblems.length - 1);
  });
}
