// The knock (08, 09): the last one the table waits for is knocked for by a tap
// on their name; every phone sees their hourglass turn, theirs buzzes once and
// its button nods. Nothing moves under a finger, nothing open is lost.

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/night/night_story_view.dart';
import 'package:midnight_village/design_system/feel/knock.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/knock.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart' show withValues;
import '../../../helpers/finger.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';

const _frame = Duration(milliseconds: 20);
const _ana = 27, _esme = 31;

Map<String, dynamic> _waitsFor(
  List<int> pending, {
  bool vote = false,
  bool mineGiven = true,
}) {
  final talk = sheet.recordedMe('me_talk_ready');
  final seats = [
    for (final p in talk['players'] as List) (p as Map)['player_id'] as int,
  ];
  return withValues(talk, {
    'ready': vote ? null : mineGiven,
    'progress': {
      'stage': vote ? 'vote' : 'talk',
      'done': 5 - pending.length,
      'needed': 5,
      'pending': pending,
      'gone': <int>[],
    },
    if (vote) ...{
      'phase': 'voting',
      'stage': 'vote.000000000004',
      'vote_targets': seats.where((s) => s != _ana).toList(),
      'my_vote': mineGiven ? {'target_player_id': 28, 'locked': true} : null,
    },
  });
}

/// The table hears a knock for [seat].
Map<String, dynamic> _heard(int seat) =>
    withValues(ContractSamples.map('ws/game/knock'), {'player_id': seat});

Finder _tag(String name) =>
    find.byWidgetPredicate((w) => w is NameTag && w.name == name);

List<String?> _said(WidgetTester tester) => [
  for (final text in tester.widgetList<RichText>(find.byType(RichText)))
    // But for the clock.
    text.text.toPlainText().replaceAll(RegExp(r'\d+:\d\d'), ''),
];

List<Map<String, dynamic>> _knocks(ShellSetup shell) => [
  for (final request in shell.http.requests)
    if (request.path.endsWith('/knock/'))
      (request.data as Map).cast<String, dynamic>(),
];

/// How far a paint-only move under [of] has [it] from its place, now.
Iterable<Matrix4> _shifts(WidgetTester tester, Finder of) => tester
    .widgetList<Transform>(
      find.descendant(of: of, matching: find.byType(Transform)),
    )
    .where((t) => !t.transformHitTests && !t.transform.isIdentity())
    .map((t) => t.transform);

bool _moves(WidgetTester tester, Finder of) => _shifts(tester, of).isNotEmpty;

Future<bool> _movedSoon(WidgetTester tester, Finder of) async {
  var moved = false;
  for (var i = 0; i < 40; i++) {
    await tester.pump(_frame);
    moved = moved || _moves(tester, of);
  }
  return moved;
}

List<Object?> _buzzes(WidgetTester tester) {
  final felt = <Object?>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments);
      return null;
    },
  );
  return felt;
}

