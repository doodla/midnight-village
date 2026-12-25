// My night (08), opened by a tap or held, where it is taller than its room: a
// finger slides it to its last line and leaves it open there; a plain touch
// puts it away.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/night/night_story.dart';
import 'package:midnight_village/design_system/night/night_story_view.dart';
import 'package:midnight_village/design_system/night/story_slip.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';

import '../../../helpers/component_sheet.dart' show holdDown, learnedOverrides;
import '../../../helpers/finger.dart';
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/sheet/became_samples.dart';
import '../../../helpers/sheet/story_samples.dart';

final _nights = {...allNights, ...joinedNights, ...worstNights};
final _panel = find.byType(MyNightPanel);
final _note = find.byType(SealedNote);

Future<void> _talk(
  WidgetTester tester,
  Map<String, dynamic> me,
  Size size,
  double scale,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(const SizedBox());
  await pumpSkinned(
    tester,
    ProviderScope(
      overrides: learnedOverrides({...Cue.values}),
      child: TalkView(me: GameMe.fromJson(me), clock: null, onReady: () {}),
    ),
  );
  await tester.pump();
  // The longest names put the note under the edge of a page that scrolls.
  await tester.ensureVisible(_note);
  await tester.pump();
}

Future<void> _tap(WidgetTester tester) async {
  await pressLikeAFinger(tester, _note);
  await tester.pump();
  await tester.pump();
  expect(_panel, findsOneWidget);
}

/// How much of the night is still below its room, in every scroll it has.
double _more(WidgetTester tester) => [
  for (final s in tester.stateList<ScrollableState>(
    find.descendant(of: _panel, matching: find.byType(Scrollable)),
  ))
    s.position.maxScrollExtent - s.position.pixels,
].fold(0, (sum, more) => sum + more);

Future<void> _drag(WidgetTester tester, TestGesture finger) async {
  for (var i = 0; i < 20; i++) {
    await finger.moveBy(const Offset(0, -20));
    await tester.pump(fingerFrame);
  }
}

void main() {
  var slid = 0;
  for (final size in const [Size(360, 640), Size(360, 560)]) {
    for (final scale in const [1.0, 2.0]) {
      final at = '${size.width.toInt()}x${size.height.toInt()}, text x$scale';

      testWidgets('$at, a tap: a drag shows every night\'s last line and '
          'leaves it open; a plain touch puts it away', (tester) async {
        for (final MapEntry(key: night, value: me) in _nights.entries) {
          await _talk(tester, me(), size, scale);
          await _tap(tester);
          final spot = tester.getCenter(_panel);
          if (_more(tester) > 0) {
            slid++;
            final finger = await tester.startGesture(spot);
            await tester.pump(fingerFrame);
            await _drag(tester, finger);
            await finger.up();
            await tester.pump();
            await tester.pump();
            expect(_panel, findsOneWidget, reason: night);
            expect(_more(tester), 0, reason: night);
          }
          await pressAtLikeAFinger(tester, spot);
          await tester.pump();
          expect(_panel, findsNothing, reason: night);
        }
      });

      testWidgets('$at, held: the holding finger slides every night to its '
          'last line', (tester) async {
        for (final MapEntry(key: night, value: me) in _nights.entries) {
          await _talk(tester, me(), size, scale);
          final finger = await holdDown(tester, _note);
          await tester.pump();
          expect(_panel, findsOneWidget, reason: night);
          if (_more(tester) > 0) {
            slid++;
            await _drag(tester, finger);
            expect(_panel, findsOneWidget, reason: night);
            expect(_more(tester), 0, reason: night);
          }
          await finger.up();
          await tester.pumpAndSettle();
          expect(_panel, findsNothing, reason: night);
        }
      });
    }
  }

  test('some of them had more to show', () => expect(slid, greaterThan(9)));

  testWidgets('slid, it has its reading time over again, then covers itself; '
      'opened again it starts at its top', (tester) async {
    await _talk(
      tester,
      worstNights['z-minion-three-long']!(),
      const Size(360, 560),
      2,
    );
    await _tap(tester);
    final more = _more(tester);
    expect(more, greaterThan(0));
    var up = Duration.zero;
    const step = Duration(milliseconds: 100);
    while (_panel.evaluate().isNotEmpty) {
      await tester.pump(step);
      up += step;
    }
    await tester.pump(const Duration(seconds: 1));
    await _tap(tester);
    await tester.pump(up - const Duration(seconds: 1));
    final finger = await tester.startGesture(tester.getCenter(_panel));
    await _drag(tester, finger);
    await tester.pump(const Duration(seconds: 2));
    expect(_panel, findsOneWidget, reason: 'the finger keeps it');
    await finger.up();
    await tester.pump(up - const Duration(seconds: 1));
    expect(_panel, findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(_panel, findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await _tap(tester);
    expect(_more(tester), more);
    await pressLikeAFinger(tester, _note);
    await tester.pump();
    expect(_panel, findsNothing, reason: 'a touch beside it covers it');
  });

  testWidgets('the vote comes while a finger slides it: the lift is nothing', (
    tester,
  ) async {
    await _talk(
      tester,
      worstNights['z-minion-three-long']!(),
      const Size(360, 560),
      2,
    );
    await _tap(tester);
    final finger = await tester.startGesture(tester.getCenter(_panel));
    await finger.moveBy(const Offset(0, -40));
    await tester.pump(fingerFrame);
    await tester.pumpWidget(const SizedBox());
    await finger.moveBy(const Offset(0, -40));
    await finger.up();
    await tester.pump(const Duration(minutes: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a night that slides anyway keeps the line that nobody could '
      'swap the card', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final story = NightStory.of(GameMe.fromJson(allNights['minion']!()).report);
    expect(story.wins.mayHaveMoved, isFalse);
    await pumpSkinned(
      tester,
      Center(
        child: SizedBox(
          width: 230,
          height: 180,
          child: NightStoryView(story: story),
        ),
      ),
    );
    final slip = tester.widget<StorySlip>(find.byType(StorySlip));
    expect(slip.whole, isFalse);
    expect(
      find.textContaining(story.wins.since, findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('a touch the phone takes away leaves it open', (tester) async {
    await _talk(
      tester,
      worstNights['z-minion-three-long']!(),
      const Size(360, 560),
      2,
    );
    await _tap(tester);
    await pressAtLikeAFinger(tester, tester.getCenter(_panel), lift: false);
    await tester.pump();
    expect(_panel, findsOneWidget);
    await tester.pump(const Duration(minutes: 2));
    await tester.pump();
    expect(_panel, findsNothing);
  });
}
