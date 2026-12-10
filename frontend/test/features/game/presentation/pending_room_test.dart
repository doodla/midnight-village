import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/features/game/presentation/shell/pending_names.dart';
import 'package:midnight_village/features/game/presentation/shell/tags_by_button.dart';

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

  testWidgets('04 at five on a 360x640 phone: the last tags beside the '
      'button, the rest on one line over it, none on the button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shell = await ShellSetup.pump(
      tester,
      sheet.recordedMe('me_look_stage'),
    );
    await shell.settle(tester);
    final button = tester.getRect(find.byType(PrimaryButton));
    final tags = [
      for (final element in find.byType(NameTag).evaluate())
        tester.getRect(find.byElementPredicate((e) => e == element)),
    ];
    expect(tags, hasLength(5));
    expect(tags.map((t) => t.top.round()).toSet(), hasLength(2));
    final beside = tags.where((t) => t.center.dy > button.top).toList();
    expect(beside, isNotEmpty);
    for (final tag in tags) {
      expect(tag.overlaps(button), isFalse, reason: '$tag on $button');
    }
    for (final tag in beside) {
      expect(tag.right, lessThanOrEqualTo(button.left));
    }
    await shell.close(tester);
  });

  // One size for every tag on a screen: 16 where every name drawn at 16
  // fits, 14 on a phone too short for that, never smaller. 09's board is
  // the shortest at its least (its rows scroll in it), so its tags drop at
  // a larger text.
  for (final MapEntry(key: screen, value: samples) in screens.entries) {
    final short = screen == '09' ? 1.3 : 1.0;
    testWidgets('$screen at ten with long names: every tag at 14 on a '
        '360x640 phone at text x$short, at 16 on a 412x915 one', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      for (final (phone, scale, size) in [
        (const Size(360, 640), short, TagSize.small),
        (const Size(412, 915), 1.0, TagSize.full),
      ]) {
        tester.view.physicalSize = phone;
        final shell = await ShellSetup.pump(
          tester,
          _withPending(samples.last, 9),
          textScale: scale,
        );
        await shell.settle(tester);
        final sizes = tester
            .widgetList<NameTag>(find.byType(NameTag))
            .map((t) => t.size)
            .toSet();
        expect(sizes, {size}, reason: '$phone x$scale');
        await shell.close(tester);
      }
    });
  }

  // Every name still to go is on the screen whole, on any of the three
  // screens at the narrowest phone and the largest text: no tag is a sigil
  // alone, under the foot, off the board or over 04's card. Where the band
  // and body scroll together (too short a phone for the deck and every tag),
  // each is scrolled to, as a finger would.
  for (final MapEntry(key: screen, value: samples) in screens.entries) {
    testWidgets('$screen at ten with long names at 360x640: every name still '
        'to go reached, whole', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final textScale in [1.0, 1.6]) {
        final shell = await ShellSetup.pump(
          tester,
          _withPending(samples.last, 9),
          textScale: textScale,
        );
        await shell.settle(tester);
        Rect part(Object name) => tester.getRect(
          find
              .byWidgetPredicate((w) => w is ChangePart && w.name == name)
              .first,
        );
        final screenRect = Offset.zero & const Size(360, 640);
        final tags = tester.widgetList<NameTag>(
          find.descendant(
            of: find.byWidgetPredicate(
              (w) => w is PendingNames || w is TagsByButton,
            ),
            matching: find.byType(NameTag),
          ),
        );
        expect(tags, hasLength(10), reason: 'text x$textScale');
        final named = tags.where((t) => t.state == TagState.pending).toList();
        expect(named, hasLength(9), reason: 'text x$textScale');
        for (final tag in named) {
          await tester.ensureVisible(find.byWidget(tag));
          await tester.pump();
          final rect = tester.getRect(find.byWidget(tag));
          expect(
            screenRect.intersect(rect),
            rect,
            reason: '${tag.name} at text x$textScale',
          );
          if (screen == '04') {
            expect(
              rect.top,
              greaterThanOrEqualTo(part(ScreenPart.board).bottom),
              reason: '${tag.name} under the card at text x$textScale',
            );
          } else {
            expect(
              rect.bottom,
              lessThanOrEqualTo(part(ScreenPart.foot).top),
              reason: '${tag.name} above the foot at text x$textScale',
            );
            final board = part(ScreenPart.board);
            expect(
              board.intersect(rect),
              rect,
              reason: '${tag.name} on the board at text x$textScale',
            );
          }
        }
        await shell.close(tester);
      }
    });
  }
}
