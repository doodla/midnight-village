// A screen's ground through a change that fades it: see-through as the change
// has it, whole before and after, and the screen on it is not built again.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/screen_frame.dart';
import 'package:midnight_village/design_system/skin/ground.dart';

import '../../helpers/frame_pixels.dart';
import '../../helpers/pump_skinned.dart';

const _behind = Color(0xFFFF0000);

const _fades = PhaseChange(
  'fades',
  beats: [
    Beat.land(length: Motion.groundArrives, parts: [ScreenPart.ground]),
  ],
);

class _Body extends StatelessWidget {
  const _Body(this.onBuild);

  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context) {
    onBuild();
    return const SizedBox(height: 40);
  }
}

void main() {
  for (final ground in GroundKind.values) {
    testWidgets('${ground.name}: gone at the start of its fade, whole outside '
        'a change, the screen built once', (tester) async {
      var built = 0;
      final screen = ScreenFrame(ground: ground, body: _Body(() => built++));
      Future<int> edge(PhaseChange? change, double at) async {
        await pumpSkinned(
          tester,
          ColoredBox(
            color: _behind,
            child: ChangeScope(
              change: change,
              clock: AlwaysStoppedAnimation(at),
              leaving: false,
              child: screen,
            ),
          ),
        );
        return (await FramePixels.of(tester)).at(2, 300);
      }

      final whole = await edge(null, 0);
      final gone = await edge(_fades, 0);
      expect(gone, isNot(whole));
      expect(await edge(_fades, 1), whole);
      expect(await edge(null, 0), whole);
      expect(built, 1);
    });
  }
}
