import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/secondary_button.dart';
import 'package:midnight_village/design_system/primitives/text_action.dart';
import 'package:midnight_village/design_system/skin/dress.dart';

import '../../helpers/painted_text.dart';
import '../../helpers/pump_skinned.dart';

// A busy control's light never costs its words their reading contrast: at
// the breath's trough and at its peak, in every skin and dress, the label's
// ink is read against what is painted under it and round it.
void _tap() {}

const _label = Words.forTest('Leave');

/// The contrast of [_label]'s ink against what is drawn in its box and a
/// ring 4 px round it, the words taken out for that one frame: the worst
/// pixel, leaving out the 5% most extreme (the grain of paper).
Future<double> _againstWhatIsBehind(WidgetTester tester) async {
  final paragraph = tester
      .renderObjectList<RenderParagraph>(find.byType(RichText))
      .singleWhere((p) => p.text.toPlainText() == _label);
  final text = paragraph.text as TextSpan;
  final ink = text.style!.color!;
  final box = MatrixUtils.transformRect(
    paragraph.getTransformTo(null),
    Offset.zero & paragraph.size,
  ).inflate(4);
  paragraph.text = TextSpan(
    text: text.text,
    children: text.children,
    style: text.style!.copyWith(
      color: ink.withValues(alpha: 0),
      decoration: TextDecoration.none,
    ),
  );
  await tester.pump();
  final (pixels, width, height) = (await tester.runAsync(() async {
    final image = await captureImage(tester.binding.rootElement!);
    final bytes = await image.toByteData();
    final read = (bytes!.buffer.asUint8List(), image.width, image.height);
    image.dispose();
    return read;
  }))!;
  paragraph.text = text;
  await tester.pump();
  final ratios = <double>[
    for (
      var y = box.top.floor().clamp(0, height);
      y < box.bottom.ceil().clamp(0, height);
      y++
    )
      for (
        var x = box.left.floor().clamp(0, width);
        x < box.right.ceil().clamp(0, width);
        x++
      )
        contrast(
          ink,
          Color.fromARGB(
            255,
            pixels[(y * width + x) * 4],
            pixels[(y * width + x) * 4 + 1],
            pixels[(y * width + x) * 4 + 2],
          ),
        ),
  ]..sort();
  return ratios[(ratios.length * 0.05).floor()];
}

void main() {
  final kinds = <String, Widget>{
    'the main button': const PrimaryButton(
      label: _label,
      onPressed: _tap,
      busy: true,
    ),
    'a second button': const SecondaryButton(
      label: _label,
      onPressed: _tap,
      busy: true,
    ),
    'a quiet word': const TextAction(
      label: _label,
      onPressed: _tap,
      busy: true,
    ),
    'a scrap': const PaperScrap(
      label: _label,
      onTap: _tap,
      sends: true,
      busy: true,
    ),
  };

  for (final MapEntry(key: kind, value: control) in kinds.entries) {
    testWidgets('$kind, busy, keeps its words at $readingContrast:1 through '
        'the whole breath', (tester) async {
      tester.view.physicalSize = const Size(412, 300);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final low = <String>[];
      for (final MapEntry(key: skinName, value: skin)
          in skinsUnderTest.entries) {
        for (final dress in Dress.values) {
          await pumpSkinned(
            tester,
            DressScope(dress: dress, child: control),
            skin: skin,
          );
          for (final (moment, wait) in [
            ('trough', Duration.zero),
            ('peak', Motion.breath),
          ]) {
            await tester.pump(wait);
            final ratio = await _againstWhatIsBehind(tester);
            if (ratio < readingContrast - 0.005) {
              low.add(
                '$skinName ${dress.name} $moment: '
                '${ratio.toStringAsFixed(2)}:1',
              );
            }
          }
          await tester.pumpWidget(const SizedBox());
        }
      }
      expect(low, isEmpty);
    });
  }
}
