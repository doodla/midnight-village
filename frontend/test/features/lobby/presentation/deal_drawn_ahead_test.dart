import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/perf/effects_ahead.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/features/game/presentation/shell/deal_ahead.dart';
import 'package:midnight_village/features/lobby/domain/lobby_state.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/table_setup.dart';

// 02 draws the deal ahead only while the table stands ready to deal
// (`EffectsAhead`); what is drawn is the deal with the app's own pieces.

void main() {
  bool ready(WidgetTester tester) =>
      tester.widget<EffectsAhead>(find.byType(EffectsAhead)).ready;

  testWidgets('not before the table can be dealt', (tester) async {
    final alone = await TableSetup.pump(
      tester,
      lobby: v2Lobby('created_with_defaults'),
      viewer: 'Ana',
    );
    expect(ready(tester), isFalse);
    await alone.close(tester);
  });

  testWidgets('it stops with the tap on Start, and goes on when the server '
      'refuses the deal', (tester) async {
    final setup = await TableSetup.pump(
      tester,
      lobby: v2Lobby('detail_auto_deck_5'),
      viewer: 'Ana',
    );
    expect(ready(tester), isTrue);
    final start = '/onuw/lobbies/${setup.code}/start/';
    setup.http.answer(
      'POST',
      start,
      ContractSamples.map('http/game/start_not_waiting'),
      status: 400,
    );
    final answer = setup.http.hold(method: 'POST', path: start);
    await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
    await tester.pump();
    expect(ready(tester), isFalse);

    setup.http.stopHolding(method: 'POST', path: start);
    answer.releaseAll();
    await setup.settle(tester);
    expect(setup.count('POST', start), 1);
    expect(ready(tester), isTrue);
    await setup.close(tester);
  });

  Future<List<double>> dealt(WidgetTester tester, {required bool still}) async {
    final lobby = LobbyState.fromJson(v2Lobby('detail_auto_deck_5'));
    final view = AtTableView(lobby: lobby, viewerId: lobby.hostId);
    var moments = <double>[];
    await pumpSkinned(
      tester,
      ProviderScope(
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: Builder(
              builder: (context) {
                moments = DealAhead.moments(context);
                return DealAhead(
                  clock: AlwaysStoppedAnimation(moments.last),
                  table: view,
                  player: lobby.players.first,
                );
              },
            ),
          ),
        ),
      ),
    );
    return moments;
  }

  testWidgets('the deal drawn is the night falling over this table as 04 '
      'rises, its card face down', (tester) async {
    final moments = await dealt(tester, still: false);
    expect(moments, everyElement(inInclusiveRange(0, 1)));
    expect(moments.length, greaterThan(1));
    expect(find.byType(SkyStage), findsOneWidget);
    expect(find.byType(AtTableView), findsOneWidget);
    expect(find.byType(FaceDownCard), findsOneWidget);
    expect(find.byType(NameTag), findsOneWidget);
  });

  testWidgets('with reduce motion the deal is a cut: only 04 as it stands', (
    tester,
  ) async {
    expect(await dealt(tester, still: true), [1]);
    expect(find.byType(SkyStage), findsNothing);
    expect(find.byType(AtTableView), findsNothing);
    expect(find.byType(FaceDownCard), findsOneWidget);
  });
}
