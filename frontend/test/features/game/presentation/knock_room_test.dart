// 09: the name that is knocked for stands clear of the rows that vote, on
// every phone and text size: a tap meant for the knock never touches a vote.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/press_paint.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/square_foot.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';

import '../../../helpers/component_sheet.dart' show learnedOverrides;
import '../../../helpers/finger.dart';
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/screen_sweep.dart' show sweepScales, sweepSizes;
import '../../../helpers/sheet/sheet_data.dart' as sheet;

GameMe _voted(String last, {required bool ten}) {
  final me = sheet.recordedMe('me_voting_locked');
  return GameMe.fromJson(
    sheet.pendingOnly(ten ? sheet.tenLong(me) : me, {last}),
  );
}

void main() {
  for (final size in sweepSizes) {
    for (final scale in sweepScales) {
      for (final ten in [false, true]) {
        testWidgets('${size.width.round()}x${size.height.round()} at text '
            'x$scale, ${ten ? 'ten' : 'five'}: a tap anywhere on the last '
            'name knocks, and no row is near it', (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final you = _voted('', ten: ten);
          final last = you.seats.lastWhere((s) => s.id != you.playerId).name;
          final heard = <String>[];
          await pumpSkinned(
            tester,
            ProviderScope(
              overrides: learnedOverrides({...Cue.values}),
              child: VoteView(
                me: _voted(last, ten: ten),
                pick: you.myVote?.choice,
                clock: null,
                onPick: (_) => heard.add('vote'),
                onLock: (_) => heard.add('vote'),
                onKnock: () => heard.add('knock'),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final tag = tester.getRect(
            find.descendant(
              of: find.byType(SquareFoot),
              matching: find.byType(NameTag),
            ),
          );
          for (final at in [
            tag.center,
            tag.topLeft + const Offset(3, 3),
            tag.topRight + const Offset(-3, 3),
            tag.bottomLeft + const Offset(3, -3),
            tag.bottomRight + const Offset(-3, -3),
          ]) {
            heard.clear();
            await pressAtLikeAFinger(tester, at);
            await tester.pumpAndSettle();
            expect(heard, ['knock'], reason: '$at of $tag');
          }
          final reach = tester.getSize(
            find
                .ancestor(
                  of: find.descendant(
                    of: find.byType(SquareFoot),
                    matching: find.byType(NameTag),
                  ),
                  matching: find.byType(PressSettle),
                )
                .first,
          );
          expect(reach.height, greaterThanOrEqualTo(48));
          // A finger that lands above the name: still on no row.
          var clear = 0.0;
          while (clear < 60 &&
              !_onARow(tester, tag.topCenter - Offset(0, clear + 1))) {
            clear++;
          }
          expect(clear, greaterThanOrEqualTo(12));
          // Nor on the button under it, which may be the change of a vote.
          final button = tester.getRect(find.byType(PrimaryButton));
          expect(button.top - tag.bottom, greaterThanOrEqualTo(12));
        });
      }
    }
  }
}

bool _onARow(WidgetTester tester, Offset at) {
  final hit = tester.hitTestOnBinding(at).path.map((e) => e.target).toSet();
  return find
      .byType(VoteSlip)
      .evaluate()
      .any((row) => hit.contains(row.renderObject));
}
