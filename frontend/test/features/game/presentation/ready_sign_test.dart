import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../../helpers/fresh_screen.dart';
import '../../../helpers/rebuilt_for_nothing.dart';
import '../../../helpers/shell_setup.dart';

/// A friend's "ready" while the talk stands, at a table of ten: the sign the
/// talk gets most. It builds the count on the button and that friend's tag,
/// and the board, its deck, the night order, the note and the clock stay.
void main() {
  /// What a sign may build, all told, and for nothing.
  const most = (built: 100, nothing: 50);

  testWidgets("a friend's ready builds the count and that friend's tag", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(411, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final kinds = <String, int>{};
    final count = RebuiltForNothing()..start();
    addTearDown(count.stop);
    final counting = debugOnRebuildDirtyWidget!;
    debugOnRebuildDirtyWidget = (element, again) {
      final kind = '${element.widget.runtimeType}';
      kinds[kind] = (kinds[kind] ?? 0) + 1;
      counting(element, again);
    };
    final me = recordedMe('me_talk_ten');
    final setup = await ShellSetup.pump(
      tester,
      me,
      learned: Cue.values.toSet(),
    );
    setup.socket(connected: true);
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await setup.settle(tester);
      }
    }

    await settle();
    final pending = [...(me['progress'] as Map)['pending'] as List]
      ..remove(me['player_id']);
    final signs = <Map<String, int>>[];
    final counts = <({int built, int nothing})>[];
    for (var done = 1; done <= 7; done++) {
      pending.removeLast();
      final before = screenDrawn(tester);
      count.take();
      kinds.clear();
      setup.ws.addServerEvent(
        jsonEncode({
          'type': 'progress',
          'stage': 'talk',
          'done': done,
          'needed': 10,
          'pending': [me['player_id'], ...pending],
          'gone': <int>[],
        }),
      );
      await tester.pump();
      await tester.pump();
      signs.add({...kinds});
      counts.add(count.take());
      await settle();
      expect(apart(before, screenDrawn(tester)), isNotEmpty);
      await expectFresh(tester, 'sign $done', settle);
      await expectAsFromScratch(tester, 'sign $done', settle);
    }
    count.stop();
    printOnFailure('$counts\n$signs');

    for (final (i, kinds) in signs.indexed) {
      expect(kinds['NameTag'], 1, reason: 'sign ${i + 1}: that friend alone');
      expect(kinds['PrimaryButton'], 1, reason: 'sign ${i + 1}: the count');
      for (final still in [
        'TableShell',
        'ScreenFrame',
        'ClockBanner',
        'SquareBoard',
        'NightRail',
        'SealedNote',
      ]) {
        expect(kinds[still], isNull, reason: 'sign ${i + 1} built $still');
      }
      expect(counts[i].built, lessThanOrEqualTo(most.built));
      expect(counts[i].nothing, lessThanOrEqualTo(most.nothing));
    }
    semantics.dispose();
    await setup.close(tester);
  });
}
