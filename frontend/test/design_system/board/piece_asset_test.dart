import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_card.dart';
import 'package:midnight_village/design_system/board/board_pictures.dart';

import '../../helpers/pump_skinned.dart';

/// A picture let go of while the frame that draws it may still be on its way
/// can never be freed in a browser: it goes a frame after it is off the page.
void main() {
  Future<ui.Image> shown(WidgetTester tester, PieceShape shape) async {
    await pumpSkinned(tester, PieceAsset(shape: shape, name: 'title'));
    ui.Image? image() =>
        tester.widget<PieceImage>(find.byType(PieceImage)).image;
    final before = image();
    for (var i = 0; i < 50 && image() == before; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.idle();
      if (tester.binding.hasScheduledFrame) await tester.pump();
    }
    return image()!;
  }

  Future<void> frames(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('the title\'s old paper is let go of once the new one is on the '
      'page, and the last as the title is gone', (tester) async {
    final first = await shown(tester, PieceShape.title150);
    final second = await shown(tester, PieceShape.title340);
    expect(second, isNot(same(first)));
    expect(first.debugDisposed, isFalse, reason: 'its frame may be drawn yet');
    await frames(tester);
    expect(first.debugDisposed, isTrue);
    expect(second.debugDisposed, isFalse);

    await tester.pumpWidget(const SizedBox());
    expect(second.debugDisposed, isFalse, reason: 'its frame may be drawn yet');
    await frames(tester);
    expect(second.debugDisposed, isTrue);
  });
}
