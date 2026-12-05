// The no-added-wait measure (#273): for every change of screen the table's
// shell declares (`TableChanges.declared`), the time from its cause to the
// arriving screen's main control being usable (`ActTime`) is no later than
// main's (`act_time_main.json`). A change declared with no number for main
// fails: measure it on main and add it.

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';
import 'package:midnight_village/features/game/presentation/shell/table_changes.dart';

import '../../../helpers/act_time.dart';

void main() {
  final main = ActTime.main();

  for (final change in TableChanges.declared) {
    testWidgets('${change.name}: its control is usable no later than on '
        'main', (tester) async {
      final before = main[change.name];
      expect(
        before,
        isNotNull,
        reason:
            'test/features/game/presentation/act_time_main.json has no '
            '"${change.name}": measure it on main (ActTime.measure) and add '
            'it.',
      );
      final now = await ActTime.measure(
        tester,
        (stage) => SceneSwitcher<String>(
          stage: stage,
          changeBetween: (_, _) => change,
          child: ActTime.screen(stage),
        ),
      );
      expect(
        now,
        lessThanOrEqualTo(before!),
        reason:
            '${change.name} is usable $now ms after its cause, main '
            '$before ms: the change adds a wait.',
      );
    });
  }

  for (final change in [
    TableChanges.dawn,
    TableChanges.nightfall,
    TableChanges.voteOpens,
    TableChanges.voteEnds,
  ]) {
    testWidgets('a held ${change.name} is usable on its frame as soon as it '
        'lands, whatever the data takes', (tester) async {
      final now = await ActTime.measure(
        tester,
        (stage) => SceneSwitcher<String>(
          stage: stage,
          held: stage == ActTime.to,
          changeBetween: (_, _) => change,
          child: ActTime.screen(stage),
        ),
      );
      expect(now, lessThanOrEqualTo(main[change.name]!));
    });

    testWidgets('with reduce motion the ${change.name} is a cut: usable on its '
        'first frame', (tester) async {
      final now = await ActTime.measure(
        tester,
        (stage) => SceneSwitcher<String>(
          stage: stage,
          changeBetween: (_, _) => change,
          child: ActTime.screen(stage),
        ),
        still: true,
      );
      expect(now, 0);
    });
  }
}
