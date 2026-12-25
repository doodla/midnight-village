// The slip of My night (08, held) on the smallest phones at normal text, on
// every recorded night and the longest names: how the player wins is in view
// without a slide at 360x640; at 360x560 only the last lines may slide, and
// they fade into the slip's own paper. And at 411 a swap is two straight
// arrows between two cards in line, a copy's too.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/night/night_story.dart';
import 'package:midnight_village/design_system/night/night_story_view.dart';
import 'package:midnight_village/design_system/night/story_plan.dart';
import 'package:midnight_village/design_system/night/story_slip.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/design_system/primitives/screen_frame.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/primitives/story_card.dart';
import 'package:midnight_village/design_system/skin/dress_style.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/component_sheet.dart' show holdDown, learnedOverrides;
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/sheet/night_record.dart';
import '../../../helpers/sheet/story_samples.dart';

final _nights = {...allNights, ...worstNights};

Future<NightStory> _hold(
  WidgetTester tester,
  Map<String, dynamic> me,
  Size size, {
  double scale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await pumpSkinned(
    tester,
    ProviderScope(
      overrides: learnedOverrides({...Cue.values}),
      child: TalkView(me: GameMe.fromJson(me), clock: null, onReady: () {}),
    ),
  );
  await tester.pump();
  final finger = await holdDown(tester, find.byType(SealedNote));
  addTearDown(finger.up);
  await tester.pump(const Duration(seconds: 2));
  return tester.widget<StorySlip>(find.byType(StorySlip)).story;
}

List<String> _said(WidgetTester tester) => [
  for (final text in tester.widgetList<RichText>(
    find.descendant(
      of: find.byType(StorySlip),
      matching: find.byType(RichText),
    ),
  ))
    text.text.toPlainText(),
];

/// The words of the slip that are not whole in its window.
List<String> _hidden(WidgetTester tester) {
  final slip = find.byType(StorySlip);
  final scroll = find.descendant(of: slip, matching: find.byType(FadingScroll));
  final window = tester.getRect(scroll.evaluate().isEmpty ? slip : scroll);
  return [
    for (final e
        in find
            .descendant(of: slip, matching: find.byType(RichText))
            .evaluate())
      if (e.renderObject! as RenderBox case final box
          when (box.localToGlobal(Offset.zero) & box.size).bottom >
              window.bottom + 0.5)
        (e.widget as RichText).text.toPlainText(),
  ];
}

/// The fades drawn over the foot of a scroll outside the slip.
List<Rect> _fadesOutside(WidgetTester tester) {
  final slip = tester.getRect(find.byType(StorySlip)).inflate(0.5);
  return [
    for (final fade
        in find
            .descendant(
              of: find.descendant(
                of: find.byType(ScreenFrame),
                matching: find.byType(IgnorePointer),
              ),
              matching: find.byWidgetPredicate(
                (w) => switch (w) {
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(a: 0), Color(a: 1)],
                      ),
                    ),
                  ) =>
                    true,
                  _ => false,
                },
              ),
            )
            .evaluate())
      if (fade.renderObject! as RenderBox case final box)
        if (box.localToGlobal(Offset.zero) & box.size case final rect
            when !slip.contains(rect.topLeft) ||
                !slip.contains(rect.bottomRight))
          rect,
  ];
}

void main() {
  for (final MapEntry(key: night, value: me) in _nights.entries) {
    testWidgets('$night: at 360x640 nothing of the slip slides', (
      tester,
    ) async {
      final story = await _hold(tester, me(), const Size(360, 640));
      expect(_hidden(tester), isEmpty);
      expect(_said(tester), contains(story.wins.since));
      expect(tester.takeException(), isNull);
    });

    testWidgets('$night: at 360x560 only the last lines may slide', (
      tester,
    ) async {
      final story = await _hold(tester, me(), const Size(360, 560));
      final hidden = _hidden(tester);
      final may = {
        if (story.wins.mayHaveMoved) story.wins.since,
        if (story.wins.cases.length > 1) story.wins.cases.last.then,
      };
      expect(may, containsAll(hidden));
      if (story.wins.mayHaveMoved) {
        expect(_said(tester), contains(story.wins.since));
      }
      final fades = tester.widgetList<FadingScroll>(find.byType(FadingScroll));
      if (hidden.isNotEmpty) {
        final context = tester.element(find.byType(StorySlip));
        expect(
          fades.single.fadeTo,
          PaperPiece.fillOf(context, PaperPart.scrap),
        );
        expect(_fadesOutside(tester), isEmpty);
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final (size, scale) in const [
    (Size(411, 844), 1.0),
    (Size(411, 844), 1.6),
    (Size(360, 640), 1.0),
    (Size(360, 640), 1.6),
    (Size(360, 560), 1.0),
    (Size(360, 560), 2.0),
  ]) {
    testWidgets('at ${size.width.toInt()}x${size.height.toInt()}, text $scale: '
        'a new card\'s night action is the first line left out, and never '
        'makes the slip slide', (tester) async {
      var told = 0;
      for (final MapEntry(key: night, value: me) in _nights.entries) {
        if (NightStory.of(NightReport.fromMe(me())).unplayed == null) continue;
        told++;
        await tester.pumpWidget(const SizedBox());
        final story = await _hold(tester, me(), size, scale: scale);
        final whole = _said(tester).first.endsWith(story.unplayed!);
        if (whole) {
          expect(_hidden(tester), isEmpty, reason: night);
        } else {
          expect(_said(tester).join(), isNot(contains(story.unplayed!)));
        }
        if (size.height == 844) expect(whole, isTrue, reason: night);
      }
      expect(told, greaterThan(3));
    });
  }

  for (final MapEntry(key: night, value: me) in _nights.entries) {
    final record = NightRecord(me());
    if (!record.isDoppelganger) continue;
    for (final size in const [Size(360, 560), Size(360, 640), Size(411, 844)]) {
      testWidgets('$night: at ${size.width.toInt()}x${size.height.toInt()} the '
          'picture or the sentence says whom she copied', (tester) async {
        final story = await _hold(tester, me(), size);
        if (find.byType(StoryChip).evaluate().isEmpty) {
          expect(story.rows.first.last.label, record.copiedName);
        } else {
          expect(
            _said(tester).first,
            startsWith('You copied ${record.copiedName}'),
          );
        }
      });
    }
  }

  for (final night in [
    'robber',
    'drunk',
    'doppelganger-robber',
    'doppelganger-drunk',
    'z-doppelganger-robber-long',
  ]) {
    testWidgets('$night: at 411 the swap is two arrows between two cards in '
        'line', (tester) async {
      final story = await _hold(
        tester,
        _nights[night]!(),
        const Size(411, 844),
      );
      final swap = story.links.singleWhere((l) => l.kind == StoryLinkKind.swap);
      final view = tester.element(find.byType(NightStoryView));
      final plan = StoryPlan.of(
        view,
        story,
        tester.getSize(find.byType(NightStoryView)),
      );
      final at = {for (final (ref, rect) in plan.cards) ref: rect.center};
      final apart = at[swap.from]! - at[swap.to]!;
      expect(
        apart.dx.abs() < 4 || apart.dy.abs() < 4,
        isTrue,
        reason: 'askew by $apart',
      );
    });
  }
}
