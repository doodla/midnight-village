import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/faces/reading_time.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/sheet/became_samples.dart';
import '../../../helpers/shell_setup.dart';

/// The Doppelganger's copied role may choose too: that second question comes
/// under the card that says who she is now, and must reach her with nobody
/// touching anything.

const _ms = Duration(milliseconds: 1);
const _second = Duration(seconds: 1);

/// The recorded end of her window, and of the one after it.
final _herEnd = DateTime.parse('2024-03-07T21:24:48Z');

/// Her window 30 s long, as a table may set it: the recorded 10 s leave no
/// room to read in.
Map<String, dynamic> _long(Map<String, dynamic> me) =>
    me..['stage_started_at'] = _herEnd.subtract(_second * 30).toIso8601String();

Finder get _card => find.byType(HeldFace);
Finder _onCard(String words) =>
    find.descendant(of: _card, matching: find.text(words));

NightBoard _board(WidgetTester tester) =>
    tester.widget<NightBoard>(find.byType(NightBoard));
String _title(WidgetTester tester) =>
    tester.widget<ClockBanner>(find.byType(ClockBanner)).title;
int? _clock(WidgetTester tester) => _board(tester).countdown?.secondsNow;
Finder get _button => find.byType(PrimaryButton).last;

Duration _reading(WidgetTester tester) =>
    _board(tester).face.readingTime(TextScaler.noScaling);

/// [time] goes by on the phone's clock too.
Future<void> _wait(WidgetTester tester, ShellSetup s, Duration time) async {
  for (var t = Duration.zero; t < time; t += _ms * 100) {
    s.waited += _ms * 100;
    await tester.pump(_ms * 100);
  }
}

/// Her look sent with [left] of her window to go, not answered yet.
Future<ShellSetup> _looks(
  WidgetTester tester, {
  required Duration left,
  bool still = false,
}) async {
  final s = await ShellSetup.pump(
    tester,
    _long(recordedMe('me_choose_prompt_doppelganger_look')),
    learned: Cue.values.toSet(),
    clock: _herEnd.subtract(left),
    disableAnimations: still,
  );
  await s.settle(tester);
  s.answerPost('/action/', 'game/choose_submitted_doppelganger_look');
  await pressLikeAFinger(tester, find.text('Ben').last);
  await tester.pump();
  return s;
}

/// The look is answered: she is [role] now, and `/me/` asks her next.
Future<ShellSetup> _became(
  WidgetTester tester,
  RoleId role, {
  required Duration left,
  bool still = false,
}) async {
  final s = await _looks(tester, left: left, still: still);
  s.answerMe(_long(lookAnswered(role)));
  await pressLikeAFinger(tester, _button);
  await _wait(tester, s, _ms * 200);
  return s;
}

void _windowTwo(ShellSetup s, Map<String, dynamic> me) {
  s.answerMe(me);
  s.ws
    ..addServerEvent(ContractSamples.map('ws/game/night_window_2_doppelganger'))
    ..addServerEvent(GameEvents.ownView(me));
}

/// The look has just gone out as window 2 opens with [me].
Future<ShellSetup> _tooLate(
  WidgetTester tester,
  Map<String, dynamic> me,
) async {
  final s = await _looks(tester, left: _second);
  s.answerMe(me);
  await pressLikeAFinger(tester, _button);
  s.waited += _second;
  _windowTwo(s, me);
  await _wait(tester, s, _second);
  return s;
}

const _titles = {
  RoleId.seer: NightCopy.seerTitle,
  RoleId.robber: NightCopy.robberTitle,
  RoleId.troublemaker: NightCopy.troublemakerTitle,
  RoleId.drunk: NightCopy.drunkTitle,
};

