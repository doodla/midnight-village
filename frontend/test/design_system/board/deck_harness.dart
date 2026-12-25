import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/features/lobby/domain/lobby_state.dart';
import 'package:midnight_village/features/lobby/presentation/deck_screen.dart';

import '../../helpers/pump_skinned.dart';
import '../../helpers/table_setup.dart';

/// The states 03's board is looked at in.
final deckStates = <(String, DeckHarness Function())>[
  ('any', () => DeckHarness(v2Lobby('detail_auto_deck_5'))),
  ('seats-8', () => DeckHarness(v2Lobby('detail_seats_8_four_here'))),
  ('chaos', () => DeckHarness(v2Lobby('detail_auto_deck_9'))),
  ('own-short', () => DeckHarness(v2Lobby('detail_custom_deck_short'))),
  (
    'practice',
    () => DeckHarness(v2Lobby('detail_practice_guest', asRecorded: true)),
  ),
  ('not-sent', () => DeckHarness(v2Lobby('detail_auto_deck_5'), notSent: true)),
  ('times', () => DeckHarness(v2Lobby('detail_auto_deck_5'), times: true)),
  (
    'times-doppelganger',
    () => DeckHarness(v2Lobby('detail_auto_deck_9'), times: true),
  ),
  (
    'own-short-x2',
    () => DeckHarness(v2Lobby('detail_custom_deck_short'), textScale: 2),
  ),
  (
    'times-x2',
    () => DeckHarness(v2Lobby('detail_auto_deck_9'), times: true, textScale: 2),
  ),
];

/// 03 on the painted board, drawn from a recorded lobby.
class DeckHarness {
  DeckHarness(
    this.body, {
    this.times = false,
    this.notSent = false,
    this.still = false,
    this.textScale = 1,
  });

  final Map<String, dynamic> body;
  final bool times;
  final bool notSent;
  final bool still;
  final double textScale;

  /// What was asked for, in order.
  final asked = <String>[];

  LobbyState get lobby =>
      LobbyState.fromJson(body).copyWith(changesNotSent: notSent);

  Widget build() => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: skinTheme(skinsUnderTest.values.first),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: still,
        textScaler: TextScaler.linear(textScale),
      ),
      child: child!,
    ),
    home: view(),
  );

  /// The screen alone.
  Widget view() => DeckView(
    bold: true,
    startsAtTimes: times,
    lobby: lobby,
    onSeats: (n) => asked.add('seats $n'),
    onChip: (chip) => asked.add('chip ${chip.name}'),
    onDeck: (roles, {seats}) => asked.add('deck $roles'),
    onLength: (length, seconds) => asked.add('${length.name} $seconds'),
    onPracticeSwitch: () => asked.add('practice'),
    onRetry: () => asked.add('retry'),
    onUse: () => asked.add('done'),
  );

  /// The board up, every picture of it unpacked and drawn.
  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(411, 915),
    double ratio = 1,
  }) async {
    tester.view.physicalSize = size * ratio;
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(build());
    await drawn(tester);
  }

  /// Until the board's pictures are unpacked and it is up.
  static Future<void> drawn(WidgetTester tester) async {
    for (var i = 0; i < 16; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
  }
}
