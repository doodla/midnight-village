import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/hanging_lantern.dart';
import 'package:midnight_village/design_system/primitives/layered_art.dart';
import 'package:midnight_village/design_system/primitives/mood.dart';
import 'package:midnight_village/design_system/primitives/paper_lantern.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/skin/skin.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/pump_skinned.dart';

// The night's two waits with a lantern, the card's and the game's: it hangs
// clear of the church behind it, in one place on both, and "Try again" hangs
// one gap beside it, a whole finger's touch on the smallest phones.

const _phones = [
  Size(412, 915),
  Size(360, 640),
  Size(390, 844),
  Size(360, 560),
];

/// The left edge of the church's spire and tower, in the village's canvas.
const _churchLeft = 370.0;

typedef _Wait = Widget Function({required bool failing, VoidCallback? onRetry});

final _waits = <String, _Wait>{
  'the card\'s': ({required failing, onRetry}) =>
      CardWait(failing: failing, onRetry: onRetry ?? () {}),
  'the game\'s': ({required failing, onRetry}) =>
      GameWait(failing: failing, onRetry: onRetry ?? () {}),
};

void _phone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

double _church(WidgetTester tester) {
  final art = find.byType(LayeredArt);
  final Rect box;
  if (art.evaluate().isNotEmpty) {
    box = tester.getRect(art);
  } else {
    final mood = find.byType(Mood);
    box = Mood.sceneBox(
      tester.widget<Mood>(mood).kind,
      tester.getSize(mood),
    ).shift(tester.getTopLeft(mood));
  }
  final scene = tester
      .element(find.byType(HangingLantern))
      .skin
      .art
      .layeredScene(LayeredSceneId.nightVillage);
  final geometry = SceneGeometry.cover(scene, box.size);
  return box.left + geometry.point(const Offset(_churchLeft, 0)).dx;
}

/// The lantern as it is drawn now, its swing counted.
Rect _lantern(WidgetTester tester) => MatrixUtils.transformRect(
  tester.renderObject(find.byType(PaperLantern)).getTransformTo(null),
  Offset.zero & tester.getSize(find.byType(PaperLantern)),
);

Future<void> _letDown(WidgetTester tester) async {
  await tester.pump(Motion.signAfter);
  await tester.pump(Motion.settle);
  await tester.pump(Motion.settle);
}

void main() {
  for (final size in _phones) {
    final at = '${size.width.toInt()} x ${size.height.toInt()}';

    for (final MapEntry(key: name, value: wait) in _waits.entries) {
      testWidgets('$name wait hangs its lantern clear of the church through '
          'its whole swing at $at', (tester) async {
        _phone(tester, size);
        await pumpSkinned(tester, wait(failing: false));
        await _letDown(tester);
        final church = _church(tester);
        var right = 0.0;
        for (var ms = 0; ms < Motion.swing.inMilliseconds; ms += 50) {
          await tester.pump(const Duration(milliseconds: 50));
          right = math.max(right, _lantern(tester).right);
        }
        expect(
          right,
          greaterThan(tester.getRect(find.byType(HangingLantern)).right),
          reason: 'it swings',
        );
        expect(right, lessThan(church));
        await tester.pumpWidget(const SizedBox());
      });

      testWidgets('$name wait, gone out, keeps lantern and smoke clear of the '
          'church, and any touch of the 48 high scrap tries again, at $at', (
        tester,
      ) async {
        _phone(tester, size);
        var tried = 0;
        await pumpSkinned(tester, wait(failing: true, onRetry: () => tried++));
        await _letDown(tester);
        // The smoke's curl stays within a lantern's width of its middle.
        final lantern = tester.getRect(find.byType(HangingLantern));
        expect(lantern.center.dx + lantern.width, lessThan(_church(tester)));
        await tester.pump(Motion.smoke);

        final scrap = tester.getRect(find.byType(PaperScrap));
        final paper = tester.getRect(
          find.descendant(
            of: find.byType(PaperScrap),
            matching: find.byType(PaperPiece),
          ),
        );
        expect(find.text(BannerCopy.tryAgain), findsOneWidget);
        expect(scrap.left - lantern.right, closeTo(Space.md, 0.01));
        expect(scrap.height, greaterThanOrEqualTo(PaperScrap.touchHeight));
        expect(paper.height, lessThan(scrap.height));
        final touches = [
          scrap.topLeft + const Offset(1, 1),
          scrap.topRight + const Offset(-1, 1),
          scrap.bottomLeft + const Offset(1, -1),
          scrap.bottomRight + const Offset(-1, -1),
        ];
        for (final (i, touch) in touches.indexed) {
          await pressAtLikeAFinger(tester, touch);
          expect(tried, i + 1, reason: 'touched at $touch of $scrap');
        }
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('the lantern hangs at one place across on both waits at $at', (
      tester,
    ) async {
      _phone(tester, size);
      final across = <double>{};
      for (final wait in _waits.values) {
        await pumpSkinned(tester, wait(failing: true));
        await _letDown(tester);
        across.add(tester.getCenter(find.byType(HangingLantern)).dx);
        await tester.pumpWidget(const SizedBox());
      }
      expect(across, hasLength(1));
    });
  }
}
