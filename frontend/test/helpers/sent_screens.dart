// A tap whose answer only the server gives, on every screen that has one (04,
// 06, 08, 09): what its button says at each step, and what on the screen says
// that it is done. A screen that joins [sentScreens] joins every test of them.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/press.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';

import 'component_sheet.dart' show holdDown;
import 'finger.dart';
import 'mock_http_client.dart';
import 'said.dart';
import 'shell_setup.dart';

final sentButton = find.byType(PrimaryButton);
PrimaryButton plaqueOf(WidgetTester tester) =>
    tester.widget<PrimaryButton>(sentButton.last);

/// How far down the button stands.
double downOf(WidgetTester tester) => tester
    .widget<PressLayer>(
      find.descendant(of: sentButton.last, matching: find.byType(PressLayer)),
    )
    .press
    .value;

bool buttonSays(String words) => find
    .descendant(of: sentButton.last, matching: find.text(words))
    .evaluate()
    .isNotEmpty;

/// One screen's own tap: from [me], [reach] brings its button to [words], and
/// [answer] is what the server says when it takes it.
class SentScreen {
  const SentScreen({
    required this.name,
    required this.me,
    required this.reach,
    required this.path,
    required this.answer,
    required this.words,
    required this.spoken,
    required this.under,
    required this.next,
    required this.nextScreen,
    required this.event,
    this.after,
    this.stays = false,
  });

  final String name;
  final String me;
  final Future<void> Function(WidgetTester tester) reach;
  final String path;
  final String answer;
  final String words;
  final String spoken;

  /// The line under "Try again".
  final String under;

  /// `/me/` once the stage has ended without the tap.
  final String next;
  final AppScreen nextScreen;
  final String event;

  /// `/me/` once the server holds the tap.
  final String? after;

  /// Its button stays down once the server has the tap (Ready).
  final bool stays;

  @override
  String toString() => name;
}

Future<void> _seen(WidgetTester tester) async {
  final gesture = await holdDown(tester, find.byType(FaceDownCard));
  await gesture.up();
  await tester.pump();
  await tester.pump(HoldToReveal.flip);
  await tester.pump(HoldToReveal.flip);
}

Future<void> _pickCleo(WidgetTester tester) async {
  await pressLikeAFinger(tester, find.text('Cleo').last);
  await tester.pump(Motion.settle);
  await tester.pump(Motion.settle);
}

const sentScreens = [
  SentScreen(
    name: '04',
    me: 'me_look_stage',
    reach: _seen,
    path: '/ready/',
    answer: 'game/ready_look',
    words: 'Ready',
    spoken: 'Try again, ready',
    under: 'Ready',
    next: 'me_choose_prompt_seer',
    nextScreen: AppScreen.nightBoard,
    event: 'night_window_2',
    after: 'me_look_ready',
    stays: true,
  ),
  SentScreen(
    name: '06',
    me: 'me_choose_prompt_seer',
    reach: _pickCleo,
    path: '/action/',
    answer: 'game/choose_submitted_seer',
    words: 'See Cleo',
    spoken: 'Try again, see Cleo',
    under: 'See Cleo',
    next: 'me_discussion_choose_seer',
    nextScreen: AppScreen.talk,
    event: 'phase_change_discussion',
  ),
  SentScreen(
    name: '08',
    me: 'me_discussion_choose_seer',
    reach: _nothing,
    path: '/ready/',
    answer: 'game/ready_talk',
    words: 'Ready to vote',
    spoken: 'Try again, ready to vote',
    under: 'Ready to vote',
    next: 'me_voting_unpicked',
    nextScreen: AppScreen.vote,
    event: 'phase_change_voting',
    after: 'me_talk_ready',
    stays: true,
  ),
  SentScreen(
    name: '09',
    me: 'me_voting_picked',
    reach: _nothing,
    path: '/vote/',
    answer: 'game/vote_locked',
    words: 'Vote for Cleo',
    spoken: 'Try again, vote for Cleo',
    under: 'Vote for Cleo',
    next: 'me_results',
    nextScreen: AppScreen.end,
    event: 'game_results',
    after: 'me_voting_locked',
  ),
];

Future<void> _nothing(WidgetTester tester) async {}

/// Everything on the screen that says the tap is done.
List<String> doneSigns(WidgetTester tester) => [
  if (plaqueOf(tester).phase case ButtonPhase.done || ButtonPhase.on)
    'the tick: ${plaqueOf(tester).label}',
  for (final row in tester.widgetList<VoteSlip>(find.byType(VoteSlip)))
    if (row.sealed) 'the seal on ${row.name}',
  for (final tag in tester.widgetList<NameTag>(find.byType(NameTag)))
    if (tag.name == 'Ana' && tag.state != TagState.pending) "Ana's own tag",
  for (final text in tester.widgetList<Text>(find.byType(Text)))
    if (text.data case final said?)
      if (RegExp(r'^1 of 5 ').hasMatch(said) || said == NightCopy.chosen) said,
];

final _ownHourglass = find.byWidgetPredicate(
  (w) => w is NameTag && w.name == 'Ana' && w.state == TagState.pending,
);

/// Ana's own hourglass is in the tree, on its way out or not.
bool hourglassDrawn(WidgetTester tester) => _ownHourglass.evaluate().isNotEmpty;

/// The table still waits for Ana: her own hourglass, where the screen has her
/// tag, and not on its way out (a screen reader finds that one no longer).
bool waitedFor(WidgetTester tester) => _ownHourglass.evaluate().any((tag) {
  var goes = false;
  tag.visitAncestorElements((up) {
    goes = switch (up.widget) {
      ExcludeSemantics(:final excluding) => excluding,
      _ => false,
    };
    return !goes;
  });
  return !goes;
});

Future<ShellSetup> openSent(
  WidgetTester tester,
  SentScreen screen, {
  bool still = false,
}) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe(screen.me),
    learned: Cue.values.toSet(),
    disableAnimations: still,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  await screen.reach(tester);
  expect(buttonSays(screen.words), isTrue, reason: 'before the tap');
  return s;
}

HeldReplies holdAnswers(ShellSetup s, SentScreen screen) =>
    s.http.hold(method: 'POST', path: '/onuw/games/${s.gameId}${screen.path}');

void stopHolding(ShellSetup s, SentScreen screen) => s.http.stopHolding(
  method: 'POST',
  path: '/onuw/games/${s.gameId}${screen.path}',
);

/// The tap on its way: down, its own words, nothing done.
void expectHeld(WidgetTester tester, SentScreen screen) {
  expect(downOf(tester), 1, reason: 'down');
  expect(buttonSays(screen.words), isTrue, reason: 'its own words');
  expect(buttonSays(BannerCopy.tryAgain), isFalse);
  expect(doneSigns(tester), isEmpty);
}

void expectLost(WidgetTester tester, SentScreen screen) {
  expect(downOf(tester), closeTo(0, 0.001), reason: 'up');
  expect(buttonSays(BannerCopy.tryAgain), isTrue);
  expect(buttonSays(screen.under), isTrue, reason: 'under it: ${screen.under}');
  expect(said(BannerCopy.notSent), findsNothing, reason: 'no lantern');
  expect(find.bySemanticsLabel(screen.spoken), findsOneWidget);
  expect(doneSigns(tester), isEmpty);
}

void expectDone(WidgetTester tester) {
  expect(plaqueOf(tester).phase, isIn([ButtonPhase.done, ButtonPhase.on]));
  expect(doneSigns(tester), isNotEmpty);
  expect(waitedFor(tester), isFalse);
  expect(find.text(BannerCopy.tryAgain), findsNothing);
}
