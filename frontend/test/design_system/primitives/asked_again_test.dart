import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/asked_again.dart';
import 'package:midnight_village/design_system/primitives/layered_art.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/skin/card_back.dart';

import '../../helpers/pump_skinned.dart';
import '../../helpers/real_wait.dart';

/// The app's files, on a line that loses the first [losses] requests for each,
/// and every request for [lost].
class _BadLine extends CachingAssetBundle {
  _BadLine(this.losses, {this.lost});

  int losses;
  final String? lost;
  final asked = <String, int>{};

  @override
  Future<ByteData> load(String key) => rootBundle.load(key);

  @override
  Future<ui.ImmutableBuffer> loadBuffer(String key) async {
    final times = asked[key] = (asked[key] ?? 0) + 1;
    if (times <= losses || key == lost) throw FlutterError('lost: $key');
    return rootBundle.loadBuffer(key);
  }
}

void main() {
  final skin = skinsUnderTest.values.first;
  late void Function(String, Object)? strict;
  setUp(() {
    strict = AskedAgain.debugOnError;
    AskedAgain.debugOnError = null;
    imageCache.clear();
  });
  tearDown(() => AskedAgain.debugOnError = strict);

  bool whole(WidgetTester tester) {
    final drawn = tester.widgetList<RawImage>(find.byType(RawImage));
    return drawn.isNotEmpty && drawn.every((raw) => raw.image != null);
  }

  for (final (name, picture) in [
    ('a picture', ArtPicture(skin.art.cardBack(CardBack.values.first))),
    ('every layer of a scene', const LayeredArt(LayeredSceneId.nightVillage)),
  ]) {
    testWidgets('$name lost twice comes by itself, on the same screen', (
      tester,
    ) async {
      final line = _BadLine(2);
      await pumpSkinned(
        tester,
        DefaultAssetBundle(
          bundle: line,
          child: SizedBox(width: 200, height: 280, child: picture),
        ),
      );
      for (final (asked, wait) in const [(1, 1), (2, 2)]) {
        await untilReal(
          tester,
          () =>
              line.asked.values.every((times) => times == asked) &&
              find.byType(RawImage).evaluate().isEmpty,
          what: 'request $asked to be lost',
        );
        await tester.pump(Duration(seconds: wait));
      }
      await untilReal(tester, () => whole(tester), what: 'the picture');
      expect(line.asked.values, everyElement(3));

      // In: nothing asks any more.
      await tester.pump(const Duration(minutes: 1));
      expect(line.asked.values, everyElement(3));
    });
  }

  testWidgets('another picture in its place starts its waits afresh', (
    tester,
  ) async {
    final line = _BadLine(3);
    final [first, second] = [
      for (final back in CardBack.values.take(2)) skin.art.cardBack(back),
    ];
    Future<void> show(ArtImage art) => pumpSkinned(
      tester,
      DefaultAssetBundle(
        bundle: line,
        child: SizedBox(width: 200, height: 280, child: ArtPicture(art)),
      ),
    );
    Future<void> lost(int asks) => untilReal(
      tester,
      () =>
          line.asked.values.lastOrNull == asks &&
          find.byType(RawImage).evaluate().isEmpty,
      what: 'request $asks to be lost',
    );
    await show(first);
    for (final (asks, wait) in const [(1, 1), (2, 2)]) {
      await lost(asks);
      await tester.pump(Duration(seconds: wait));
    }
    await lost(3);

    await show(second);
    await lost(1);
    await tester.pump(const Duration(seconds: 1));
    await lost(2);
    expect(line.asked.values, [3, 2]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the second try is the picture as it is decoded ahead: opened '
      'at its width at once (art_test.dart), and found by both', (
    tester,
  ) async {
    final picture = skin.art.cardBack(CardBack.values.first);
    final line = _BadLine(1);
    await pumpSkinned(
      tester,
      DefaultAssetBundle(
        bundle: line,
        child: SizedBox(width: 200, height: 280, child: ArtPicture(picture)),
      ),
    );
    await untilReal(
      tester,
      () => find.byType(RawImage).evaluate().isEmpty,
      what: 'the loss',
    );
    await tester.pump(const Duration(seconds: 1));
    await untilReal(tester, () => whole(tester), what: 'the picture');
    expect(line.asked[picture.path], 2);
    expect(
      tester.widget<Image>(find.byType(Image)).image,
      picture.decodedFor(const Size(200, 280), tester.view.devicePixelRatio),
    );
  });

  group('another picture in its place', () {
    final [first, second] = [
      for (final back in CardBack.values.take(2)) skin.art.cardBack(back),
    ];
    Future<void> show(WidgetTester tester, _BadLine line, ArtImage art) =>
        pumpSkinned(
          tester,
          DefaultAssetBundle(
            bundle: line,
            child: SizedBox(width: 200, height: 280, child: ArtPicture(art)),
          ),
        );

    testWidgets('in the first wait: the loss is not taken for its own', (
      tester,
    ) async {
      final said = <String>[];
      AskedAgain.debugOnError = (path, _) => said.add(path);
      final line = _BadLine(0, lost: first.path);
      await show(tester, line, first);
      await untilReal(tester, () => said.isNotEmpty, what: 'the loss');
      await show(tester, line, second);
      await untilReal(tester, () => whole(tester), what: 'the other picture');
      expect(said, [first.path]);
      expect(line.asked[second.path], 1);
    });

    testWidgets('after a lost one came: that stays up until it is there', (
      tester,
    ) async {
      final line = _BadLine(1);
      await show(tester, line, first);
      await untilReal(
        tester,
        () => find.byType(RawImage).evaluate().isEmpty,
        what: 'the loss',
      );
      await tester.pump(const Duration(seconds: 1));
      await untilReal(tester, () => whole(tester), what: 'the picture');
      line.losses = 0;
      await show(tester, line, second);
      expect(whole(tester), isTrue);
      await untilReal(
        tester,
        () => line.asked[second.path] == 1 && whole(tester),
        what: 'the other picture',
      );
    });
  });

  testWidgets('a screen that goes stops asking', (tester) async {
    final line = _BadLine(1000);
    await pumpSkinned(
      tester,
      DefaultAssetBundle(
        bundle: line,
        child: SizedBox(
          width: 200,
          height: 280,
          child: ArtPicture(skin.art.cardBack(CardBack.values.first)),
        ),
      ),
    );
    await untilReal(
      tester,
      () => find.byType(RawImage).evaluate().isEmpty,
      what: 'the request to be lost',
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
    expect(line.asked.values, [1]);
  });
}
