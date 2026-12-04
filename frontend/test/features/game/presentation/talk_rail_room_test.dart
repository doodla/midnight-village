// The deck's portraits outrank the night rail (#340; the owner, 28 November
// 2026: "The images are all gone dude"). Every `/me/` the server recorded in
// the talk, on every phone of the sweep at every text size: at rest the rail
// is drawn exactly where its width costs no pile the portrait the board's
// whole width draws; held, it is drawn, where it stands at rest.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/primitives/deck_pile.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/night_rail.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';

import '../../../helpers/component_sheet.dart' show learnedOverrides;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/screen_sweep.dart'
    show sizeLabel, sweepScales, sweepSizes;

List<String> get _talks => [
  for (final sample in ContractSamples.index)
    if (sample.path == '/onuw/games/{game_id}/me/' &&
        ContractSamples.map(sample.name)['phase'] == 'discussion')
      sample.name,
];

final _railedAtRest = <bool>{};

bool _wordsAlone(WidgetTester tester) =>
    tester.widgetList<DeckPile>(find.byType(DeckPile)).any((p) => p.nameOnly);

void main() {
  for (final name in _talks) {
    testWidgets('$name: the rail at rest only where it costs no portrait; '
        'held, always, in its place', (tester) async {
      final me = GameMe.fromJson(ContractSamples.map(name));
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.devicePixelRatio = 1;
      for (final size in sweepSizes) {
        for (final scale in sweepScales) {
          final at = '$name on a phone ${sizeLabel(size)}, text x$scale';
          tester.view.physicalSize = size;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await pumpSkinned(
            tester,
            ProviderScope(
              overrides: learnedOverrides({...Cue.values}),
              child: TalkView(
                me: me,
                clock: Countdown.held(192),
                onReady: () {},
              ),
            ),
          );
          await tester.pumpAndSettle();
          final rails = find.byType(NightRail);
          final board = tester.getRect(find.byType(SquareBoard));
          final railed =
              rails.evaluate().isNotEmpty && tester.getSize(rails).width > 0;
          final restRail = railed ? tester.getRect(rails) : null;
          final words = _wordsAlone(tester);
          final scaler = MediaQuery.textScalerOf(
            tester.element(find.byType(SquareBoard)),
          );

          final finger = await tester.startGesture(
            tester.getCenter(find.byType(SealedNote)),
          );
          await tester.pump(HoldToReveal.holdDelay);
          await tester.pump(HoldToReveal.revealedAfter);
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
                  child: SquareBoard(
                    deck: me.deck,
                    seats: me.seats,
                    you: me.playerId,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          _railedAtRest.add(railed);
          final otherWords = _wordsAlone(tester);
          final (narrow, whole) = railed
              ? (words, otherWords)
              : (otherWords, words);
          expect(
            railed,
            !narrow || whole,
            reason: railed
                ? '$at: the rail is drawn at rest and its piles are words '
                      'alone, where the whole width draws their portraits'
                : '$at: no rail at rest, though the piles keep their '
                      'portraits beside it (or have none without it)',
          );
        }
      }
    });
  }

  test('the recorded talks drew the rail at rest and gave it up', () {
    expect(_railedAtRest, {true, false});
  });
}
