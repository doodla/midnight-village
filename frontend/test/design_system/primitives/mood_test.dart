import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/load_once_bundle.dart';
import 'package:midnight_village/design_system/primitives/mood.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

import '../../helpers/painted_text.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/real_wait.dart';

// The mood is the ground under every dressed screen, so a word on it is read
// against the lightest (or darkest) pixel it can really sit on: every pixel of
// each mood, at phone size, is painted and measured; the village, which no
// bare word sits on, is measured by the page tests on the real screens
// (`dressed_contrast_test.dart`). What it costs is held here too: it is
// composed once into one picture, and a frame draws that picture.

Widget _app(Widget child, {Key? key}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: skinTheme(skinsUnderTest.values.first),
  builder: (context, app) => GroundScope(ground: GroundKind.night, child: app!),
  home: DressScope(
    dress: Dress.paper,
    child: RepaintBoundary(key: key, child: child),
  ),
);

Future<Uint8List> _paint(
  WidgetTester tester,
  MoodKind kind, {
  bool scene = false,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final key = GlobalKey();
  await tester.pumpWidget(
    _app(
      Mood(kind: kind, scene: scene),
      key: key,
    ),
  );
  if (scene) {
    // The village's layers decode on real I/O; the picture takes them in.
    await untilReal(
      tester,
      () => find.byType(RawImage).evaluate().isNotEmpty,
      what: 'the mood\'s picture with the village in it',
    );
  }
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    return data!.buffer.asUint8List();
  });
  return bytes!;
}

Widget _reading(AssetBundle bundle, Widget child) =>
    DefaultAssetBundle(bundle: bundle, child: _app(child));

void _forgetPictures() => imageCache
  ..clear()
  ..clearLiveImages();

Future<void> _ahead(WidgetTester tester, AssetBundle bundle) async {
  await tester.pumpWidget(_reading(bundle, const SizedBox.expand()));
  var done = false;
  unawaited(
    Mood.precache(
      tester.element(find.byType(SizedBox)),
      MoodKind.night,
    ).then((_) => done = true),
  );
  await untilReal(tester, () => done, what: 'the village\'s layers');
}

/// Answers each picture's first read with bytes that are no picture.
class _BadOnce extends CachingAssetBundle {
  final _read = <String>{};

  @override
  Future<ByteData> load(String key) async =>
      key.endsWith('.webp') && _read.add(key)
      ? ByteData(64)
      : rootBundle.load(key);
}

/// Leaves time to change screens before the village arrives.
class _SlowVillage extends CachingAssetBundle {
  _SlowVillage({this.first});

  final String? first;
  final ready = Completer<void>();

  @override
  Future<ByteData> load(String key) async {
    if (key.endsWith('.webp') && key != first) await ready.future;
    return rootBundle.load(key);
  }
}