void main() {
  for (final MapEntry(key: role, value: title) in _titles.entries) {
    for (final still in [false, true]) {
      testWidgets('${role.name}: nobody touches anything, and her card gives '
          'way to the question once it was read (reduce motion: $still)', (
        tester,
      ) async {
        final s = await _became(tester, role, left: _second * 30, still: still);
        final reading = _reading(tester);
        expect(_onCard(NightCopy.youAreNow), findsOneWidget);
        expect(_onCard(role.displayName), findsOneWidget);
        expect(_title(tester), title);
        expect(_clock(tester), greaterThan(25), reason: 'it runs meanwhile');

        await _wait(tester, s, reading - _second);
        expect(_card, findsOneWidget, reason: 'she still reads');
        await _wait(tester, s, _second * 2);
        expect(_card, findsNothing);
        expect(_title(tester), title);
        expect(_clock(tester), greaterThan(10));

        await tester.pump(lateTouch);
        await pressLikeAFinger(tester, find.text(NightCopy.you).last);
        await tester.pump();
        await pressLikeAFinger(tester, _button);
        await tester.pump();
        expect(s.posts('/action/'), 2);
        await s.close(tester);
      });
    }

    testWidgets('${role.name}: with less left than her card takes to read, '
        'the question comes first', (tester) async {
      final s = await _became(tester, role, left: _ms * 1900);
      await tester.pump(_ms * 50);
      expect(_card, findsNothing);
      expect(_title(tester), title);
      expect(_clock(tester), 2);
      await s.close(tester);
    });
  }

  testWidgets('her card never takes more than half of what is left', (
    tester,
  ) async {
    final s = await _became(tester, RoleId.seer, left: _second * 16);
    final left = _clock(tester)!;
    expect(_reading(tester), greaterThan(_second * (left ~/ 2)));
    expect(_card, findsOneWidget);
    for (var i = 0; i < 100 && _card.evaluate().isNotEmpty; i++) {
      await _wait(tester, s, _ms * 100);
    }
    expect(_clock(tester), greaterThanOrEqualTo(left ~/ 2));
    await s.close(tester);
  });

  testWidgets('a window of the recorded 10 s is all the question\'s, and "You" '
      'held still says who she is', (tester) async {
    final s = await _became(tester, RoleId.seer, left: _second * 10);
    expect(_reading(tester), greaterThan(_second * 9));
    expect(_card, findsNothing);
    expect(_clock(tester), greaterThanOrEqualTo(9));
    final finger = await holdDown(
      tester,
      find.ancestor(
        of: find.text(NightCopy.you),
        matching: find.byType(FaceDownCard),
      ),
    );
    expect(_onCard(NightCopy.youAreNow), findsOneWidget);
    expect(_onCard(RoleId.seer.displayName), findsOneWidget);
    await finger.up();
    await s.close(tester);
  });

  testWidgets('a touch brings the question at once', (tester) async {
    final s = await _became(tester, RoleId.seer, left: _second * 30);
    await pressAtLikeAFinger(tester, const Offset(10, 300));
    await s.settle(tester);
    expect(_card, findsNothing);
    expect(_title(tester), NightCopy.seerTitle);
    expect(s.posts('/action/'), 1, reason: 'the touch chose nothing');
    await s.close(tester);
  });

  testWidgets('a screen reader hears the question as the card gives way', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    bool heard() => tester
        .getSemantics(find.bySemanticsLabel(NightCopy.seerTitle))
        .flagsCollection
        .isLiveRegion;
    final s = await _became(tester, RoleId.seer, left: _second * 30);
    expect(heard(), isFalse, reason: 'the card is up');
    await _wait(tester, s, _reading(tester) + _second);
    expect(_card, findsNothing);
    expect(heard(), isTrue);
    semantics.dispose();
    await s.close(tester);
  });

  testWidgets('a page opened again during it shows the question', (
    tester,
  ) async {
    final s = await _became(tester, RoleId.seer, left: _second * 30);
    await tester.pumpWidget(const SizedBox.shrink());
    final again = await ShellSetup.pump(
      tester,
      _long(lookAnswered(RoleId.seer)),
      learned: Cue.values.toSet(),
      clock: _herEnd.subtract(_second * 20),
      sameDevice: true,
    );
    await again.settle(tester);
    expect(_card, findsNothing);
    expect(_title(tester), NightCopy.seerTitle);
    expect(_clock(tester), 20);
    await again.close(tester);
    await s.close(tester);
  });

  for (final slept in [false, true]) {
    testWidgets('her window ends under the card (the phone asleep: $slept): '
        'the board is on the turn that runs, her card says who she is and '
        'what was missed', (tester) async {
      final s = await _became(tester, RoleId.seer, left: _second * 12);
      expect(_card, findsOneWidget);
      final me = herWindowTwo(RoleId.seer, HerTurn.passed);
      if (slept) {
        s
          ..slept = _second * 12
          ..answerMe(me)
          ..resume();
      } else {
        _windowTwo(s, me);
      }
      await _wait(tester, s, _ms * 300);
      expect(_board(tester).prompt.window, 2);
      expect(_title(tester), CommonCopy.nightTitle);
      expect(_clock(tester), greaterThan(15));
      expect(find.text(NightCopy.chosen), findsNothing);
      expect(_onCard(NightCopy.youAreNow), findsOneWidget);
      expect(_onCard(RoleId.seer.displayName), findsOneWidget);
      expect(_onCard(SawCopy.didNothing), findsOneWidget);

      await tester.pump(const Duration(minutes: 2));
      expect(_card, findsOneWidget, reason: 'nothing asks: hers to put away');
      await pressAtLikeAFinger(tester, const Offset(10, 300));
      await s.settle(tester);
      expect(_card, findsNothing);
      expect(find.text(NightCopy.whoIsWithYou), findsOneWidget);
      await tester.pump(const Duration(minutes: 2));
      expect(_card, findsNothing);
      await s.close(tester);
    });
  }

  testWidgets('her window ends on the look itself: the card opens on the '
      'running turn', (tester) async {
    final s = await _tooLate(tester, herWindowTwo(RoleId.seer, HerTurn.passed));
    expect(_title(tester), CommonCopy.nightTitle);
    expect(_clock(tester), greaterThan(15));
    expect(_onCard(NightCopy.youAreNow), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('a copied Werewolf alone is asked in the next window: her card '
      'gives way there too', (tester) async {
    final me = herWindowTwo(RoleId.werewolf, HerTurn.acted);
    me['night_results'] = [(me['night_results'] as List).first];
    final lone = recordedMe('me_choose_prompt_werewolf_lone')['action_prompt'];
    (me['action_prompt'] as Map)
      ..['kind'] = (lone as Map)['kind']
      ..['shapes'] = lone['shapes']
      ..['chooses_left'] = 1;
    final s = await _tooLate(tester, me);
    expect(_title(tester), NightCopy.loneWerewolfTitle);
    expect(_onCard(NightCopy.youAreNow), findsOneWidget);
    await _wait(tester, s, _reading(tester));
    expect(_card, findsNothing);
    expect(_clock(tester), greaterThan(5));
    await s.close(tester);
  });

  testWidgets('a copied Minion has only something to see: her card stays '
      'until a touch', (tester) async {
    final s = await _became(tester, RoleId.minion, left: _second * 30);
    await _wait(tester, s, _second * 15);
    expect(_onCard(NightCopy.youAreNow), findsOneWidget);
    await tester.pump(const Duration(minutes: 2));
    expect(_card, findsOneWidget);
    await s.close(tester);
  });
}
