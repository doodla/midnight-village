// The deck's portraits and the players' names outrank the night rail (#340;
// the owner, 28 November 2026: "The images are all gone dude"; a name is never
// cut or hidden). Every `/me/` the server recorded in the talk, on every phone
// of the sweep at every text size: at rest the rail is drawn exactly where
// its width costs no pile the portrait the board's whole width draws and
// pushes no name or pile the whole width shows out of view (under the board's
// fade); held, it is drawn, where it stands at rest.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/primitives/deck_pile.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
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

final _railedAtRest = <bool>{};

/// Each phone and text size the rail was drawn at rest on.
final _railedOn = <String>{};

/// How far a part's edge may lie past the view by rounding alone.
const _slack = 0.5;

/// What the board does in view: whether any pile is its words alone, how
/// many name tags and how many piles lie whole inside the board and above
/// the fade over its foot (drawn while more of it is below).
typedef _View = ({bool words, int names, int piles});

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
    names: inView(NameTag),
    piles: inView(DeckPile),
  );
}

void main() {
  for (final MapEntry(key: name, value: json) in _talks.entries) {
    testWidgets('$name: the rail at rest only where it costs no portrait '
        'and hides no name; held, always, in its place', (tester) async {
      final me = GameMe.fromJson(json);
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
          final view = _viewOf(tester);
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
          if (railed) _railedOn.add('${sizeLabel(size)} x$scale');
          final otherView = _viewOf(tester);
          final (narrow, whole) = railed
              ? (view, otherView)
              : (otherView, view);
          final portraits = !narrow.words || whole.words;
          final shown =
              narrow.names >= whole.names && narrow.piles >= whole.piles;
          if (railed) {
            expect(
              portraits,
              isTrue,
              reason:
                  '$at: the rail is drawn at rest and its piles are words '
                  'alone, where the whole width draws their portraits',
            );
            expect(
              narrow.names,
              greaterThanOrEqualTo(whole.names),
              reason:
                  '$at: the rail is drawn at rest and pushes names out of '
                  'view that the whole width shows',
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
              portraits && shown,
              isFalse,
              reason:
                  '$at: no rail at rest, though beside it the piles keep '
                  'their portraits and every name stays in view',
            );
          }
        }
      }
    });
  }

  test('the recorded talks drew the rail at rest and gave it up', () {
    expect(_railedAtRest, {true, false});
  });

  test('a tall phone at text x1 draws the rail at rest', () {
    expect(
      _railedOn,
      contains('${sizeLabel(sweepInsetSize)} x${sweepScales.first}'),
    );
  });
}
