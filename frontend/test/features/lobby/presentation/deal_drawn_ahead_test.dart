import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/perf/effects_ahead.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/features/game/presentation/shell/deal_ahead.dart';
import 'package:midnight_village/features/lobby/domain/lobby_state.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../../helpers/art_decoded.dart';
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/real_wait.dart';
import '../../../helpers/table_setup.dart';

// 02 draws the deal ahead only while the table stands ready to deal
// (`EffectsAhead`); what is drawn is the deal with the app's own pieces.

Size _sizeOf(ui.Image image) =>
    Size(image.width.toDouble(), image.height.toDouble());

/// The mean red, green and blue of [part] of [image].
Future<List<int>> _mean(ui.Image image, Rect part) async {
  final bytes = (await image.toByteData())!;
  final sums = [0, 0, 0];
  var dots = 0;
  for (var y = part.top.ceil(); y < part.bottom.floor(); y++) {
    for (var x = part.left.ceil(); x < part.right.floor(); x++) {
      for (var c = 0; c < 3; c++) {
        sums[c] += bytes.getUint8((y * image.width + x) * 4 + c);
      }
      dots++;
    }
  }
  return [for (final sum in sums) sum ~/ dots];
}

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

  testWidgets('each moment is drawn as the deal looks when it runs to there', (
    tester,
  ) async {
    final lobby = LobbyState.fromJson(v2Lobby('detail_auto_deck_5'));
    final view = AtTableView(lobby: lobby, viewerId: lobby.hostId);
    EffectsAhead.forget();
    var moments = <double>[];
    final ahead = <ui.Image>[];
    Widget deal(Animation<double> clock) =>
        DealAhead(clock: clock, table: view, player: lobby.players.first);
    await pumpSkinned(
      tester,
      ProviderScope(
        child: Builder(
          builder: (context) => EffectsAhead(
            ready: true,
            supported: true,
            moments: moments = DealAhead.moments(context),
            draw: (image) async => ahead.add(image.clone()),
            scene: (context, clock) => deal(clock),
            child: view,
          ),
        ),
      ),
    );
    await loadPictures(tester);
    await tester.pumpAndSettle();
    final all = moments.length * EffectsAhead.pieces;
    for (var i = 0; i < 80 && ahead.length < all; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await untilReal(
        tester,
        () => PaintingBinding.instance.imageCache.pendingImageCount == 0,
        what: 'the pictures of what is off the page',
      );
    }
    expect(ahead, hasLength(all));

    final clock = AnimationController(
      vsync: tester,
      duration: Motion.nightfall,
    );
    addTearDown(clock.dispose);
    final page = GlobalKey();
    await pumpSkinned(
      tester,
      ProviderScope(
        child: RepaintBoundary(key: page, child: deal(clock)),
      ),
    );
    await loadPictures(tester);
    for (final (m, moment) in moments.indexed) {
      clock.value = moment;
      await tester.pump();
      final image =
          (page.currentContext!.findRenderObject()! as RenderRepaintBoundary)
              .toImageSync();
      final piece = Size(
        image.width / EffectsAhead.across,
        image.height / EffectsAhead.down,
      );
      for (var i = 0; i < EffectsAhead.pieces; i++) {
        final at = Offset(
          i % EffectsAhead.across * piece.width,
          i ~/ EffectsAhead.across * piece.height,
        );
        final now = (await tester.runAsync(() => _mean(image, at & piece)))!;
        final drawn = ahead[m * EffectsAhead.pieces + i];
        final then = (await tester.runAsync(
          () => _mean(drawn, Offset.zero & _sizeOf(drawn)),
        ))!;
        drawn.dispose();
        // The table's own button still shows here: only a running clock has it
        // turn into the one of 04.
        if (moment < .5 && at.dy > image.height * .85) continue;
        for (final (c, value) in now.indexed) {
          expect(then[c], closeTo(value, 6), reason: 'at $moment, piece $i');
        }
      }
      image.dispose();
    }
  });

  testWidgets('drawing it asks the page for no frame', (tester) async {
    final lobby = LobbyState.fromJson(v2Lobby('detail_auto_deck_5'));
    final view = AtTableView(lobby: lobby, viewerId: lobby.hostId);
    EffectsAhead.forget();
    var drawn = 0;
    await pumpSkinned(
      tester,
      ProviderScope(
        child: Builder(
          builder: (context) => EffectsAhead(
            ready: true,
            supported: true,
            moments: DealAhead.moments(context),
            draw: (_) async => drawn++,
            scene: (context, clock) => DealAhead(
              clock: clock,
              table: view,
              player: lobby.players.first,
            ),
            child: view,
          ),
        ),
      ),
    );
    await loadPictures(tester);
    await tester.pumpAndSettle();
    var frames = 0;
    tester.binding.addPersistentFrameCallback((_) => frames++);
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await untilReal(
        tester,
        () => PaintingBinding.instance.imageCache.pendingImageCount == 0,
        what: 'the pictures of what is off the page',
      );
    }
    expect(drawn, 4 * EffectsAhead.pieces);
    expect(frames, 0);
  });
}