void main() {
  setUp(() {
    Mood.forget();
    Mood.composed = 0;
    Mood.painted = 0;
  });

  testWidgets('recomposing a warmed village releases each image handle', (
    tester,
  ) async {
    _forgetPictures();
    await _ahead(tester, rootBundle);
    final live = <ui.Image>{};
    final (created, disposed) = (ui.Image.onCreate, ui.Image.onDispose);
    ui.Image.onCreate = (image) {
      created?.call(image);
      live.add(image);
    };
    ui.Image.onDispose = (image) {
      disposed?.call(image);
      live.remove(image);
    };
    addTearDown(() {
      ui.Image.onCreate = created;
      ui.Image.onDispose = disposed;
    });

    for (var i = 0; i < 3; i++) {
      await tester.pumpWidget(
        _reading(rootBundle, const Mood(kind: MoodKind.night)),
      );
      expect(find.byType(RawImage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      Mood.forget();
      await tester.pump();
    }
    expect(Mood.composed, 3);
    expect(live.length, 0);
  });

  // The web reads its pictures through a bundle of its own, and a decoded
  // picture is kept under its bundle: both are held.
  for (final (name, bundle) in <(String, AssetBundle Function())>[
    ('a phone app', () => rootBundle),
    ('the web', () => LoadOnceBundle(rootBundle)),
  ]) {
    testWidgets('$name: a village asked for ahead is there on the next '
        'screen\'s first frame, decoded once', (tester) async {
      _forgetPictures();
      final from = bundle();
      await _ahead(tester, from);
      final decoded = imageCache.currentSize;
      expect(decoded, greaterThan(0));
      await tester.pumpWidget(_reading(from, const Mood(kind: MoodKind.night)));
      expect(find.byType(RawImage), findsOneWidget);
      expect(imageCache.currentSize, decoded);
    });
  }

  testWidgets('a layer that came as something else once (a sign-in page) is '
      'read again by the screen', (tester) async {
    _forgetPictures();
    final from = LoadOnceBundle(_BadOnce());
    await _ahead(tester, from);
    await tester.pumpWidget(_reading(from, const Mood(kind: MoodKind.night)));
    await untilReal(
      tester,
      () => Mood.cachedPictures == 1,
      what: 'the whole village',
    );
  });

  final skin = skinsUnderTest.values.first.dressedUp!;
  for (final (kind, ground) in [
    (MoodKind.night, GroundKind.night),
    (MoodKind.lantern, GroundKind.night),
    (MoodKind.dawn, GroundKind.night),
    (MoodKind.day, GroundKind.day),
  ]) {
    testWidgets('${kind.name}: every word keeps 7:1 on every pixel of the '
        'ground and its lights', (tester) async {
      final pixels = await _paint(tester, kind);
      final colors = skin.ground(ground);
      final lightText = ground == GroundKind.night;
      Color? worst;
      var worstL = lightText ? -1.0 : 2.0;
      for (var i = 0; i < pixels.length; i += 4 * 3) {
        final c = Color.fromARGB(255, pixels[i], pixels[i + 1], pixels[i + 2]);
        final l = luminance(c);
        if (lightText ? l > worstL : l < worstL) {
          worstL = l;
          worst = c;
        }
      }
      for (final (name, text) in [
        ('text', colors.text),
        ('quiet', colors.quietText),
      ]) {
        expect(
          contrast(text, worst!),
          greaterThanOrEqualTo(readingContrast),
          reason: '$name on ${kind.name}: the hardest pixel is $worst',
        );
      }
      expect(
        contrast(colors.faintText, worst!),
        greaterThanOrEqualTo(4.5),
        reason: 'faint on ${kind.name}',
      );
    });

    testWidgets('${kind.name}: it is not a flat field', (tester) async {
      final pixels = await _paint(tester, kind);
      final seen = <int>{};
      for (var i = 0; i < pixels.length; i += 4 * 97) {
        seen.add((pixels[i] << 16) | (pixels[i + 1] << 8) | pixels[i + 2]);
      }
      expect(seen.length, greaterThan(40));
    });
  }

  for (final size in const [Size(360, 780), Size(390, 844)]) {
    testWidgets('the village stands in the night and the day at ${size.width}'
        ' x ${size.height}: the picture with it differs from the ground '
        'alone', (tester) async {
      for (final kind in [MoodKind.night, MoodKind.day]) {
        final bare = await _paint(tester, kind, size: size);
        await tester.pumpWidget(const SizedBox());
        Mood.forget();
        final withVillage = await _paint(tester, kind, scene: true, size: size);
        var differing = 0;
        for (var i = 0; i < bare.length; i += 4) {
          if ((bare[i] - withVillage[i]).abs() > 12) differing++;
        }
        expect(
          differing,
          greaterThan(bare.length ~/ 4 ~/ 20),
          reason: '${kind.name}: the village shows',
        );
      }
    });
  }

  group('what it costs: one picture, not a layer to draw per frame', () {
    testWidgets('an animation ticking above it does not paint or compose it '
        'again', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final tick = ValueNotifier<double>(0);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<double>(
            valueListenable: tick,
            // A new Mood instance every tick, as a parent that rebuilds on
            // an animation gives it.
            builder: (context, t, _) => Opacity(
              opacity: 0.5 + t / 2,
              child: const Mood(kind: MoodKind.night, scene: false),
            ),
          ),
        ),
      );
      final composed = Mood.composed;
      final painted = Mood.painted;
      expect(composed, 1);
      for (var i = 1; i <= 12; i++) {
        tick.value = i / 12;
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(Mood.composed, composed);
      expect(Mood.painted, painted);
    });

    testWidgets('the same screen size, phase and light reuses the picture; '
        'another size makes one more; the keyboard rising makes none', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(const Mood(kind: MoodKind.lantern, scene: false)),
      );
      expect(Mood.composed, 1);
      // Another screen of the same size and phase: the picture is kept.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        _app(const Mood(kind: MoodKind.lantern, scene: false)),
      );
      expect(Mood.composed, 1);
      // The body shrinking for the keyboard: still the screen's picture.
      await tester.pumpWidget(
        _app(
          const Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: 500,
              child: Mood(kind: MoodKind.lantern, scene: false),
            ),
          ),
        ),
      );
      expect(Mood.composed, 1);
      // A different light is another picture.
      await tester.pumpWidget(
        _app(const Mood(kind: MoodKind.day, scene: false)),
      );
      expect(Mood.composed, 2);
    });

    testWidgets('under a screen\'s own picture the night has no beam: no hard '
        'edge anywhere on its ground', (tester) async {
      const size = Size(390, 844);
      final pixels = await _paint(tester, MoodKind.night);
      final width = size.width.toInt();
      var step = 0;
      for (var y = 0; y < size.height.toInt(); y++) {
        for (var x = 1; x < width; x++) {
          final at = (y * width + x) * 4;
          for (var c = 0; c < 3; c++) {
            step = math.max(step, (pixels[at + c] - pixels[at - 4 + c]).abs());
          }
        }
      }
      expect(step, lessThanOrEqualTo(4));
    });

    testWidgets('what a frame draws is one image, with no blend over the '
        'screen and no layer saved', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(const Mood(kind: MoodKind.night, scene: false)),
      );
      expect(find.byType(RawImage), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Mood),
          matching: find.byType(CustomPaint),
        ),
        findsNothing,
      );
    });
  });

  group('what it keeps: nothing leaks, nothing is made twice', () {
    testWidgets(
      'a loaded layer can be evicted before cancelling its siblings',
      (tester) async {
        _forgetPictures();
        final art = skinsUnderTest.values.first.art;
        const id = LayeredSceneId.nightVillage;
        final first = art.layer(id, art.layeredScene(id).files.first);
        final bundle = _SlowVillage(first: first.path);
        Future<void> show(MoodKind kind) => tester.pumpWidget(
          _reading(bundle, Mood(kind: kind, scene: kind == MoodKind.night)),
        );
        await show(MoodKind.day);
        await show(MoodKind.night);
        await untilReal(
          tester,
          () => imageCache.currentSize > 0,
          what: 'the first village layer',
        );
        expect(imageCache.pendingImageCount, greaterThan(0));
        // Simulate memory pressure before the rest of the layers arrive.
        // Flutter releases the final cache handles after this frame.
        imageCache.clear();
        tester.binding.scheduleFrame();
        await tester.pump();
        await show(MoodKind.day);
        expect(tester.takeException(), isNull);
        expect(find.byType(RawImage), findsOneWidget);
        expect(Mood.composed, 1);
      },
    );

    for (final previous in [MoodKind.day, MoodKind.lantern]) {
      testWidgets('returning to the ${previous.name} picture while night '
          'loads drops the unwanted composition', (tester) async {
        _forgetPictures();
        final bundle = _SlowVillage();
        Future<void> show(MoodKind kind) => tester.pumpWidget(
          _reading(bundle, Mood(kind: kind, scene: kind == MoodKind.night)),
        );

        // One is already on display and the other is in the cache.
        await show(MoodKind.day);
        await show(MoodKind.lantern);
        expect(Mood.composed, 2);
        await show(MoodKind.night);
        expect(imageCache.pendingImageCount, greaterThan(0));
        await show(previous);
        expect(find.byType(RawImage), findsOneWidget);
        bundle.ready.complete();
        await untilReal(
          tester,
          () => imageCache.pendingImageCount == 0,
          what: 'the abandoned village layers to decode',
        );
        await tester.pump();
        expect(Mood.composed, 2);
        expect(Mood.cachedPictures, 2);
        await show(MoodKind.night);
        expect(Mood.composed, 3, reason: 'the decoded layers remain usable');
        expect(find.byType(RawImage), findsOneWidget);
      });
    }

    Future<void> arrived(WidgetTester tester, int composedBefore) async {
      for (var i = 0; i < 1000 && Mood.composed == composedBefore; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
    }

    testWidgets('a rebuild while the village is still loading asks for it '
        'once: one composition, one kept picture', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      for (var i = 0; i < 4; i++) {
        // A new Mood every time, as a parent rebuilding gives it.
        await tester.pumpWidget(
          _app(
            Opacity(
              opacity: 1 - i / 10,
              child: const Mood(kind: MoodKind.night),
            ),
          ),
        );
      }
      await arrived(tester, 0);
      await tester.pump();
      expect(Mood.composed, 1);
      expect(Mood.cachedPictures, 1);
      await tester.pump(const Duration(milliseconds: 100));
      expect(Mood.composed, 1, reason: 'nothing composes again');
    });

    testWidgets('a screen that closes while the village loads composes and '
        'keeps nothing when its layers arrive', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // Layers not yet decoded (the cache holds none from an earlier test).
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      await tester.pumpWidget(_app(const Mood(kind: MoodKind.night)));
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 800)),
      );
      await tester.pump();
      expect(Mood.composed, 0);
      expect(Mood.cachedPictures, 0);
    });

    testWidgets('a village layer that fails to load: the picture is shown '
        'without it and is not kept', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final art = skinsUnderTest.values.first.art;
      final scene = art.layeredScene(LayeredSceneId.nightVillage);
      final broken = art.layer(LayeredSceneId.nightVillage, scene.files.first);
      // The asset channel answers every file but one: that layer is missing.
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMessageHandler('flutter/assets', (message) async {
        final key = utf8.decode(message!.buffer.asUint8List());
        if (key == broken.path) return null;
        // The test run's own assets (the manifest included).
        final root = Platform.environment['UNIT_TEST_ASSETS'];
        final file = File(root == null ? key : '$root/$key');
        return file.existsSync()
            ? ByteData.sublistView(file.readAsBytesSync())
            : null;
      });
      addTearDown(
        () => messenger.setMockMessageHandler('flutter/assets', null),
      );
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      await tester.pumpWidget(
        _app(const Mood(kind: MoodKind.night, scene: true)),
      );
      await untilReal(
        tester,
        () => Mood.composed == 1,
        what: 'the mood made without its missing layer',
      );
      // Made, without the layer, and shown.
      expect(Mood.composed, 1);
      expect(find.byType(RawImage), findsOneWidget);
      expect(Mood.cachedPictures, 0, reason: 'a picture lacking a layer');
      tester.takeException();
    });

    testWidgets('a window dragged through many widths keeps at most '
        '${Mood.kept} pictures', (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      for (var width = 320.0; width <= 420; width += 7) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpWidget(
          _app(const Mood(kind: MoodKind.lantern, scene: false)),
        );
        expect(
          Mood.cachedPictures,
          lessThanOrEqualTo(Mood.kept),
          reason: 'at $width wide',
        );
      }
      expect(Mood.composed, greaterThan(Mood.kept));
    });
  });
}
