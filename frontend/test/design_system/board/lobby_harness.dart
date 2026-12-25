import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/features/lobby/domain/lobby_state.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../helpers/pump_skinned.dart';
import '../../helpers/table_setup.dart';

const _long = {
  'Ana': 'Christopher',
  'Ben': 'Maximiliano',
  'Cleo': 'Rosalind Fairweather',
  'Dev': 'Esmeralda',
  'Esme': 'Bartholomew',
  'Gus': 'Wolfgang Amadeus',
};

/// The states 02's board is looked at in.
final lobbyStates = <(String, LobbyHarness Function())>[
  ('alone', () => LobbyHarness(v2Lobby('created_with_defaults'))),
  ('host-4', () => LobbyHarness(v2Lobby('detail_deck_simple_4'))),
  ('host-9', () => LobbyHarness(v2Lobby('detail_auto_deck_9'))),
  (
    'host-9-long',
    () => LobbyHarness(v2Lobby('detail_auto_deck_9', rename: _long)),
  ),
  ('guest-5', () => LobbyHarness(v2Lobby('detail_auto_deck_5'), guest: true)),
  ('own-deck-short', () => LobbyHarness(v2Lobby('detail_custom_deck_short'))),
  ('seats-8', () => LobbyHarness(v2Lobby('detail_seats_8_four_here'))),
  ('practice', () => LobbyHarness(v2Lobby('detail_practice_guest'))),
  (
    'dropped',
    () => LobbyHarness(v2Lobby('detail_member_dropped', asRecorded: true)),
  ),
  (
    'not-sent',
    () => LobbyHarness(v2Lobby('detail_deck_simple_4'), notSent: true),
  ),
  (
    'host-9-long-x2',
    () => LobbyHarness(
      v2Lobby('detail_auto_deck_9', rename: _long),
      textScale: 2,
    ),
  ),
];

/// 02 on the painted board, drawn from a recorded lobby.
class LobbyHarness {
  LobbyHarness(
    this.body, {
    this.guest = false,
    this.still = false,
    this.textScale = 1,
    this.notSent = false,
  });

  Map<String, dynamic> body;

  /// Seen by the second at the table, else by its host.
  final bool guest;

  /// Reduced motion.
  final bool still;
  final double textScale;
  final bool notSent;

  /// What was tapped, in order.
  final taps = <String>[];

  LobbyState get lobby => LobbyState.fromJson(body);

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
    home: Builder(
      builder: (context) {
        final lobby = this.lobby;
        return AtTableView(
          bold: true,
          lobby: lobby,
          viewerId: guest
              ? lobby.players.firstWhere((p) => p.id != lobby.hostId).id
              : lobby.hostId,
          link: Uri.parse('https://midnight.example/join/${lobby.code}'),
          notSent: notSent,
          onRetry: () => taps.add('retry'),
          onShare: (_) => taps.add('share'),
          onEditDeck: () => taps.add('deck'),
          onPlayWith: (n) => taps.add('play with $n'),
          onDeal: () => taps.add('start'),
          onLeave: () => taps.add('leave'),
          onGoHome: () => taps.add('home'),
        );
      },
    ),
  );

  /// The board up, every picture of it unpacked and drawn, everyone hung up.
  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(411, 915),
    double ratio = 1,
  }) async {
    tester.view.physicalSize = size * ratio;
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(build());
    for (var i = 0; i < 16; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
  }
}
