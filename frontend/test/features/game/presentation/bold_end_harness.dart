import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/board/board_host.dart';
import 'package:midnight_village/design_system/primitives/pending.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/presentation/end/bold_end_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_foot.dart'
    show EndAct;

import '../../../design_system/board/bold_harness.dart' show HeardBundle;
import '../../../helpers/pump_skinned.dart';
import '../domain/end_bold_cases.dart';

/// The still end on the painted board, on a phone of one [game].
class BoldEndHarness {
  BoldEndHarness(
    this.game, {
    String? viewer,
    this.host = true,
    this.hostName,
    this.textScale = 1,
    this.inset = 0,
    this.marks = const EndMarks(),
    this.newGame = false,
    this.busy,
    this.failure,
    this.settings = false,
  }) : viewer =
           viewer ?? (game.names.contains('Eve') ? 'Eve' : game.names.last);

  final EndCase game;
  final String viewer;
  final bool host;

  /// A guest's host.
  final String? hostName;
  final double textScale;
  final double inset;
  EndMarks marks;
  bool newGame;
  EndAct? busy;
  RequestFailure? failure;
  final bool settings;

  final asked = HeardBundle();

  /// What was tapped, in order.
  final taps = <String>[];
  late final GameOutcome outcome = game.outcome;

  Widget build() => DefaultAssetBundle(
    bundle: asked,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: skinTheme(skinsUnderTest.values.first),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          padding: EdgeInsets.only(top: inset),
          textScaler: TextScaler.linear(textScale),
        ),
        child: BoardHost(child: child!),
      ),
      home: BoldEndView(
        outcome: outcome,
        viewerId: game.idOf(viewer),
        isHost: host,
        hostName: hostName,
        marks: marks,
        newGame: newGame,
        busy: busy,
        failure: failure,
        onTryAgain: () => taps.add('try again'),
        onPlayAgain: () => taps.add('play again'),
        onLeave: () => taps.add('leave'),
        onMark: () => taps.add('mark'),
        onStory: (open) => taps.add('story $open'),
        onSettings: settings ? () => taps.add('settings') : null,
      ),
    ),
  );

  Future<void> pump(
    WidgetTester tester, {
    required Size size,
    double ratio = 1,
    bool pictures = false,
  }) async {
    tester.view.physicalSize = size * ratio;
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(build());
    if (pictures) await _unpack(tester);
    await tester.pump();
  }

  /// Pictures are read for real, which the test clock never waits for.
  Future<void> _unpack(WidgetTester tester) async {
    bool reading() => tester.binding.imageCache.pendingImageCount > 0;
    for (var i = 0; i < 12 || (i < 200 && reading()); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
    }
  }
}

/// A made-up end; [votes] by place, null for no one and -1 for none given.
EndCase boldTable(
  List<String> names, {
  required List<String> roles,
  required List<int?> votes,
  List<int> hanged = const [],
  List<int> shot = const [],
  List<String> teams = const ['village'],
  required List<int> winners,
}) => EndCase({
  'case': 'made up',
  'cards at the end': {for (final (i, name) in names.indexed) name: roles[i]},
  'votes': {
    for (final (i, name) in names.indexed)
      name: switch (votes[i]) {
        null => 'no one',
        -1 => 'gave none',
        final int at => names[at],
      },
  },
  'hanged': [for (final i in hanged) names[i]],
  'shot by the Hunter': [for (final i in shot) names[i]],
  'winners': [for (final i in winners) names[i]],
  'teams that win': teams,
});

const boldNames = [
  'Bea', 'Dev', 'Eli', 'Ann', 'Jun', 'Ida', 'Gus', 'Hal', 'Cleo', 'Eve', //
];

/// Twenty letters each, with and without a place to break.
const longBoldNames = [
  'Christopherson Smith', 'Wolfeschlegelsteinha', 'Maximiliana Oldfield', //
  'Bartholomew-Jamesons', 'Alexandrina Victoria', 'Featherstonehaughton',
  'Anna Maria Lindgrens', 'Montgomery Fairchild', 'Konstantinopolitans',
  'Persephone Blackwood',
];

const _roles = [
  'villager', 'mason', 'troublemaker', 'werewolf', 'hunter', 'insomniac', //
  'minion', 'mason', 'robber', 'seer',
];

/// [count] friends: the Werewolf and the Hunter hanged, the Hunter's shot, and
/// a vote of every kind.
EndCase boldTableOf(int count, {List<String> names = boldNames}) {
  final last = count - 1;
  final wolf = count > 3 ? 3 : 0;
  final hunter = count > 4 ? 4 : null;
  final shot = count > 5 ? 5 : null;
  return boldTable(
    names.take(count).toList(),
    roles: _roles.take(count).toList(),
    votes: [
      for (var i = 0; i < count; i++)
        if (i == wolf)
          1
        else if (i == hunter)
          shot ?? wolf
        else if (i == 2)
          null
        else if (i == 1 || i == last || hunter == null)
          wolf
        else
          i.isEven ? hunter : wolf,
    ],
    hanged: [wolf, ?hunter],
    shot: [?shot],
    winners: [
      for (var i = 0; i < count; i++)
        if (i != wolf && i != 6) i,
    ],
  );
}
