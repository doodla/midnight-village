// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/paper_mark.dart';
import 'package:midnight_village/design_system/primitives/paper_surface.dart';

import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';

/// In a browser all that is drawn as shapes is drawn again in every picture,
/// also where it stands still beside something that moves. One small sign costs
/// little; the same sign on every player's tag is the dearest thing on the
/// screen. This turns a card at a table of ten and counts the shapes of the
/// small signs that stand still beside it.

/// The widest thing that counts as a small sign.
const _small = 48.0;

typedef _Sign = ({String name, Matrix4 at, int shapes});

/// The painted signs on the screen, each with the shapes it is drawn from now.
Map<RenderObject, _Sign> _signs(WidgetTester tester) {
  final found = <RenderObject, _Sign>{};
  void walk(RenderObject at) {
    if (at is RenderAnimatedOpacity && at.opacity.value == 0) return;
    if (at is RenderOpacity && at.opacity == 0) return;
    if (at is RenderCustomPaint &&
        at.child == null &&
        (at.painter ?? at.foregroundPainter) != null &&
        at.size.longestSide <= _small) {
      final canvas = TestRecordingCanvas();
      at.paint(TestRecordingPaintingContext(canvas), Offset.zero);
      found[at] = (
        name: _named(at),
        at: at.getTransformTo(null),
        shapes: canvas.invocations
            .where(
              (call) => const {
                #drawPath,
                #drawPicture,
              }.contains(call.invocation.memberName),
            )
            .length,
      );
    }
    at.visitChildren(walk);
  }

  walk(tester.binding.renderViews.first);
  return found;
}

String _named(RenderObject sign) {
  final element = (sign.debugCreator! as DebugCreator).element;
  final names = <String>[];
  element.visitAncestorElements((up) {
    final name = '${up.widget.runtimeType}';
    if (!const {'RepaintBoundary', 'ExcludeSemantics'}.contains(name)) {
      names.add(name);
    }
    return names.length < 2;
  });
  return names.join(' in a ');
}

void main() {
  testWidgets('a card turning at a table of ten draws no sign of the waiting '
      'players from its shapes again', (tester) async {
    tester.view
      ..physicalSize = const Size(411, 914) * 2.625
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    PaperSurface.enabled = true;
    addTearDown(() => PaperSurface.enabled = false);
    final me = sheet.tenLong(sheet.recordedMe('me_look_stage'));
    final shell = await ShellSetup.pump(
      tester,
      sheet.pendingOnly(me, {for (final (name, _) in sheet.tenNames) name}),
    );
    await shell.settle(tester);
    expect(find.byType(NameTag), findsNWidgets(10));
    expect(find.byType(WaitingMark), findsNWidgets(10));

    final finger = await tester.startGesture(
      tester.getCenter(find.byType(FaceDownCard)),
    );
    await tester.pump(HoldToReveal.holdDelay);
    final dear = <String, (int signs, int shapes)>{};
    var pictures = 0;
    var before = _signs(tester);
    for (
      var turned = Duration.zero;
      turned < HoldToReveal.flip;
      turned += const Duration(milliseconds: 16)
    ) {
      await tester.pump(const Duration(milliseconds: 16));
      pictures++;
      final now = _signs(tester);
      final seen = <String, List<int>>{};
      for (final MapEntry(key: sign, value: (:name, :at, :shapes))
          in now.entries) {
        if (before[sign]?.at == at) (seen[name] ??= []).add(shapes);
      }
      for (final MapEntry(key: name, value: shapes) in seen.entries) {
        final drawn = shapes.fold(0, (sum, n) => sum + n);
        if (drawn > (dear[name]?.$2 ?? 0)) {
          dear[name] = (shapes.length, drawn);
        }
      }
      before = now;
    }
    expect(pictures, greaterThan(5), reason: 'the card turned');
    expect(
      dear.entries.map(
        (e) =>
            '${e.value.$1} of ${e.key} stand still beside the turning card and '
            'are drawn from ${e.value.$2} shapes again in every picture. Draw '
            'the sign with SharedSign (primitives/shared_sign.dart): every '
            'place then shows one finished picture of it.',
      ),
      isEmpty,
    );
    await finger.up();
    await shell.close(tester);
  });
}
