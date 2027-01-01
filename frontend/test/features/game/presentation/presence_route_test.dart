import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';
import 'package:midnight_village/features/game/presentation/table_screen.dart';

import '../../../helpers/game_events.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';

void main() {
  testWidgets('a new socket view advances the route between presence events', (
    tester,
  ) async {
    final talk = recordedMe('me_talk_ready');
    final vote = recordedMe('me_voting_unpicked');
    final s = await ShellSetup.pump(
      tester,
      talk,
      learned: Cue.values.toSet(),
      disableAnimations: true,
      before: (s) => s.answerNightResultsSeen(),
    );
    await s.settle(tester);
    expect(find.byType(TalkScreen), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TableShell)),
      listen: false,
    );
    final game = liveGameProvider(s.gameId);
    final routes = <AppScreen?>[];
    final sub = container.listen(
      tableScreenProvider.select((reading) => reading.value?.screen),
      (_, screen) => routes.add(screen),
      fireImmediately: true,
    );
    final fetched = s.meFetches;
    Future<void> presence(bool connected) async {
      s.ws.addServerEvent(
        GameEvents.playerPresence(playerId: sheet.ben.id, connected: connected),
      );
      await tester.pump();
      await tester.pump();
      expect(
        container.read(game).requireValue.presence[sheet.ben.id],
        connected,
      );
    }

    try {
      await presence(false);
      expect(routes, [AppScreen.talk]);
      // The table still reports talk. Only this player's socket opens 09.
      s.ws.addServerEvent(GameEvents.ownView(vote));
      await s.settle(tester);
      expect(find.byType(VoteScreen), findsOneWidget);
      expect(find.byType(TalkScreen), findsNothing);
      expect(routes, [AppScreen.talk, AppScreen.vote]);
      await presence(true);
      // A delayed packet from the previous stage must not reopen 08.
      s.ws.addServerEvent(GameEvents.ownView(talk));
      await s.settle(tester);
      expect(routes, [AppScreen.talk, AppScreen.vote]);
      expect(container.read(game).requireValue.server.stage, vote['stage']);
      expect(find.text('0 of 5 voted'), findsOneWidget);
      expect(s.meFetches, fetched);
    } finally {
      sub.close();
      await s.close(tester);
    }
  });
}
