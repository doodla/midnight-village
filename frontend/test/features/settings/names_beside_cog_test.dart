import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/waiting_tags.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';

import '../../helpers/shell_setup.dart';

void main() {
  for (final width in [360.0, 411.0, 440.0]) {
    testWidgets('04 at $width: the names stand in the middle of the phone as '
        'far as the cog lets them, and clear of it', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = Size(width, 823);
      addTearDown(tester.view.reset);
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_look_stage'),
        learned: {...Cue.values},
      );
      await s.settle(tester);
      final cog = tester.getRect(find.byType(SettingsOpener));
      final names = [
        for (final e
            in find
                .descendant(
                  of: find.byType(WaitingTags),
                  matching: find.byType(NameTag),
                )
                .evaluate())
          tester.getRect(find.byWidget(e.widget)),
      ];
      expect(names, isNotEmpty);
      final all = names.reduce((a, b) => a.expandToInclude(b));
      expect(all.left, greaterThanOrEqualTo(cog.right));
      expect(all.right, lessThanOrEqualTo(width));
      if ((all.left - cog.right).abs() > 8) {
        expect(all.center.dx, closeTo(width / 2, 0.6));
      }
    });
  }
}
