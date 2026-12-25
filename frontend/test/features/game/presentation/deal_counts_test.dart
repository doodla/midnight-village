// What the deal asks of the phone, held as counts, never as times: the tap on
// "Start the game" to 04's card lying still is the app's heaviest moment.

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/player_row.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/qr_picture.dart';
import 'package:midnight_village/design_system/primitives/screen_frame.dart';
import 'package:midnight_village/design_system/teach/hold_cue.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/live_game_setup.dart' show recordedMe;
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/table_setup.dart';

/// Pictures come over real I/O, one a frame: until [done], or [most] frames.
Future<void> _decodes(
  WidgetTester tester,
  bool Function() done, {
  int most = 100,
}) async {
  for (var i = 0; i < most && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
}

List<Map<String, dynamic>> _players(Map<String, dynamic> lobby) =>
    (lobby['players'] as List).cast<Map<String, dynamic>>();

Future<TableSetup> _aboutToDeal(WidgetTester tester) async {
  // The measured phone: at a rounder one 02 and 04 draw a sigil at one size.
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
  final game = recordedMe('me_look_stage');
  final sigils = {
    for (final seat in (game['players'] as List).cast<Map<String, dynamic>>())
      seat['display_name']: seat['token'],
  };
  // The recorded table and game are two tables: here one, as on the server
  // (a member's sigil is their seat's).
  final lobby = v2Lobby('detail_auto_deck_5');
  for (final player in _players(lobby)) {
    final user = player['user'] as Map<String, dynamic>;
    player['token'] = sigils[user['display_name']];
  }
  final s = await TableSetup.pump(tester, lobby: lobby, viewer: 'Ana');
  s.http.answer(
    'POST',
    '/onuw/lobbies/${s.code}/start/',
    ContractSamples.map('http/game/started_with_look'),
    status: 201,
  );
  s.answerGame(game);
  return s;
}

void main() {
  testWidgets('the deal decodes no sigil: 02 has every tag\'s decoded', (
    tester,
  ) async {
    imageCache
      ..clear()
      ..clearLiveImages();
    final s = await _aboutToDeal(tester);
    await s.settle(tester);
    final others = _players(v2Lobby('detail_auto_deck_5'));
    var held = 0;
    await _decodes(tester, () {
      final now = imageCache.currentSize;
      final still = now == held && imageCache.pendingImageCount == 0;
      held = now;
      return still && now > others.length;
    });
    final before = imageCache.currentSize;

    await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
    await s.settle(tester);
    expect(find.byType(YourCardScreen), findsOneWidget);

    final cold = <Object>[];
    var drawn = 0;
    final sigils = find.descendant(
      of: find.byType(NameTag),
      matching: find.byType(Image),
    );
    for (final element in sigils.evaluate()) {
      final image = element.widget as Image;
      final key = await image.image.obtainKey(
        createLocalImageConfiguration(element),
      );
      drawn++;
      if (!imageCache.statusForKey(key).keepAlive) cold.add(key);
    }
    expect(drawn, others.length - 1, reason: 'the others have a tag each');
    expect(cold, isEmpty, reason: '$before pictures were held at the tap');
    await s.close(tester);
  });

  testWidgets('made ahead, the card\'s face is in no frame of the deal: '
      'first when it is held', (tester) async {
    final s = await _aboutToDeal(tester);
    await s.settle(tester);
    final face = find.byType(HeldFace, skipOffstage: false);
    await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
    var cards = 0;
    for (var at = 0; at < 3000; at += 16) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(face, findsNothing, reason: '$at ms after the tap');
      if (find.byType(HoldToReveal).evaluate().isNotEmpty) cards++;
    }
    expect(cards, isPositive, reason: 'the card lay there, face down');

    final finger = await tester.startGesture(
      tester.getCenter(find.byType(HoldToReveal)),
    );
    await tester.pump(HoldToReveal.holdDelay);
    await tester.pump(HoldToReveal.flip);
    expect(face, findsOneWidget);
    await finger.up();
    await tester.pump(HoldToReveal.flip);
    await tester.pump(HoldToReveal.flip);
    expect(face, findsNothing);
    await s.close(tester);
  });

  testWidgets('a tap on Start and its answer change 02\'s foot alone: '
      'nothing the table shows is built again', (tester) async {
    final s = await _aboutToDeal(tester);
    await s.settle(tester);
    final built = <String>[];
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is PlayerRow || element.widget is QrPicture) {
        built.add('${element.widget.runtimeType}');
      }
    };
    await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
    for (var at = 0; at < 400; at += 16) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    debugOnRebuildDirtyWidget = null;
    expect(find.byType(ScreenFrame), findsNWidgets(2), reason: 'dealt');
    expect(built, isEmpty);
    await tester.pump(Motion.nightfall);
    await s.close(tester);
  });

  testWidgets('with the table folded away and 04 not yet up, neither screen '
      'is painted: only the sky moves', (tester) async {
    final s = await _aboutToDeal(tester);
    await s.settle(tester);
    await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
    await tester.pump();
    for (var at = 0; at < 900; at += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(ScreenFrame), findsNWidgets(2));
    final painted = <String>[];
    debugOnProfilePaint = (o) {
      final at = (o.debugCreator as DebugCreator?)?.element;
      if (!o.isRepaintBoundary &&
          at?.findAncestorWidgetOfExactType<ScreenFrame>() != null &&
          at?.findAncestorWidgetOfExactType<HoldCue>() == null) {
        painted.add('${o.runtimeType}');
      }
    };
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 17));
    }
    debugOnProfilePaint = null;
    expect(painted, isEmpty);
    await tester.pump(Motion.nightfall);
    await s.close(tester);
  });

  testWidgets('while the ring breathes on 04, a frame builds nothing and '
      'paints nothing but the ring', (tester) async {
    final s = await _aboutToDeal(tester);
    await s.settle(tester);
    await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
    for (var at = 0; at < 2800; at += 16) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(
      find.byType(ScreenFrame),
      findsOneWidget,
      reason: 'the deal is over',
    );
    expect(find.byType(HoldCue), findsOneWidget);
    expect(tester.binding.transientCallbackCount, isPositive);

    final painted = <String>[];
    debugOnProfilePaint = (o) {
      final at = (o.debugCreator as DebugCreator?)?.element;
      if (o.isRepaintBoundary ||
          at?.findAncestorWidgetOfExactType<HoldCue>() != null) {
        return;
      }
      painted.add('${o.runtimeType}');
    };
    var built = 0;
    debugOnRebuildDirtyWidget = (_, _) => built++;
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 17));
    }
    debugOnProfilePaint = null;
    debugOnRebuildDirtyWidget = null;
    expect(painted, isEmpty);
    expect(built, 0);
    await s.close(tester);
  });
}
