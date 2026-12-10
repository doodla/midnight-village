import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/features/game/presentation/shell/pending_names.dart';

import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';

/// [me] at ten with long names and [count] of them still to go: none; one
/// other; or everyone but one other, this phone's player among them.
Map<String, dynamic> _withPending(String sample, int count) {
  final me = sheet.tableOf(
    sheet.recordedMe(sample),
    add: 5,
    rename: sheet.longNames,
  );
  final self = me['player_id'];
  final players = (me['players'] as List).cast<Map<String, dynamic>>();
  final others = [
    for (final p in players)
      if (p['player_id'] != self) p['display_name'] as String,
  ];
  final selfName = players.firstWhere(
    (p) => p['player_id'] == self,
  )['display_name'];
  final pending = switch (count) {
    0 => <String>{},
    1 => {others.first},
    _ => {selfName as String, ...others.skip(1).take(count - 1)},
  };
  return sheet.pendingOnly(me, pending);
}

Future<Rect> _boardOf(
  WidgetTester tester,
  Map<String, dynamic> me,
  double textScale,
) async {
  final shell = await ShellSetup.pump(tester, me, textScale: textScale);
  await shell.settle(tester);
  final board = find.byWidgetPredicate(
    (w) => w is ChangePart && w.name == ScreenPart.board,
  );
  final rect = tester.getRect(board);
  await shell.close(tester);
  return rect;
}

void main() {
  // The tags keep one room all through a stage, the room of the whole
  // table, so the board above them never moves as players finish.
  const screens = {
    '04': ['me_look_stage', 'me_look_ready'],
    '08': ['me_discussion_choose_seer', 'me_talk_ready'],
    '09': ['me_voting_unpicked', 'me_voting_locked'],
  };
  for (final MapEntry(key: screen, value: samples) in screens.entries) {
    for (final textScale in [1.0, 1.6]) {
      testWidgets('$screen at text x$textScale: the board stays put with 0, '
          '1 and 9 still to go, before and after this phone is done', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final rects = <String, Rect>{};
        for (final sample in samples) {
          for (final count in [0, 1, 9]) {
            rects['$sample, $count to go'] = await _boardOf(
              tester,
              _withPending(sample, count),
              textScale,
            );
          }
        }
        final first = rects.values.first;
        for (final MapEntry(:key, :value) in rects.entries) {
          expect(value, first, reason: '$key: ${rects.keys.first} was $first');
        }
      });
    }
  }

  testWidgets('04 at 360x640: five players\' tags take no more room than the '
      'button and the pips, so the card keeps its room', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final textScale in [1.0, 1.3]) {
      final shell = await ShellSetup.pump(
        tester,
        sheet.pendingOnly(sheet.recordedMe('me_look_ready'), {sheet.esme.name}),
        textScale: textScale,
      );
      await shell.settle(tester);
      final pending = find.byType(PendingNames);
      final tags = find.descendant(of: pending, matching: find.byType(Wrap));
      final button = find.ancestor(
        of: find.byType(PrimaryButton),
        matching: find.byType(Column),
      );
      expect(
        tester.getSize(tags.first).height,
        lessThanOrEqualTo(tester.getSize(button.first).height),
        reason: 'text x$textScale',
      );
      await shell.close(tester);
    }
  });

  testWidgets('09 at ten with long names at 360x640: one line of tags, each '
      'its sigil alone, so the vote rows keep their room', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final textScale in [1.0, 1.6]) {
      final shell = await ShellSetup.pump(
        tester,
        _withPending('me_voting_locked', 1),
        textScale: textScale,
      );
      await shell.settle(tester);
      final tags = find.descendant(
        of: find.byType(PendingNames),
        matching: find.byType(NameTag),
      );
      expect(tags, findsNWidgets(10));
      final tops = {
        for (final tag in tags.evaluate())
          tester.getTopLeft(find.byWidget(tag.widget)).dy,
      };
      expect(tops, hasLength(1), reason: 'text x$textScale');
      expect(
        tester.widgetList<NameTag>(tags).every((tag) => !tag.named),
        isTrue,
      );
      await shell.close(tester);
    }
  });
}
