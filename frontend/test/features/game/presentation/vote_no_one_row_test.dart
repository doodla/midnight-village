// 09: "No one" is a choice like any other (first-time play spec, 09): a name's
// paper and ink, a rope on the sigil's dark disc, a little more air over it;
// with every friend's hourglass gone it still does not read as one more.

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/coiled_rope.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/paper_mark.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/design_system/primitives/player_token.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';

import '../../../helpers/component_sheet.dart' show learnedOverrides;
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;

final _names = [for (final (name, _) in sheet.tenNames) name];

/// Ten long names voting, [pending] still to vote.
Future<void> _show(WidgetTester tester, Iterable<String> pending) async {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final me = GameMe.fromJson(
    sheet.pendingOnly(
      sheet.tenLong(sheet.recordedMe('me_voting_unpicked')),
      pending.toSet(),
    ),
  );
  await pumpSkinned(
    tester,
    ProviderScope(
      overrides: learnedOverrides({...Cue.values}),
      child: VoteView(
        me: me,
        pick: null,
        clock: null,
        onPick: (_) {},
        onLock: (_) {},
      ),
    ),
  );
  await tester.pumpAndSettle();
}

final _rows = find.byType(VoteSlip);
Finder _in(Finder row, Type type) =>
    find.descendant(of: row, matching: find.byType(type));

Rect _paper(WidgetTester tester, Finder row) =>
    tester.getRect(_in(row, PaperPiece));

void main() {
  testWidgets('its paper, its ink and its disc are a name\'s; on the disc is '
      'the rope', (tester) async {
    await _show(tester, _names);
    final friend = _rows.first;
    final noOne = _rows.last;
    expect(tester.widget<VoteSlip>(noOne).noOne, isTrue);
    PaperPiece paper(Finder row) => tester.widget(_in(row, PaperPiece));
    expect(paper(noOne).part, paper(friend).part);
    expect(paper(noOne).fill, paper(friend).fill);
    Color? ink(Finder row, String words) => tester
        .widget<Text>(find.descendant(of: row, matching: find.text(words)))
        .style!
        .color;
    final name = tester.widget<VoteSlip>(friend).name;
    expect(ink(noOne, VoteCopy.noOne), ink(friend, name));
    final disc = _in(noOne, PlayerToken);
    expect(tester.getSize(disc), tester.getSize(_in(friend, PlayerToken)));
    final rope = tester.getRect(_in(noOne, CoiledRope));
    expect(tester.getRect(disc).intersect(rope), rope, reason: 'on the disc');
    expect(_in(friend, CoiledRope), findsNothing);
  });

  testWidgets('more air over it than between friends, and never an hourglass, '
      'with everyone still to vote or with all nine friends done', (
    tester,
  ) async {
    for (final pending in [
      _names,
      [_names.first],
    ]) {
      await _show(tester, pending);
      final count = _rows.evaluate().length;
      expect(count, _names.length, reason: 'nine friends and No one');
      final gaps = [
        for (var i = 1; i < count; i++)
          _paper(tester, _rows.at(i)).top -
              _paper(tester, _rows.at(i - 1)).bottom,
      ];
      final between = gaps.take(gaps.length - 1);
      for (final gap in between) {
        expect(gap, closeTo(between.first, 0.01));
        expect(gaps.last, greaterThan(gap + 4));
      }
      expect(_in(_rows.last, WaitingMark), findsNothing);
      final waited = [
        for (var i = 0; i < count - 1; i++)
          if (tester.widget<VoteSlip>(_rows.at(i)) case final slip
              when slip.state == TagState.pending)
            slip.name,
      ];
      expect(waited, pending.where((name) => name != _names.first));
    }
  });
}
