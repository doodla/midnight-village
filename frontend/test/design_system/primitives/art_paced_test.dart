// Art decoded ahead (`precacheArt(paced: true)`, `ArtAhead`) costs the
// screen up now no frame: it waits for the pictures that screen is decoding,
// then decodes one picture a frame.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/art_precache.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';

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
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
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
}
