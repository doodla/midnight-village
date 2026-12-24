// The deck's portraits outrank the night rail (#340; 28 November
// 2026: a deck never loses its pictures to make room). Every `/me/` the server
// recorded in the talk, on every phone of the sweep at every text size: at rest
// the rail is drawn exactly where its width costs no pile the portrait the
// board's whole width draws and pushes no pile the whole width shows out of
// view (under the board's fade), and where it is whole over the players' tags
// (they stand pinned under the deck and outrank it too); held, it is drawn,
// where it stands at rest.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/primitives/deck_pile.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/night_rail.dart';
import 'package:midnight_village/design_system/primitives/screen_frame.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';

import '../../../helpers/component_sheet.dart' show learnedOverrides;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/screen_sweep.dart'
    show sizeLabel, sweepInsetSize, sweepScales, sweepSizes;
import '../../../helpers/sheet/sheet_data.dart' as sheet;

/// Every recorded talk, and the catalogue's ten long names (08-talk-10-long).
Map<String, Map<String, dynamic>> get _talks => {
  for (final sample in ContractSamples.index)
    if (sample.path == '/onuw/games/{game_id}/me/' &&
        ContractSamples.map(sample.name)['phase'] == 'discussion')
      sample.name: ContractSamples.map(sample.name),
  '08-talk-10-long': sheet.tableOf(
    sheet.recordedMe('me_discussion_choose_drunk'),
    add: 1,
    rename: sheet.longNames,
  ),
};

/// How far a part's edge may lie past the view by rounding alone.
const _slack = 0.5;

/// What the board does in view: whether any pile is its words alone, and
/// how many piles lie whole inside the board and above the fade over its
/// foot (drawn while more of it is below).
typedef _View = ({bool words, int piles});

_View _viewOf(WidgetTester tester) {
  final square = find.byType(SquareBoard);
  final board = tester.getRect(square);
  final fade = find.descendant(
    of: find.byType(FadingScroll),
    matching: find.byWidgetPredicate(
      (w) => w is Positioned && w.child is IgnorePointer,
    ),
  );
  final foot = fade.evaluate().isEmpty
      ? board.bottom
      : tester.getRect(fade.first).top;
  int inView(Type type) {
    final parts = find.descendant(of: square, matching: find.byType(type));
    return [
          for (var i = 0; i < parts.evaluate().length; i++)
            tester.getRect(parts.at(i)),
        ]
        .where((r) => r.top >= board.top - _slack && r.bottom <= foot + _slack)
        .length;
  }

  return (
    words: tester
        .widgetList<DeckPile>(find.byType(DeckPile))
        .any((p) => p.nameOnly),
    piles: inView(DeckPile),
  );
}

/// [me]'s talk at rest on a phone [size] at text [scale]: whether the rail is
/// drawn.
Future<bool> _railAtRest(
  WidgetTester tester,
  GameMe me,
  Size size,
  double scale,
) async {
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  await pumpSkinned(
    tester,
    ProviderScope(
      overrides: learnedOverrides({...Cue.values}),
      child: TalkView(me: me, clock: Countdown.held(192), onReady: () {}),
    ),
  );
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byType(SealedNote));
  await tester.pumpAndSettle();
  final rails = find.byType(NightRail);
  return rails.evaluate().isNotEmpty && tester.getSize(rails).width > 0;
}

void main() {
  for (final MapEntry(key: name, value: json) in _talks.entries) {
    testWidgets('$name: the rail at rest only where it costs no portrait '
        'and hides no pile; held, always, in its place', (tester) async {
      final me = GameMe.fromJson(json);
      for (final size in sweepSizes) {
        for (final scale in sweepScales) {
          final at = '$name on a phone ${sizeLabel(size)}, text x$scale';
          final railed = await _railAtRest(tester, me, size, scale);
          final rails = find.byType(NightRail);
          final board = tester.getRect(find.byType(SquareBoard));
          final restRail = railed ? tester.getRect(rails) : null;
          final view = _viewOf(tester);
          final square = tester.element(find.byType(SquareBoard));
          final scaler = MediaQuery.textScalerOf(square);
          final least = NightRail.leastHeightOf(square, me.deck);

          final finger = await tester.startGesture(
            tester.getCenter(find.byType(SealedNote)),
          );
          await tester.pump(HoldToReveal.holdDelay);
          await tester.pump(HoldToReveal.flip);
          expect(rails, findsOneWidget, reason: '$at, held: no rail');
          final heldRail = tester.getRect(rails);
          await finger.up();
          await tester.pumpAndSettle();
          if (NightRail.rolesIn(me.deck).isEmpty) {
            expect(heldRail.width, 0, reason: '$at: no role wakes');
            continue;
          }
          expect(
            heldRail,
            restRail ?? heldRail,
            reason: '$at: held, the rail moved',
          );
          expect(
            heldRail.right,
            closeTo(board.right + (railed ? heldRail.width : 0), 0.01),
            reason: "$at: held, the rail is not at the board's right edge",
          );

          final other = railed
              ? board.width + heldRail.width
              : board.width - heldRail.width;
          await pumpSkinned(
            tester,
            Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: scaler),
                child: SizedBox(
                  width: other,
                  height: board.height,
                  child: SquareBoard(deck: me.deck),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final otherView = _viewOf(tester);
          final (narrow, whole) = railed
              ? (view, otherView)
              : (otherView, view);
          final portraits = !narrow.words || whole.words;
          final shown = narrow.piles >= whole.piles;
          if (railed) {
            expect(
              board.height,
              greaterThanOrEqualTo(least),
              reason: '$at: the rail at rest is cut by the tags',
            );
            expect(
              portraits,
              isTrue,
              reason:
                  '$at: the rail is drawn at rest and its piles are words '
                  'alone, where the whole width draws their portraits',
            );
            expect(
              narrow.piles,
              greaterThanOrEqualTo(whole.piles),
              reason:
                  '$at: the rail is drawn at rest and pushes piles out of '
                  'view that the whole width shows',
            );
          } else {
            expect(
              portraits && shown && board.height >= least,
              isFalse,
              reason:
                  '$at: no rail at rest, though beside it the piles keep '
                  'their portraits, every pile stays in view and it is whole '
                  'over the tags',
            );
          }
        }
      }
    });
  }

  // Whether the rail is drawn follows the phone's room, so the recorded talks
  // must show both, each found here and not left by the tests above.
  testWidgets('a tall phone at text x1 draws the rail at rest', (tester) async {
    for (final json in _talks.values) {
      final me = GameMe.fromJson(json);
      if (await _railAtRest(tester, me, sweepInsetSize, sweepScales.first)) {
        return;
      }
    }
    fail('no recorded talk draws the rail at rest there');
  });

  testWidgets('a phone with no room for the rail at rest gives it up', (
    tester,
  ) async {
    for (final json in _talks.values) {
      final me = GameMe.fromJson(json);
      if (NightRail.rolesIn(me.deck).isEmpty) continue;
      for (final size in sweepSizes) {
        for (final scale in sweepScales.reversed) {
          if (!await _railAtRest(tester, me, size, scale)) return;
        }
      }
    }
    fail('every recorded talk draws the rail at rest on every phone');
  });
}
