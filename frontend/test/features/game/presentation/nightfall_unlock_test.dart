import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart' show serverMyTable;
import '../../../helpers/finger.dart';
import '../../../helpers/shell_setup.dart';

const _ms = Duration(milliseconds: 1);

Finder _inCard(Finder found) =>
    find.descendant(of: find.byType(YourCardScreen), matching: found).first;

String _ready(WidgetTester tester) =>
    tester.widget<PrimaryButton>(_inCard(find.byType(PrimaryButton))).label;

Future<ShellSetup> _atTable(WidgetTester tester, Set<Cue> learned) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_look_stage'),
    learned: learned,
  );
  await s.settle(tester);
  final code = s.me['lobby_code'] as String;
  s.answerLobby(code);
  s.answerTable(
    serverMyTable(code: code, isHost: true, gameId: s.gameId, phase: 'results'),
  );
  s.resume();
  await s.settle(tester);
  await s.settle(tester);
  expect(find.byType(AtTableScreen), findsOneWidget);
  s.hearsTheDeal(tester);
  return s;
}

void main() {
  final kicks = <String, void Function(ShellSetup s)>{
    'nothing': (_) {},
    'resume': (s) => s.resume(),
    'socket': (s) {
      s.socket(connected: false);
      s.socket(connected: true);
    },
    'progress': (s) =>
        s.ws.addServerEvent(ContractSamples.map('ws/game/progress_look')),
  };
  for (final MapEntry(key: name, value: kick) in kicks.entries) {
    final late = name == 'nothing' ? 1300 : 0;
    for (final cancelled in [false, true]) {
      final ends = cancelled ? 'is taken back by the browser' : 'lifts';
      testWidgets('through the nightfall, data ${late}ms late, $name 0.3 s '
          'into the hold: a 1.1 s hold that $ends opens Ready', (tester) async {
        final s = await _atTable(tester, const {Cue.hold});
        final held = late > 0
            ? s.http.hold(method: 'GET', path: '/onuw/games/${s.gameId}/me/')
            : null;
        s
          ..answerPost('/ready/', 'game/ready_look')
          ..answerMe(recordedMe('me_look_stage'))
          ..resume();
        final first = held == null
            ? find.byType(YourCardScreen)
            : find.byType(CardWait);
        for (var i = 0; i < 40 && first.evaluate().isEmpty; i++) {
          await tester.pump(_ms * 5);
        }
        if (held != null) {
          await tester.pump(_ms * late);
          held.releaseAll();
          for (
            var i = 0;
            i < 200 && find.byType(YourCardScreen).evaluate().isEmpty;
            i++
          ) {
            await tester.pump(_ms);
          }
        }
        expect(_ready(tester), CardCopy.readyLocked);
        final where = tester.getCenter(_inCard(find.byType(FaceDownCard)));
        const landed = Duration(seconds: 100);
        final finger = TestPointer(7);
        await tester.sendEventToBinding(finger.down(where, timeStamp: landed));
        var t = 0;
        for (; t < 1100; t += 16) {
          if (t >= 300 && t < 316) kick(s);
          await tester.pump(fingerFrame);
        }
        final off = landed + _ms * t;
        await tester.sendEventToBinding(
          cancelled ? finger.cancel(timeStamp: off) : finger.up(timeStamp: off),
        );
        await tester.pump(fingerFrame);
        await tester.pump(fingerFrame);
        expect(_ready(tester), CardCopy.ready);
        await tester.pump(const Duration(seconds: 3));
        expect(_ready(tester), CardCopy.ready);
        await s.close(tester);
      });
    }
  }
}
