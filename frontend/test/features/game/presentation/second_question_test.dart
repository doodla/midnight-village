import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/faces/reading_time.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/paper_pin.dart';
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

Finder get _card => find.byType(HeldFace);
Finder _onCard(String words) =>
    find.descendant(of: _card, matching: find.text(words));

NightBoard _board(WidgetTester tester) =>
    tester.widget<NightBoard>(find.byType(NightBoard));
String _title(WidgetTester tester) =>
    tester.widget<ClockBanner>(find.byType(ClockBanner)).title;
Finder get _newRole => find.text(NightCopy.newRole);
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
  double textScale = 1,
}) async {
  final s = await ShellSetup.pump(
    tester,
    roomToRead(recordedMe('me_choose_prompt_doppelganger_look')),
    learned: Cue.values.toSet(),
    clock: herEnd.subtract(left),
    disableAnimations: still,
    textScale: textScale,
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
  double textScale = 1,
}) async {
  final s = await _looks(
    tester,
    left: left,
    still: still,
    textScale: textScale,
  );
  s.answerMe(roomToRead(lookAnswered(role)));
  await pressLikeAFinger(tester, _button);
  await _wait(tester, s, _ms * 200);
  return s;
}

/// Window 2 as it follows her own: recorded in another game, it is 20 s from
/// the end of hers.
Map<String, dynamic> _windowAfter(RoleId role, HerTurn turn) =>
    herWindowTwo(role, turn)
      ..['stage_started_at'] = herEnd.toIso8601String()
      ..['deadline'] = herEnd.add(_second * 20).toIso8601String();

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

  for (final (seconds, opens) in [(14, false), (16, true)]) {
    testWidgets('$seconds s left: her card opens by itself ($opens) only where '
        'reading it leaves the question a third of them', (tester) async {
      final s = await _became(tester, RoleId.seer, left: _second * seconds);
      final reading = _reading(tester);
      expect(reading * 3 <= _second * (seconds - 1) * 2, opens);
      expect(_card, opens ? findsOneWidget : findsNothing);
      if (opens) {
        await _wait(tester, s, reading - _second);
        expect(_card, findsOneWidget, reason: 'its whole reading time');
        await _wait(tester, s, _second * 2);
        expect(_card, findsNothing);
      }
      expect(_newRole, findsOneWidget);
      await s.close(tester);
    });
  }

  testWidgets('her card does not flash up while the question is on its way', (
    tester,
  ) async {
    final s = await _looks(tester, left: _second * 10);
    s.answerMe(roomToRead(lookAnswered(RoleId.seer)));
    final me = s.http.hold(method: 'GET', path: '/onuw/games/${s.gameId}/me/');
    await pressLikeAFinger(tester, _button);
    await _wait(tester, s, _ms * 400);
    expect(_card, findsNothing);
    me.releaseAll();
    await _wait(tester, s, _ms * 100);
    expect(_card, findsNothing);
    expect(_newRole, findsOneWidget);
    await s.close(tester);
  });

  for (final seconds in [10, 12, 30]) {
    testWidgets('$seconds s: a finger holding "You" as the answer comes keeps '
        'her card for as long as it holds', (tester) async {
      final s = await _looks(tester, left: _second * seconds);
      s.answerMe(roomToRead(lookAnswered(RoleId.seer)));
      final post = s.http.hold(
        method: 'POST',
        path: '/onuw/games/${s.gameId}/action/',
      );
      final me = s.http.hold(
        method: 'GET',
        path: '/onuw/games/${s.gameId}/me/',
      );
      await pressLikeAFinger(tester, _button);
      await tester.pump();
      final finger = await holdDown(
        tester,
        find.ancestor(
          of: find.text(NightCopy.you),
          matching: find.byType(FaceDownCard),
        ),
      );
      await _wait(tester, s, _ms * 300);
      post.releaseAll();
      await _wait(tester, s, _ms * 200);
      me.releaseAll();
      await _wait(tester, s, _second * 14);
      expect(_card, findsOneWidget);
      expect(_onCard(NightCopy.youAreNow), findsOneWidget);
      await finger.up();
      await _wait(tester, s, _second);
      expect(_card, findsNothing);
      expect(find.text(NightCopy.chooseCards), findsOneWidget);
      await s.close(tester);
    });
  }

  testWidgets('a copied Drunk who chose nothing is told what she took as the '
      'next window opens', (tester) async {
    final s = await _became(tester, RoleId.drunk, left: _second * 10);
    await _wait(tester, s, _second * 9);
    expect(_card, findsNothing);
    _windowTwo(s, _windowAfter(RoleId.drunk, HerTurn.passed));
    await _wait(tester, s, _second * 2);
    expect(_card, findsOneWidget);
    await s.close(tester);
  });

  testWidgets('a window with 10 s left is all the question\'s, and "You" '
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

  testWidgets('a finger resting on her card keeps it, and as it lifts the card '
      'goes and nothing is picked', (tester) async {
    final s = await _became(tester, RoleId.seer, left: _second * 30);
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Cleo').last),
    );
    await _wait(tester, s, _reading(tester) + _second * 2);
    expect(_card, findsOneWidget);
    await finger.up();
    await _wait(tester, s, _second);
    expect(_card, findsNothing);
    expect(find.text(NightCopy.chooseCards), findsOneWidget);
    expect(s.posts('/action/'), 1);
    await s.close(tester);
  });

  for (final seconds in [10, 30]) {
    testWidgets('$seconds s: a finger down on a name before the question came '
        'picks nothing as it lifts', (tester) async {
      final s = await _looks(tester, left: _second * seconds);
      s.answerMe(roomToRead(lookAnswered(RoleId.seer)));
      final post = s.http.hold(
        method: 'POST',
        path: '/onuw/games/${s.gameId}/action/',
      );
      await pressLikeAFinger(tester, _button);
      await tester.pump();
      final finger = await holdDown(tester, find.text('Cleo').last);
      post.releaseAll();
      await _wait(tester, s, _ms * 600);
      await finger.up();
      await _wait(tester, s, _second);
      expect(_card, seconds == 30 ? findsOneWidget : findsNothing);
      expect(find.text(NightCopy.chooseCards), findsOneWidget);
      expect(s.posts('/action/'), 1);
      await s.close(tester);
    });
  }

  for (final role in _titles.keys) {
    for (final (width, scale) in [(360.0, 1.0), (360.0, 2.0), (411.0, 1.0)]) {
      testWidgets('${role.name}: her new role is said, not named, whole over '
          'the question, at $width, text x$scale', (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = Size(width, 640);
        addTearDown(tester.view.reset);
        final semantics = tester.ensureSemantics();
        final s = await _became(
          tester,
          role,
          left: _second * 20,
          textScale: scale,
        );
        await _wait(tester, s, _second * 11);
        expect(_card, findsNothing);
        final line = _newRole;
        final title = find.text(_titles[role]!);
        final banner = tester.getRect(find.byType(ClockBanner));
        final small = tester.renderObject<RenderParagraph>(line);
        expect(small.textSize.width, lessThanOrEqualTo(small.size.width));
        expect(small.didExceedMaxLines, isFalse);
        expect(
          small.textScaler.scale(small.text.style!.fontSize!),
          greaterThanOrEqualTo(ReadingFloor.caption),
        );
        final clock = tester.getRect(find.byType(ClockFigure));
        for (final words in [line, title]) {
          final at = tester.getRect(words);
          expect(banner.expandToInclude(at), banner);
          expect(at.overlaps(clock), isFalse);
        }
        expect(
          tester.getRect(line).bottom,
          lessThanOrEqualTo(tester.getRect(title).top + 0.5),
        );
        expect(
          find.bySemanticsLabel(
            '${tester.widget<Text>(line).data}. ${_titles[role]}',
          ),
          findsOneWidget,
        );
        expect(find.textContaining(role.displayName), findsNothing);
        expect(
          find.bySemanticsLabel(RegExp(role.displayName)),
          findsNothing,
          reason: 'only the held card names it',
        );
        for (final pin in find.byType(PaperPin).evaluate()) {
          final at = tester.getRect(find.byElementPredicate((e) => e == pin));
          expect(at.overlaps(tester.getRect(line)), isFalse);
        }
        expect(tester.takeException(), isNull);
        semantics.dispose();
        await s.close(tester);
      });
    }
  }

  testWidgets('the small line goes once she chose, and was not on her look', (
    tester,
  ) async {
    final s = await _looks(tester, left: _second * 20);
    expect(tester.widget<ClockBanner>(find.byType(ClockBanner)).over, isNull);
    s.answerMe(roomToRead(lookAnswered(RoleId.drunk)));
    await pressLikeAFinger(tester, _button);
    await _wait(tester, s, _second * 12);
    expect(_newRole, findsOneWidget);
    _windowTwo(s, _windowAfter(RoleId.drunk, HerTurn.acted));
    await _wait(tester, s, _second);
    expect(_newRole, findsNothing);
    await s.close(tester);
  });

  for (final role in ['seer', 'robber', 'villager', 'werewolf_pack']) {
    testWidgets('no small line on the board of a $role', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_choose_prompt_$role'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      expect(tester.widget<ClockBanner>(find.byType(ClockBanner)).over, isNull);
      await s.close(tester);
    });
  }

  testWidgets('a screen reader hears the question once the card is put away', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    bool heard() => tester
        .getSemantics(find.bySemanticsLabel(RegExp('${NightCopy.seerTitle}\$')))
        .flagsCollection
        .isLiveRegion;
    final s = await _became(tester, RoleId.seer, left: _second * 30);
    expect(heard(), isFalse, reason: 'the card is up');
    await _wait(tester, s, _reading(tester) + _second);
    expect(_card, findsOneWidget, reason: 'read aloud: hers to put away');
    await pressAtLikeAFinger(tester, const Offset(10, 300));
    await s.settle(tester);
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
      roomToRead(lookAnswered(RoleId.seer)),
      learned: Cue.values.toSet(),
      clock: herEnd.subtract(_second * 20),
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
      final s = await _became(tester, RoleId.seer, left: _second * 17);
      expect(_card, findsOneWidget);
      final me = _windowAfter(RoleId.seer, HerTurn.passed);
      if (slept) {
        s
          ..slept = _second * 17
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
      expect(find.text(TalkCopy.myNight), findsOneWidget);
      await tester.pump(const Duration(minutes: 2));
      expect(_card, findsNothing);
      await s.close(tester);
    });
  }

  testWidgets('her window ends on the look itself: the card opens on the '
      'running turn', (tester) async {
    final s = await _tooLate(tester, _windowAfter(RoleId.seer, HerTurn.passed));
    expect(_title(tester), CommonCopy.nightTitle);
    expect(_clock(tester), greaterThan(15));
    expect(_onCard(NightCopy.youAreNow), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('a copied Werewolf alone is asked in the next window: her card '
      'gives way there too', (tester) async {
    final me = _windowAfter(RoleId.werewolf, HerTurn.acted);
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
