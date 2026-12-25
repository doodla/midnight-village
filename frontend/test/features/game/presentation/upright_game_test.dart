import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/feel/upright_sign.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_rows.dart';

import '../../../helpers/component_sheet.dart' show holdAndLetGo;
import '../../../helpers/finger.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';

const _upright = Size(390, 844);
const _sideways = Size(750, 331);

Future<ShellSetup> _pump(WidgetTester tester, String me) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = _upright;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe(me),
    learned: Cue.values.toSet(),
    upright: true,
  );
  await s.settle(tester);
  return s;
}

Future<void> _turn(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  await tester.pump();
  await tester.pump();
  expect(
    find.byType(UprightSign),
    size == _sideways ? findsOneWidget : findsNothing,
  );
}

Finder get _button => find.byType(PrimaryButton).last;

ButtonPhase _phase(WidgetTester tester) =>
    tester.widget<PrimaryButton>(_button).phase;

void main() {
  testWidgets('04: a held card is let go for good, and a new hold works', (
    tester,
  ) async {
    final s = await _pump(tester, 'me_look_stage');
    Future<TestGesture> hold() async {
      final finger = await tester.startGesture(
        tester.getCenter(find.byType(FaceDownCard)),
      );
      await tester.pump(HoldToReveal.holdDelay);
      await tester.pump(HoldToReveal.flip);
      expect(find.byType(HeldFace), findsOneWidget);
      return finger;
    }

    final old = await hold();
    await _turn(tester, _sideways);
    await s.settle(tester);
    await _turn(tester, _upright);
    await s.settle(tester);
    expect(find.byType(HeldFace), findsNothing, reason: 'let go');
    await old.up();
    await s.settle(tester);
    expect(find.byType(HeldFace), findsNothing, reason: 'the late lift');
    final again = await hold();
    await again.up();
    await s.settle(tester);
    expect(find.byType(HeldFace), findsNothing);
    await s.close(tester);
  });

  testWidgets('04: a Ready on its way as the phone turns is sent once, and '
      'its answer is there on turning back', (tester) async {
    final s = await _pump(tester, 'me_look_stage');
    await holdAndLetGo(tester, find.byType(FaceDownCard));
    s.answerPost('/ready/', 'game/ready_look');
    final held = s.http.hold(
      method: 'POST',
      path: '/onuw/games/${s.gameId}/ready/',
    );
    await pressLikeAFinger(tester, _button);
    await tester.pump();
    expect(s.posts('/ready/'), 1);
    await _turn(tester, _sideways);
    held.release();
    s.answerMe(recordedMe('me_look_ready'));
    await s.settle(tester);
    await _turn(tester, _upright);
    expect(_phase(tester), ButtonPhase.done);
    await s.settle(tester);
    expect(s.posts('/ready/'), 1);
    await s.close(tester);
  });

  testWidgets('a stage that changes while covered is on screen at once on '
      'turning back', (tester) async {
    final s = await _pump(tester, 'me_look_stage');
    await _turn(tester, _sideways);
    s.answerMe(recordedMe('me_voting_unpicked'));
    s.resume();
    await s.settle(tester);
    await tester.pump(const Duration(seconds: 5));
    await _turn(tester, _upright);
    expect(s.screenOn(tester), AppScreen.vote);
    expect(voteRow(sheet.cleo.name).hitTestable(), findsOneWidget);
    expect(find.byType(FaceDownCard).hitTestable(), findsNothing);
    await s.close(tester);
  });

  testWidgets('09: a picked vote is still picked after the turn, not given', (
    tester,
  ) async {
    final s = await _pump(tester, 'me_voting_unpicked');
    s.answerPost('/vote/', 'game/vote_repicked');
    await pressLikeAFinger(tester, voteRow(sheet.cleo.name));
    await s.settle(tester);
    VoteRows rows() => tester.widget<VoteRows>(find.byType(VoteRows));
    final pick = rows().pick;
    expect(pick, isNotNull);
    final sent = s.posts('/vote/');
    await _turn(tester, _sideways);
    await s.settle(tester);
    await _turn(tester, _upright);
    expect(rows().pick, pick);
    expect(_phase(tester), ButtonPhase.ready);
    expect(s.posts('/vote/'), sent, reason: 'the turn sends nothing');
    await s.close(tester);
  });
}
