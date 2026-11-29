// The talk opens with My night sealed, for every role (owner, 29 November
// 2026: "Hide it until I hold"): from the dawn's first frame to rest, nobody
// beside the phone can read its night from it. Held, it shows; let go, it
// hides; the first hold is the ack. Nothing on it at rest tells a role that
// woke from one that slept: the seal stirs for the unlearned hold alone.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_story_view.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/fit_line.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/shell_setup.dart';

/// Every recorded `/me/` of the talk as a night ends: one per role and
/// night the server records.
final _talks = [
  for (final s in ContractSamples.index)
    if (s.isHttp &&
        s.status == 200 &&
        s.name.startsWith('http/game/me_discussion_'))
      s.name.substring('http/game/'.length),
];

/// A role the server gives no night results: it slept.
const _slept = 'me_discussion_choose_villager';

void _answerAck(ShellSetup s) =>
    s.answerPost('/night-results/seen/', 'game/night_results_seen');

void _expectSealed(String why) {
  expect(find.byType(NightStoryView), findsNothing, reason: why);
  expect(find.byType(MyNightPanel), findsNothing, reason: why);
}

/// Where the foot's count stood in a [_picture]: the table's own size, not
/// the night.
const _count = '<d of n>';

/// What 08 draws and speaks in one frame that is not the table's own (its
/// seats, its deck, its clock, how many are ready): every part's kind and
/// size, its words, what a screen reader says, the seal, every move and fade.
String _picture() {
  final talk = find.byType(TalkView).evaluate();
  if (talk.isEmpty) return 'no talk';
  final detail = (talk.single.widget as TalkView).me.progress == null
      ? null
      : find
            .descendant(
              of: find.byType(TalkView),
              matching: find.byType(PrimaryButton),
            )
            .evaluate()
            .map((e) => (e.widget as PrimaryButton).detail)
            .single;
  String words(String? s) =>
      detail == null || s == null ? '$s' : s.replaceAll(detail, _count);
  final out = StringBuffer();
  void walk(Element e) {
    final w = e.widget;
    out.write('${w.runtimeType};');
    if (w is FitWords && w.text == detail) {
      out.write('$_count;');
      return;
    }
    final box = e is RenderObjectElement ? e.renderObject : null;
    if (box is RenderBox && box.hasSize) out.write('${box.size};');
    if (w is SquareBoard || w is ClockBanner) return;
    if (w is RichText) out.write('text ${words(w.text.toPlainText())};');
    if (w is Semantics) {
      out.write(
        'says ${words(w.properties.label)} '
        '${words(w.properties.value)} ${words(w.properties.hint)};',
      );
    }
    if (w is SealedNote) out.write('stir ${w.stir} pressed ${w.pressed};');
    if (w is Transform) out.write('${w.transform.storage};');
    if (w is Opacity) out.write('${w.opacity};');
    e.visitChildren(walk);
  }

  talk.single.visitChildren(walk);
  return out.toString();
}

/// Every frame from now until [length] has gone by, sealed, as [_picture]s.
Future<List<String>> _sealedThrough(
  WidgetTester tester,
  Duration length,
) async {
  const frame = Duration(milliseconds: 16);
  final frames = [_picture()];
  for (var t = Duration.zero; t < length; t += frame) {
    await tester.pump(frame);
    if (find.byType(TalkView).evaluate().isNotEmpty) _expectSealed('at $t');
    frames.add(_picture());
  }
  return frames;
}

/// [name]'s talk from its first frame to rest, on a phone that has [learned].
Future<List<String>> _opening(
  WidgetTester tester,
  String name,
  Set<Cue> learned,
) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe(name),
    learned: learned,
    before: _answerAck,
  );
  final frames = await _sealedThrough(
    tester,
    SealedNote.stirTime + Motion.scene,
  );
  await s.close(tester);
  return frames;
}

void _sameOpening(List<String> mine, List<String> slept, String name) {
  expect(mine.length, slept.length);
  for (var i = 0; i < mine.length; i++) {
    expect(
      mine[i],
      slept[i],
      reason:
          '08 at rest differs by night: $name and $_slept, frame $i. '
          'Fix: the opening may read learned cues only, never the report '
          'or the ack count.',
    );
  }
}

void main() {
  test('every role has a recorded talk', () {
    expect(_talks.length, greaterThan(20));
    expect(_talks, contains(_slept));
  });

  for (final name in _talks) {
    testWidgets('$name: sealed from the first frame and at rest; held it '
        'shows and acknowledges; let go it hides', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe(name),
        learned: Cue.values.toSet(),
        before: _answerAck,
      );
      _expectSealed('the first frame');
      await _sealedThrough(tester, SealedNote.stirTime + Motion.scene);
      await s.settle(tester);
      _expectSealed('at rest');
      expect(find.byType(SealedNote), findsOneWidget);
      expect(s.posts('/night-results/seen/'), 0, reason: 'nothing seen yet');

      final finger = await holdDown(tester, find.byType(SealedNote));
      expect(find.byType(NightStoryView), findsOneWidget, reason: 'held');
      await finger.up();
      await tester.pump();
      _expectSealed('let go');
      await s.settle(tester);
      expect(s.posts('/night-results/seen/'), 1, reason: 'the first hold');
      await s.close(tester);
    });
  }

  for (final (cues, learned) in [
    ('learned', Cue.values.toSet()),
    ('not learned', <Cue>{}),
  ]) {
    for (final name in _talks.where((n) => n != _slept)) {
      testWidgets('$name, the hold $cues: opens as $_slept does, every frame', (
        tester,
      ) async {
        final slept = await _opening(tester, _slept, learned);
        final mine = await _opening(tester, name, learned);
        _sameOpening(mine, slept, name);
      });
    }
  }

  testWidgets('the dawn from the night board: every frame sealed, the Seer '
      'and the Villager alike', (tester) async {
    Future<List<String>> dawn(String night, String talk) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe(night),
        learned: Cue.values.toSet(),
        before: _answerAck,
      );
      await s.settle(tester);
      s.answerMe(recordedMe(talk));
      s.ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
      final frames = await _sealedThrough(
        tester,
        Motion.scene * 2 + SealedNote.stirTime,
      );
      await s.settle(tester);
      expect(find.byType(TalkScreen), findsOneWidget);
      _expectSealed('at rest');
      expect(s.posts('/night-results/seen/'), 0);
      await s.close(tester);
      return frames;
    }

    final slept = await dawn('me_choose_prompt_villager', _slept);
    final seer = 'me_discussion_choose_seer';
    _sameOpening(await dawn('me_choose_chosen', seer), slept, seer);
  });
}
