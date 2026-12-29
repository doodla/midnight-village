import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/primitives/deck_pile.dart';
import 'package:midnight_village/design_system/primitives/night_rail.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_rows.dart';
import 'package:midnight_village/features/game/presentation/shell/waiting_tags.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/pump_skinned.dart';

void main() {
  testWidgets(
    'putting up the same deck keeps the piles, including their order',
    (tester) async {
      Future<List<DeckPile>> show(Map<RoleId, int> deck) async {
        await pumpSkinned(
          tester,
          SizedBox(width: 360, height: 400, child: SquareBoard(deck: deck)),
        );
        return tester.widgetList<DeckPile>(find.byType(DeckPile)).toList();
      }

      const deck = {RoleId.seer: 1, RoleId.werewolf: 2, RoleId.robber: 1};
      final piles = await show(deck);
      expect(piles.map((p) => p.role), deck.keys);
      expect(await show({...deck}), piles);
      final moved = await show(Map.fromEntries(deck.entries.toList().reversed));
      expect(moved.first.role, RoleId.robber);
      final changed = await show({...deck, RoleId.werewolf: 1});
      expect(changed[1].count, 1);
    },
  );

  testWidgets('the rail forgets the private role as soon as the note closes', (
    tester,
  ) async {
    Future<String> show(RoleId? you) async {
      const deck = {RoleId.seer: 1, RoleId.werewolf: 2};
      await pumpSkinned(tester, NightRail(deck: {...deck}, you: you));
      final words = find.bySemanticsLabel(NightRail.spoken(deck, you: you));
      expect(words, findsOneWidget);
      return tester.getSemantics(words).label;
    }

    final public = await show(null);
    final private = await show(RoleId.seer);
    expect(private, isNot(public));
    expect(await show(null), public);
    expect(find.bySemanticsLabel(private), findsNothing);
  });

  testWidgets('remeasure and release a slip when its player changes', (
    tester,
  ) async {
    final picks = <int?>[];
    NightSeat seat(int id, String name, int index) => NightSeat.fromPlayer({
      'player_id': id,
      'seat': index,
      'display_name': name,
      'token': id == 1 ? 'bell' : 'crow',
    });

    Future<int> measured(int ada, int ben) async {
      final before = VoteRows.measured;
      await pumpSkinned(
        tester,
        SizedBox(
          width: 340,
          height: 430,
          child: VoteRows(
            seats: [seat(ada, 'Ada', 1), seat(ben, 'Ben', 2)],
            practice: const {1},
            pick: null,
            sealed: null,
            nudge: false,
            onPick: (choice) => picks.add(choice.playerId),
          ),
        ),
      );
      return VoteRows.measured - before;
    }

    expect(await measured(1, 2), greaterThan(0));
    expect(await measured(1, 2), 0, reason: 'the labels are unchanged');
    final first = find.byType(VoteSlip).first;
    final touch = await tester.startGesture(tester.getCenter(first));
    await tester.pump();
    expect(await measured(2, 1), greaterThan(0));
    await touch.up();
    await tester.pump();
    expect(picks, isEmpty, reason: 'the touch began on a different player');
    await pressLikeAFinger(tester, first);
    await tester.pump();
    expect(picks, [2]);
  });

  testWidgets('the name layout also follows a changed emblem', (tester) async {
    final planner = TagPlanner();
    late BuildContext board;
    await pumpSkinned(
      tester,
      Builder(
        builder: (context) {
          board = context;
          return const SizedBox();
        },
      ),
    );
    NightSeat player(TokenId token) => NightSeat.fromPlayer({
      'player_id': 4,
      'seat': 2,
      'display_name': 'Ada',
      'token': token.name,
    });
    final seats = [player(TokenId.bell)];
    TagPlan plan() =>
        planner.plan(board, seats, most: 18, width: 280, room: 110);
    final first = plan();
    seats[0] = player(TokenId.bell);
    expect(plan(), same(first));
    seats[0] = player(TokenId.crow);
    expect(plan().rows.single.single.token, TokenId.crow);
  });
}
