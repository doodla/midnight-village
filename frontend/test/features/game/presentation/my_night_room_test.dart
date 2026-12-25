// The slip of My night (08, held) on the smallest phones at normal text, on
// every recorded night and the longest names: how the player wins is in view
// without a slide at 360x640; at 360x560 only the last lines may slide, and
// they fade into the slip's own paper. And at 411 a swap is two straight
// arrows between two cards in line, a copy's too.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/night/night_story.dart';
import 'package:midnight_village/design_system/night/night_story_view.dart';
import 'package:midnight_village/design_system/night/story_plan.dart';
import 'package:midnight_village/design_system/night/story_slip.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/design_system/primitives/screen_frame.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/skin/dress_style.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/component_sheet.dart' show holdDown, learnedOverrides;
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/sheet/story_samples.dart';

final _nights = {...allNights, ...worstNights};

Future<NightStory> _hold(
  WidgetTester tester,
  Map<String, dynamic> me,
  Size size,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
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
      await _hold(tester, me(), const Size(360, 640));
      expect(_hidden(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$night: at 360x560 only the last lines may slide', (
      tester,
    ) async {
      final story = await _hold(tester, me(), const Size(360, 560));
      final hidden = _hidden(tester);
      final may = {
        ?story.wins.askAround,
        if (story.wins.cases.length > 1) story.wins.cases.last.then,
      };
      expect(may, containsAll(hidden));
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
