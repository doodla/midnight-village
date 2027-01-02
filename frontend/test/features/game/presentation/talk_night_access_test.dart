// "My night" on 08 is held, and a hold is not a gesture everyone can make: a
// screen reader's activate, a switch or the keyboard shows it too, until
// activated again (HoldToReveal's own action, on the note and nowhere else).
// Under the note there is exactly one tap target, named; the night is cleared
// when the screen changes, another route covers it, or the app leaves the
// foreground.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/night/night_story_view.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';

import '../../../helpers/component_sheet.dart' show learnedOverrides;
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;

final _hidden = RegExp('^${RegExp.escape(TalkCopy.myNight)}, hidden');

Future<void> _pump(
  WidgetTester tester, {
  ButtonTap tap = ButtonTap.rest,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await pumpSkinned(
    tester,
    ProviderScope(
      overrides: learnedOverrides({...Cue.values}),
      child: TalkView(
        me: GameMe.fromJson(sheet.recordedMe('me_talk_results_seen')),
        clock: Countdown.held(192),
        tap: tap,
        onReady: () {},
      ),
    ),
  );
  await tester.pump();
}

/// The semantics nodes at or under [node] that can be tapped.
List<SemanticsNode> _tappable(SemanticsNode node) {
  final found = <SemanticsNode>[];
  void walk(SemanticsNode n) {
    if (n.getSemanticsData().hasAction(SemanticsAction.tap)) found.add(n);
    n.visitChildren((c) {
      walk(c);
      return true;
    });
  }

  walk(node);
  return found;
}

Future<void> _activate(WidgetTester tester) async {
  tester.semantics.tap(find.semantics.byLabel(_hidden));
  await tester.pump();
}

void main() {
  testWidgets('My night closes when the finger lifts, also while the own Ready '
      'is on its way', (tester) async {
    await _pump(tester, tap: ButtonTap.sending);
    final hold = await tester.startGesture(
      tester.getCenter(find.byType(HoldToReveal)),
    );
    await tester.pump(HoldToReveal.holdDelay);
    await tester.pump(HoldToReveal.flip);
    expect(find.byType(NightStoryView), findsOneWidget);
    await hold.up();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(NightStoryView), findsNothing);
  });

  group('a screen reader, a switch or the keyboard opens My night', () {
    testWidgets('activating the note shows the night on the board until it '
        'is activated again', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);
      expect(find.byType(MyNightPanel), findsNothing);
      expect(find.byType(NightStoryView), findsNothing);

      await _activate(tester);
      expect(find.byType(MyNightPanel), findsOneWidget);
      expect(find.byType(NightStoryView), findsOneWidget);
      expect(
        find.semantics.byLabel(_hidden),
        findsNothing,
        reason: 'shown: the note no longer says hidden',
      );

      tester.semantics.tap(find.semantics.byLabel(RegExp('^My night')));
      await tester.pump();
      expect(find.byType(MyNightPanel), findsNothing);
      expect(find.byType(NightStoryView), findsNothing);
      expect(find.semantics.byLabel(_hidden), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('the keyboard (Enter) does the same', (tester) async {
      await _pump(tester);
      final note = find.byType(HoldToReveal);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(note, findsOneWidget);
      expect(find.byType(MyNightPanel), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(find.byType(MyNightPanel), findsNothing);
    });

    testWidgets('one named tap target under the note: the seal adds no '
        'unnamed second one', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);
      final targets = _tappable(tester.getSemantics(find.byType(HoldToReveal)));
      expect(targets, hasLength(1));
      expect(targets.single.label, startsWith(TalkCopy.myNight));
      semantics.dispose();
    });

    testWidgets('shown by activation, it is cleared when the app leaves the '
        'foreground', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);
      await _activate(tester);
      expect(find.byType(MyNightPanel), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(find.byType(MyNightPanel), findsNothing);
      expect(find.byType(NightStoryView), findsNothing);
      semantics.dispose();
    });

    testWidgets('shown by activation, it is cleared when another route '
        'covers the screen, and is not back when it uncovers', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);
      await _activate(tester);
      expect(find.byType(MyNightPanel), findsOneWidget);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(builder: (_) => const Text('Another')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NightStoryView, skipOffstage: false), findsNothing);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.byType(MyNightPanel), findsNothing);
      semantics.dispose();
    });

    testWidgets('shown by activation, it is gone when the screen changes '
        '(the phase moves on)', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);
      await _activate(tester);
      expect(find.byType(NightStoryView), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(find.byType(NightStoryView), findsNothing);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  });
}
