import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/upright.dart';
import 'package:midnight_village/design_system/feel/upright_sign.dart';
import 'package:midnight_village/design_system/layout/space.dart';

import '../../helpers/fit_checks.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/truncated_text.dart';

// The smallest width and tallest height the orientation cover accepts
// together. Its only instruction still needs to read as a single line.
void main() {
  for (final (size, cutout, scale) in const [
    (Size(480, 449), 0.0, 1.0),
    (Size(480, 449), 47.0, 1.6),
    (Size(568, 232), 0.0, 1.6),
    (Size(640, 280), 0.0, 1.0),
    (Size(998, 448), 0.0, 1.6),
  ]) {
    testWidgets('turn sign at $size, inset $cutout, text x$scale', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size
        ..padding = FakeViewPadding(left: cutout)
        ..viewPadding = FakeViewPadding(left: cutout);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const under = ValueKey('under');
      await pumpSkinned(
        tester,
        Upright(
          child: GestureDetector(
            onTap: () {},
            child: const SizedBox.expand(key: under),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(under), findsNothing);
      final words = '${CommonCopy.upright}';
      final line = find.text(words);
      final semantics = tester.ensureSemantics();
      expect(find.semantics.byLabel(words), findsOne);
      expect(find.semantics.byAction(SemanticsAction.tap), findsNothing);
      semantics.dispose();
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: line, matching: find.byType(RichText)),
      );
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: words.length),
      );
      expect(boxes.map((box) => box.top).toSet(), hasLength(1));
      expect(
        paragraph.textScaler.scale(paragraph.text.style!.fontSize!),
        greaterThanOrEqualTo(ReadingFloor.act),
      );
      expect(brokenWords(tester), isEmpty);
      expect(truncatedText(tester), isEmpty);
      final picture = tester.getRect(find.byType(TurningVillage));
      expect(picture.width, equals(picture.height));
      expect(picture.width, greaterThan(0));
      expect(picture.left, greaterThanOrEqualTo(cutout));
      expect(picture.right, lessThanOrEqualTo(tester.getRect(line).left));
      expect(tester.getRect(line).right, lessThanOrEqualTo(size.width));
      if (size.width > 480) {
        expect(picture.height, size.height - 2 * Space.xs);
      }

      tester.view.physicalSize = const Size(390, 844);
      await tester.pump();
      expect(find.byKey(under), findsOneWidget);
      expect(find.byType(UprightSign), findsNothing);
    });
  }
}
