import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';

import '../../helpers/sheet/sheet_data.dart';
import 'bold_harness.dart';

/// A layer that fades, tints or masks costs a browser one more surface in every
/// picture, as large as what it holds: on the board that is most of the screen.
/// A surface taken inside a painting (`saveLayer`) makes no layer, and is not
/// seen here.
void main() {
  List<String> surfaces(WidgetTester tester) {
    final found = <String>[];
    void look(Layer? layer) {
      if (layer == null) return;
      final costs = switch (layer) {
        OpacityLayer(:final alpha) => alpha != 255,
        ColorFilterLayer() ||
        ImageFilterLayer() ||
        BackdropFilterLayer() ||
        ShaderMaskLayer() => true,
        ClipRectLayer(:final clipBehavior) ||
        ClipPathLayer(:final clipBehavior) ||
        ClipRRectLayer(
          :final clipBehavior,
        ) => clipBehavior == Clip.antiAliasWithSaveLayer,
        _ => false,
      };
      if (costs) found.add('${layer.runtimeType} ${layer.debugCreator}');
      if (layer is ContainerLayer) {
        for (
          Layer? child = layer.firstChild;
          child != null;
          child = child.nextSibling
        ) {
          look(child);
        }
      }
    }

    look(tester.binding.renderViews.single.debugLayer);
    return found;
  }

  testWidgets(
    'with ten friends the night, from dusk to the own card, takes no surface of '
    'its own',
    (tester) async {
      final me = tenLong(recordedMe('me_choose_prompt_seer'));
      final board = BoldHarness(me, hour: BoardHour.dusk);
      await board.pump(tester);
      final found = <String, Set<String>>{};
      Future<void> watch(String moment, int ms) async {
        for (var t = 0; t <= ms; t += 16) {
          await tester.pump(const Duration(milliseconds: 16));
          final now = surfaces(tester);
          if (now.isNotEmpty) (found[moment] ??= {}).addAll(now);
        }
      }

      await watch('dusk', 400);
      await board.tell(tester, () => board.hour = BoardHour.night);
      await watch('nightfall', 3200);
      final finger = await tester.startGesture(
        tester.getCenter(find.byKey(BoldNight.ownKey)),
      );
      await watch('own card up', 1200);
      await finger.up();
      await watch('own card down', 1200);
      expect(found, isEmpty);
    },
  );
}