void main() {
  for (final vote in [false, true]) {
    final at = vote ? '09' : '08';

    testWidgets('$at: a tap on the last name knocks, and the tag jumps once '
        'the table hears it', (tester) async {
      final felt = _buzzes(tester);
      final shell = await ShellSetup.pump(
        tester,
        _waitsFor([_esme], vote: vote),
      );
      await tester.pump(const Duration(seconds: 1));
      shell.answerPost('/knock/', 'game/knock');
      await pressLikeAFinger(tester, _tag('Esme'));
      await tester.pump();
      expect(_knocks(shell), [
        {'player_id': _esme, 'stage': shell.me['stage']},
      ]);
      expect(_moves(tester, _tag('Esme')), isFalse);

      shell.ws.addServerEvent(_heard(_esme));
      expect(await _movedSoon(tester, _tag('Esme')), isTrue);
      expect(_moves(tester, _tag('Esme')), isFalse, reason: 'and rests');
      expect(felt, [
        'HapticFeedbackType.lightImpact',
      ], reason: 'the tap, not the answer');
    });

    testWidgets('$at: two still to go, or this phone the last: no knock', (
      tester,
    ) async {
      final shell = await ShellSetup.pump(
        tester,
        _waitsFor([30, _esme], vote: vote),
      );
      await tester.pump(const Duration(seconds: 1));
      if (_tag('Esme').evaluate().isNotEmpty) {
        await pressLikeAFinger(tester, _tag('Esme'));
      }
      await tester.pump();
      expect(_knocks(shell), isEmpty);
    });

    testWidgets('$at: knocked for, the phone buzzes once and its button nods, '
        'but not under a finger', (tester) async {
      final felt = _buzzes(tester);
      final shell = await ShellSetup.pump(
        tester,
        _waitsFor([_ana], vote: vote, mineGiven: false),
      );
      await tester.pump(const Duration(seconds: 1));
      final nod = find.byType(KnockNod);
      final place = tester.getRect(find.byType(PrimaryButton));
      shell.ws.addServerEvent(_heard(_ana));
      expect(await _movedSoon(tester, nod), isTrue);
      expect(felt, ['HapticFeedbackType.mediumImpact']);
      expect(tester.getRect(find.byType(PrimaryButton)), place);

      final finger = await tester.startGesture(place.center);
      await tester.pump(_frame);
      shell.ws.addServerEvent(_heard(_ana));
      expect(await _movedSoon(tester, nod), isFalse);
      expect(felt, hasLength(2));
      await finger.cancel();
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('08: knocked for with their card open in the hand: the button '
      'nods, nothing buzzes, the card stays', (tester) async {
    final felt = _buzzes(tester);
    final shell = await ShellSetup.pump(
      tester,
      _waitsFor([_ana], vote: false, mineGiven: false),
      learned: Cue.values.toSet(),
    );
    await tester.pump(const Duration(seconds: 1));
    shell.answerNightResultsSeen();
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(HoldToReveal).first),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(NightStoryView), findsOneWidget);
    shell.ws.addServerEvent(_heard(_ana));
    expect(await _movedSoon(tester, find.byType(KnockNod)), isTrue);
    expect(felt, isEmpty);
    expect(find.byType(NightStoryView), findsOneWidget);
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
  });

  for (final (sample, status) in [
    ('game/knock_not_sent', 200),
    ('game/knock_not_ready', 409),
    ('game/knock_wrong_stage', 409),
    ('game/knock_nobody', 400),
  ]) {
    testWidgets('$sample: nothing moves, no word of it, and the name can be '
        'tapped again', (tester) async {
      final shell = await ShellSetup.pump(tester, _waitsFor([_esme]));
      await tester.pump(const Duration(seconds: 1));
      shell.answerPost('/knock/', sample, status: status);
      await tester.pump(const Duration(seconds: 1));
      final said = _said(tester);
      await pressLikeAFinger(tester, _tag('Esme'));
      expect(await _movedSoon(tester, _tag('Esme')), isFalse);
      expect(_said(tester), said);
      await pressLikeAFinger(tester, _tag('Esme'));
      await tester.pump();
      expect(_knocks(shell), hasLength(2));
      await tester.pump(const Duration(seconds: 1));
    });
  }

  for (final knows in [true, false]) {
    testWidgets('09: knocked for with no name picked, the names wave once '
        'more, ${knows ? 'the vote learned' : 'a first vote'}', (tester) async {
      final shell = await ShellSetup.pump(
        tester,
        _waitsFor([_ana], vote: true, mineGiven: false),
        learned: knows ? Cue.values.toSet() : const {},
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      double top() => tester.getTopLeft(find.byType(VoteSlip).first).dy;
      Future<bool> waves() async {
        final rest = top();
        var moved = false;
        for (var i = 0; i < 30; i++) {
          await tester.pump(_frame);
          moved = moved || (top() - rest).abs() > 3;
        }
        return moved;
      }

      expect(await waves(), isFalse);
      shell.ws.addServerEvent(_heard(_ana));
      expect(await waves(), isTrue);
      await tester.pump(const Duration(seconds: 5));
      expect(await waves(), isFalse);
      await pressLikeAFinger(tester, find.byType(PrimaryButton));
      expect(await waves(), isTrue, reason: 'as after a tap on the button');
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('a tap within 5 s of a knock is answered here, and nobody is '
      'knocked for again', (tester) async {
    final shell = await ShellSetup.pump(tester, _waitsFor([_esme]));
    await tester.pump(const Duration(seconds: 1));
    shell.answerPost('/knock/', 'game/knock');
    shell.ws.addServerEvent(_heard(_esme));
    expect(await _movedSoon(tester, _tag('Esme')), isTrue);
    await pressLikeAFinger(tester, _tag('Esme'));
    expect(await _movedSoon(tester, _tag('Esme')), isTrue);
    expect(_knocks(shell), isEmpty);
    shell.waited += Knock.apart;
    await pressLikeAFinger(tester, _tag('Esme'));
    await tester.pump();
    expect(_knocks(shell), hasLength(1));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('09: the last one has one hourglass, on the tag that knocks', (
    tester,
  ) async {
    await ShellSetup.pump(tester, _waitsFor([_esme], vote: true));
    await tester.pump(const Duration(seconds: 1));
    final row = tester.widget<VoteSlip>(
      find.byWidgetPredicate((w) => w is VoteSlip && w.name == 'Esme'),
    );
    expect(row.unsigned, isTrue);
    expect(row.state, TagState.pending, reason: 'a screen reader hears it');
    expect(tester.widget<NameTag>(_tag('Esme')).state, TagState.pending);
  });

  testWidgets('a knock that comes after they were done moves nothing', (
    tester,
  ) async {
    final felt = _buzzes(tester);
    final shell = await ShellSetup.pump(tester, _waitsFor([_esme]));
    await tester.pump(const Duration(seconds: 1));
    shell.ws.addServerEvent(_heard(_ana));
    expect(await _movedSoon(tester, find.byType(KnockNod)), isFalse);
    expect(felt, isEmpty);
  });

  testWidgets('reduce motion: the button stands raised for a moment, the '
      'tag too, and nothing travels', (tester) async {
    for (final (last, sign) in [
      (_ana, find.byType(KnockNod)),
      (_esme, _tag('Esme')),
    ]) {
      final felt = _buzzes(tester);
      final shell = await ShellSetup.pump(
        tester,
        _waitsFor([last], mineGiven: last != _ana),
        disableAnimations: true,
      );
      await tester.pump(const Duration(seconds: 1));
      shell.ws.addServerEvent(_heard(last));
      final drawn = <Matrix4>{};
      for (var i = 0; i < 60; i++) {
        await tester.pump(_frame);
        drawn.addAll(_shifts(tester, sign));
      }
      expect(drawn, hasLength(1));
      expect(_moves(tester, sign), isFalse, reason: 'and rests');
      expect(felt, hasLength(last == _ana ? 1 : 0));
      await shell.close(tester);
    }
  });
}
