import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/art_memory.dart';
import 'package:midnight_village/design_system/layout/set_words.dart';
import 'package:midnight_village/design_system/primitives/art_precache.dart';
import 'package:midnight_village/design_system/primitives/deckle.dart';
import 'package:midnight_village/design_system/primitives/mood.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';

import '../helpers/pump_skinned.dart';

class _Counted extends ArtImage {
  _Counted(ArtImage original, this.requests)
    : super(original.path, pixels: original.pixels);

  final List<(String, int)> requests;

  @override
  ImageProvider decodedFor(Size box, double devicePixelRatio) {
    requests.add((path, decodeWidth(box, devicePixelRatio)));
    return super.decodedFor(box, devicePixelRatio);
  }
}

void main() {
  test('opening asks once per file and decoded width', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final uses = secretArt(SkinId.fallback.skin);
    for (final ratio in [1.0, 2.0, 3.0]) {
      final requests = <(String, int)>[];
      final expected = {
        for (final (art, box) in uses) (art.path, art.decodeWidth(box, ratio)),
      };
      await precacheArt([
        for (final (art, box) in uses) (_Counted(art, requests), box),
      ], devicePixelRatio: ratio);
      debugPrint(
        'DPR $ratio: ${requests.length} requests, ${expected.length} sizes',
      );
      expect(requests, unorderedEquals(expected));
    }
  });

  testWidgets(
    'pressure releases spare images and paths but keeps the visible picture',
    (tester) async {
      final observer = ArtMemory();
      tester.binding.addObserver(observer);
      addTearDown(() => tester.binding.removeObserver(observer));
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      Mood.forget();
      addTearDown(Mood.forget);
      final pictures = <ui.Image>[];
      for (final kind in [MoodKind.night, MoodKind.lantern, MoodKind.day]) {
        await pumpSkinned(tester, Mood(kind: kind, scene: false));
        final picture = tester.widget<RawImage>(find.byType(RawImage)).image!;
        expect((picture.width, picture.height), (780, 1688));
        pictures.add(picture);
      }
      expect(Mood.cachedPictures, 3);
      final current = pictures.removeLast();
      for (final spare in pictures) {
        expect(spare.debugGetOpenHandleStackTraces(), isNotEmpty);
      }
      const edge = DeckleBorder(seed: 9293);
      const at = Rect.fromLTWH(0, 0, 140, 44);
      final path = edge.getOuterPath(at);
      DeckleBorder.whileMoving(
        () => edge.getOuterPath(at.shift(const Offset(0, 2))),
      );
      expect(DeckleBorder.movedKept, greaterThan(0));
      KeptMeasures.of('pressure', () => 1);
      expect(KeptMeasures.held, greaterThan(0));
      tester.binding.handleMemoryPressure();
      debugPrint(
        'kept pictures: ${Mood.cachedPictures}, moved edges: ${DeckleBorder.movedKept}, measures: ${KeptMeasures.held}',
      );
      expect(Mood.cachedPictures, 0);
      expect(DeckleBorder.movedKept, 0);
      expect(KeptMeasures.held, 0);
      expect(edge.getOuterPath(at), isNot(same(path)));
      expect(edge.getOuterPath(at).getBounds(), path.getBounds());
      for (final spare in pictures) {
        expect(spare.debugGetOpenHandleStackTraces(), isEmpty);
      }
      expect(current.debugDisposed, isFalse);
      final composed = Mood.composed;
      await pumpSkinned(tester, const Mood(kind: MoodKind.day, scene: false));
      expect(Mood.composed, composed);
      await pumpSkinned(tester, const Mood(kind: MoodKind.night, scene: false));
      expect(Mood.cachedPictures, 1);
      expect(Mood.composed, composed + 1);
    },
  );
}
