import 'dart:ui' show Size;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show Element;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';
import 'package:midnight_village/features/game/presentation/shell/night_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';
import '../../../helpers/still_screen.dart';

void _phone(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

// The samples refer to different players. Follow one other phone both ways.
void _ben(ShellSetup s, {required bool connected}) {
  final event = connected ? 'connected' : 'disconnected';
  s.ws.addServerEvent(
    withValues(ContractSamples.map('ws/game/player_presence_$event'), {
      'player_id': sheet.ben.id,
    }),
  );
}

void main() {
  for (final seats in [6, 8]) {
    for (final (sample, screen) in [
      ('me_choose_prompt_seer', NightScreen),
      ('me_discussion_choose_seer', TalkScreen),
      ('me_voting_unpicked', VoteScreen),
    ]) {
      testWidgets(
        '$screen at $seats seats stays still when another phone reconnects',
        (tester) async {
          _phone(tester);
          final me = recordedMe(sample);
          final s = await ShellSetup.pump(
            tester,
            sheet.tableOf(me, add: seats - (me['players'] as List).length),
            learned: Cue.values.toSet(),
            disableAnimations: true,
            before: (s) {
              if (screen == TalkScreen) s.answerNightResultsSeen();
            },
          );
          await s.settle(tester);
          expect(find.byType(screen), findsOneWidget);
          final shell = tester.element(find.byType(TableShell));
          // Include the shell itself, offstage children and every framework
          // wrapper inside it. The provider scope lives above the table.
          Set<Element> tableElements() {
            final table = <Element>{};
            void collect(Element element) {
              table.add(element);
              element.visitChildren(collect);
            }

            collect(tester.element(find.byType(TableShell)));
            return table;
          }

          final table = tableElements();
          final container = ProviderScope.containerOf(shell, listen: false);
          final game = liveGameProvider(s.gameId);
          final updates = <bool?>[];
          final sub = container.listen(
            game.select((g) => g.value?.presence[sheet.ben.id]),
            (_, connected) => updates.add(connected),
          );
          final reads = s.meFetches;
          try {
            // Drain the socket delivery and the resulting frame without
            // advancing the clock or firing a countdown in either sample.
            final work = await recordWork(() async {
              for (final online in [false, true]) {
                _ben(s, connected: online);
                await tester.pump();
                await tester.pump();
                final live = container.read(game).requireValue;
                expect(live.presence[sheet.ben.id], online);
              }
            });
            final builds = work.rebuilt.where(table.contains).length;
            debugPrint(
              '$screen $seats seats, two presence changes, $builds table '
              'builds, ${work.rebuilt.length} overall, '
              '${work.painted.length} paints',
            );
            expect(updates, [false, true]);
            expect(s.meFetches, reads);
            expect(find.byType(screen), findsOneWidget);
            expect(tableElements(), table);
            expect(builds, 0);
            expect(work.painted, isEmpty);
          } finally {
            sub.close();
            await s.close(tester);
          }
        },
      );
    }
  }

  testWidgets('a real count change after presence updates reaches the vote', (
    tester,
  ) async {
    _phone(tester);
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_voting_unpicked'),
      learned: Cue.values.toSet(),
    );
    await s.settle(tester);
    expect(find.text('0 of 5 voted'), findsOneWidget);
    _ben(s, connected: false);
    await s.settle(tester);
    expect(find.text('0 of 5 voted'), findsOneWidget);
    // Cleo votes while Ben's socket is down. Both still have their seats.
    s.ws.addServerEvent(
      withValues(ContractSamples.map('ws/game/progress_vote'), {
        'pending': [
          for (final seat in sheet.fiveSeats)
            if (seat.id != sheet.cleo.id) seat.id,
        ],
      }),
    );
    await s.settle(tester);
    expect(find.text('1 of 5 voted'), findsOneWidget);
    _ben(s, connected: true);
    await s.settle(tester);
    expect(find.text('1 of 5 voted'), findsOneWidget);
    expect(voteRow(sheet.ben.name), findsOneWidget);
    expect(s.posts('/vote/'), 0);
    await s.close(tester);
  });

  testWidgets('a reconnect preserves a new pick and its pending lock', (
    tester,
  ) async {
    _phone(tester);
    final me = recordedMe('me_voting_unpicked');
    final s = await ShellSetup.pump(tester, me, learned: Cue.values.toSet());
    await s.settle(tester);
    final button = find.byType(PrimaryButton).last;
    VoteSlip cleo() =>
        tester.widget<VoteSlip>(find.widgetWithText(VoteSlip, sheet.cleo.name));
    _ben(s, connected: false);
    await s.settle(tester);
    s.answerPost('/vote/', 'game/vote_repicked');
    await pressLikeAFinger(tester, voteRow(sheet.cleo.name));
    await s.settle(tester);
    expect(cleo().picked, isTrue);
    expect(tester.widget<PrimaryButton>(button).label, 'Vote for Cleo');
    expect(s.posts('/vote/'), 1);
    expect(s.lastBody('/vote/'), containsPair('lock', false));

    final held = s.http.hold(
      method: 'POST',
      path: '/onuw/games/${s.gameId}/vote/',
    );
    s.answerPost('/vote/', 'game/vote_locked');
    await pressLikeAFinger(
      tester,
      button,
      beforeLift: () => _ben(s, connected: true),
    );
    await tester.pump();
    _ben(s, connected: false);
    await tester.pump();
    await tester.pump();
    expect(s.posts('/vote/'), 2);
    final body = s.lastBody('/vote/');
    expect(body, containsPair('lock', true));
    expect(body, containsPair('target_player_id', sheet.cleo.id));
    expect(body, containsPair('stage', me['stage']));
    expect(cleo().picked, isTrue);
    expect(cleo().sealed, isFalse, reason: 'still waiting for the reply');
    held.release();
    await s.settle(tester);
    _ben(s, connected: true);
    await s.settle(tester);
    expect(cleo().sealed, isTrue);
    expect(tester.widget<PrimaryButton>(button).label, '1 of 5 voted');
    expect(s.posts('/vote/'), 2);
    await s.close(tester);
  });
}
