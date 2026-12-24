import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/load_once_bundle.dart';
import 'package:midnight_village/design_system/primitives/art_precache.dart';
import 'package:midnight_village/design_system/primitives/clock_candle.dart';
import 'package:midnight_village/design_system/primitives/mood.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

import '../helpers/pump_skinned.dart';
import '../helpers/real_wait.dart';

void main() {
  final skin = skinsUnderTest.values.first;
  final night = skin.art.layeredScene(LayeredSceneId.nightVillage);
  final village = [
    for (final layer in night.files)
      skin.art.layer(LayeredSceneId.nightVillage, layer).path,
  ];

  final cut = skin.art.candleCut;
  final candleFiles = [
    for (final c in [cut.wax, cut.flame]) skin.art.candleSprite(c).path,
  ];

  /// Every file the engine is asked for: on the web, each is a request.
  final asked = <String>[];

  /// A Wi-Fi's sign-in page answers for every picture until this is true.
  var signedIn = true;

  void forget() {
    Mood.forget();
    imageCache
      ..clear()
      ..clearLiveImages();
    asked.clear();
  }

  void ground(BuildContext context) {}
  void header(BuildContext context) => SceneSwitcher.precacheHeader(context);
  void candle(BuildContext context) => ClockCandle.precache(context);
  void stage(BuildContext context) => unawaited(
    precacheArt(
      SkyStage.art(skin),
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      bundle: DefaultAssetBundle.of(context),
    ),
  );

  /// The [askers] ask for the [wanted] files (or the night's village) in one
  /// frame, as when a player sits down; [ground]: 02 itself is up, its [Mood]
  /// the first to ask.
  Future<void> sitDown(
    WidgetTester tester,
    AssetBundle bundle,
    List<void Function(BuildContext)> askers, [
    List<String>? wanted,
  ]) async {
    await tester.pumpWidget(
      DefaultAssetBundle(
        bundle: bundle,
        child: MaterialApp(
          theme: skinTheme(skin),
          home: askers.contains(ground)
              ? const Mood(kind: MoodKind.night)
              : const SizedBox.expand(),
        ),
      ),
    );
    final context = tester.element(find.byType(Navigator));
    for (final ask in askers) {
      ask(context);
    }
    await untilReal(
      tester,
      () =>
          (wanted ?? village).every(asked.contains) &&
          imageCache.pendingImageCount == 0 &&
          (!askers.contains(ground) ||
              find.byType(RawImage).evaluate().isNotEmpty),
      what: 'the pictures, for each that asks for them',
    );
  }

  void listen(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMessageHandler('flutter/assets', (message) async {
      final key = utf8.decode(message!.buffer.asUint8List());
      asked.add(key);
      if (!signedIn && key.endsWith('.webp')) {
        return ByteData.sublistView(utf8.encode('<html>Sign in</html>'));
      }
      final root = Platform.environment['UNIT_TEST_ASSETS'];
      final file = File(root == null ? key : '$root/$key');
      return ByteData.sublistView(file.readAsBytesSync());
    });
    addTearDown(() => messenger.setMockMessageHandler('flutter/assets', null));
    signedIn = true;
    forget();
  }

  testWidgets('the village\'s layers are asked for once, however many parts '
      'of the table draw them', (tester) async {
    listen(tester);
    await sitDown(tester, LoadOnceBundle(rootBundle), [ground, header, stage]);

    expect(
      asked.where(village.contains).toList()..sort(),
      [...village]..sort(),
    );
  });

  for (final (name, asker, files) in [
    ('ground', ground, village),
    ('header', header, village),
    ('candle', candle, candleFiles),
  ]) {
    testWidgets('a sign-in page in place of a picture is not kept: the '
        '$name asks again', (tester) async {
      listen(tester);
      final bundle = LoadOnceBundle(rootBundle);
      signedIn = false;
      await sitDown(tester, bundle, [asker], files);

      await tester.pumpWidget(const SizedBox());
      forget();
      signedIn = true;
      await sitDown(tester, bundle, [asker], files);
    });
  }

  test('no part of the app reads a picture past the bundle they share', () {
    final past = RegExp(r'ImageConfiguration\.empty|\brootBundle\b');
    const own = ['lib/design_system/load_once_bundle.dart', 'lib/main.dart'];
    expect([
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !own.contains(file.path) &&
            past.hasMatch(file.readAsStringSync()))
          file.path,
    ], isEmpty);
  });
}
