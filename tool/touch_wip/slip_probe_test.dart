import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/shell_setup.dart';

const _ms = Duration(milliseconds: 1);

void main() {
  final talk = recordedMe('me_discussion_choose_troublemaker');
  for (final how in ['resume', 'event', 'view', 'view+event', 'event, me late', 'view, table late']) {
    for (final still in [false, true]) {
      for (final after in [150, 250, 350, 420, 480]) {
        testWidgets('$how still:$still $after', (tester) async {
          final s = await ShellSetup.pump(
            tester,
            recordedMe('me_choose_prompt_troublemaker'),
            learned: Cue.values.toSet(),
            disableAnimations: still,
          );
          await s.settle(tester);
          s
            ..answerPost('/action/', 'game/choose_submitted_troublemaker')
            ..answerPost('/ready/', 'game/ready_talk');
          for (final name in ['Cleo', 'Esme']) {
            await pressLikeAFinger(tester, find.text(name).last);
            await tester.pump();
          }
          await tester.pump(_ms * 3000);
          final at = tester.getCenter(find.byType(PrimaryButton).last);
          HeldReplies? held;
          if (how.endsWith('me late')) held = s.http.hold(method: 'GET', path: '/onuw/games/${s.gameId}/me/');
          if (how.endsWith('table late')) held = s.http.hold(method: 'GET', path: '/me/table/');
          s.answerMe(talk);
          if (how == 'resume') s.resume();
          if (how.startsWith('view')) s.ws.addServerEvent(GameEvents.ownView(talk));
          if (how.contains('event')) s.ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion', deadline: talk['deadline'] as String?));
          String seen = '';
          int? first;
          for (var t = 0; t < after; t += 10) {
            await tester.pump(_ms * 10);
            if (t == 100) held?.releaseAll();
            final up = find.byType(TalkScreen).evaluate().isNotEmpty;
            if (up) first ??= t + 10;
          }
          seen = 'talk after $first';
          await pressAtLikeAFinger(tester, at);
          await tester.pump(_ms * 100);
          // ignore: avoid_print
          print('RES $how|$still|$after|$seen|ready ${s.posts('/ready/')} action ${s.posts('/action/')}');
          await s.close(tester);
        });
      }
    }
  }
}
