import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/live_game_setup.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/pick_line.dart';

// A tapped card counts: every state of the picks goes to the server as it is
// tapped, and what is on the way costs the player nothing. The line drops,
// reorders and answers late; the server is PickLine's.

const _troublemaker = 'me_choose_prompt_troublemaker';
const _ana = PlayerPick(27);
const _ben = PlayerPick(28);
const _cleo = PlayerPick(29);

List<Object?> json(List<NightPick> picks) => [
  for (final pick in picks) pick.toJson(),
];

void main() {
  Future<(LiveGameSetup, PickLine)> phone({
    String me = _troublemaker,
    List<NightPick>? held,
    bool old = false,
    bool straight = true,
    HealTiming timing = testHealTiming,
  }) async {
    final setup = LiveGameSetup.create(recordedMe(me), timing: timing);
    addTearDown(setup.dispose);
    final line = PickLine(setup, old: old, straight: straight);
    if (held != null) answer(setup, me, held);
    if (old) {
      final before = recordedMe(me);
      (before['action_prompt'] as Map).remove('picks');
      setup.http.answer(
        'GET',
        '/onuw/games/${setup.gameId}/me/',
        before,
        offContract: true, // a server from before the tapped card counted
      );
    }
    await setup.load();
    await setup.settle();
    return (setup, line);
  }

  void pick(LiveGameSetup s, List<NightPick> picks) =>
      s.notifier.pick(s.game.server.prompt!.stage, picks);

  Future<TapOutcome> choose(LiveGameSetup s, List<NightPick> picks) =>
      s.notifier.choose(s.game.server.prompt!.stage, picks);

  test('every state goes as it is tapped: one card, both, one again, none; '
      'with the stage, the count and a rising tap time', () async {
    final (setup, line) = await phone();
    for (final picks in <List<NightPick>>[
      [_ana],
      [_ana, _ben],
      [_ben],
      [],
    ]) {
      pick(setup, picks);
      await setup.settle();
      expect(line.holds(json(picks)), isTrue, reason: '$picks');
      expect(setup.game.me.prompt!.picks, picks);
      expect(setup.game.pickHeld, isTrue);
    }
    expect(line.picksSent.map((b) => b['picks']), [
      json([_ana]),
      json([_ana, _ben]),
      json([_ben]),
      isEmpty,
    ]);
    expect(line.picksSent.first.keys, [
      'action_type',
      'picks',
      'stage',
      'chosen',
      'asked',
    ]);
    final asked = [for (final b in line.picksSent) b['asked'] as int];
    expect(asked, [...asked]..sort());
    expect(asked.toSet(), hasLength(asked.length));
    expect(setup.meFetches, 1, reason: 'nothing is read for a tapped card');
  });

  test("the server's recorded answers: a tapped card given back, and the "
      'refusals as the line here makes them', () async {
    final (setup, line) = await phone(me: 'me_pick');
    final given = ContractSamples.map('http/game/pick')['picks'] as List;
    expect(given, isNotEmpty);
    expect(json(setup.game.me.prompt!.picks!), given);
    expect(setup.game.pickHeld, isTrue);
    expect(line.sent, isEmpty);
    for (final (sample, code) in [
      ('pick_stale', 'stale_request'),
      ('pick_already_chosen', 'already_chosen'),
    ]) {
      expect(ContractSamples.map('http/game/$sample')['code'], code);
    }
    expect(ContractSamples.map('http/game/pick_stale')['newest'], isA<int>());
  });

  test('a restless player: however many taps while one is on its way, only '
      'the last goes after it', () async {
    final (setup, line) = await phone(straight: false);
    for (var i = 0; i < 9; i++) {
      pick(setup, i.isEven ? [_ana] : [_ana, _ben]);
    }
    pick(setup, [_cleo]);
    await setup.settle();
    expect(line.sent, hasLength(1));
    line.straight = true;
    line.out.single.answer();
    await setup.settle();
    expect(line.sent, hasLength(2));
    expect(line.holds(json([_cleo])), isTrue);
  });

  test('a card tapped, put back and tapped again while the first tap is on '
      'its way: nothing more is sent', () async {
    final (setup, line) = await phone(straight: false);
    pick(setup, [_ana]);
    pick(setup, []);
    pick(setup, [_ana]);
    await setup.settle();
    line.out.single.answer();
    await setup.settle();
    expect(line.sent, hasLength(1));
    expect(setup.game.pickHeld, isTrue);
  });

  test('Choose goes at once while a pick is on its way, and nothing of the '
      'picks goes after it', () async {
    final (setup, line) = await phone(straight: false);
    pick(setup, [_ana]);
    pick(setup, [_ana, _ben]);
    final chosen = choose(setup, [_ana, _ben]);
    await setup.settle();
    expect(line.sent.map((b) => b['action_type']), ['pick', 'choose']);
    line.waiting('choose').answer();
    expect(await chosen, const Answered(ChooseAnswer.taken));
    // The pick arrives behind it: refused, and nobody hears of it.
    line.waiting('pick').answer();
    await setup.wait(testHealTiming.maxRetry * 3);
    expect(line.sent, hasLength(2));
    expect(line.confirmed, json([_ana, _ben]));
    expect(setup.game.tapOf(OutboxLane.choose), TapState.landed);
    expect(setup.game.unsent, isEmpty);
  });

  test('on a dead line the Choose waits for no pick, and is alone what goes '
      'again', () async {
    final (setup, line) = await phone(straight: false);
    pick(setup, [_ana]);
    await setup.settle();
    line.out.single.lose();
    await setup.settle();
    pick(setup, [_ana, _ben]);
    final chosen = choose(setup, [_ana, _ben]);
    await setup.settle();
    while (line.out.isNotEmpty) {
      line.out.first.lose();
    }
    line
      ..sent.clear()
      ..straight = true;
    setup.networkBack();
    await setup.wait(testHealTiming.maxRetry * 3);
    expect(line.sent.map((b) => b['action_type']), ['choose']);
    await chosen;
    expect(line.confirmed, json([_ana, _ben]));
  });

  test('a pick the line lost goes again by itself, as it stands by then, and '
      'nothing is said', () async {
    final (setup, line) = await phone(straight: false);
    pick(setup, [_ana]);
    await setup.settle();
    line.out.single.lose();
    pick(setup, []);
    line.straight = true;
    await setup.wait(testHealTiming.maxRetry * 3);
    expect(line.holds(const []), isTrue);
    expect(line.sent, hasLength(2));
    expect(setup.game.unsent, isEmpty);
    expect(setup.game.pickHeld, isTrue);
  });

  test(
    'a late copy of an older tap changes nothing on the server or here',
    () async {
      final (setup, line) = await phone(
        straight: false,
        timing: const HealTiming(
          firstRetry: Duration(milliseconds: 10),
          maxRetry: Duration(milliseconds: 40),
          doubtAfter: Duration(milliseconds: 10),
        ),
      );
      pick(setup, [_ana]);
      await setup.wait(const Duration(milliseconds: 30));
      pick(setup, []);
      await setup.settle();
      expect(
        line.out,
        hasLength(2),
        reason: 'a hanging pick holds up no other',
      );
      final late = line.out.first;
      line.out.last.answer();
      await setup.settle();
      late.answer();
      await setup.settle();
      expect(line.holds(const []), isTrue);
      expect(setup.game.me.prompt!.picks, isEmpty);
      expect(setup.game.pickHeld, isTrue);
    },
  );

  test('a read that left before the card was put back does not bring it back '
      'here', () async {
    final (setup, _) = await phone(held: [_ana]);
    expect(setup.game.me.prompt!.picks, [_ana]);
    expect(setup.game.pickHeld, isTrue);
    final reads = setup.http.hold(
      method: 'GET',
      path: '/onuw/games/${setup.gameId}/me/',
    );
    final read = setup.notifier.refresh();
    await setup.settle();
    pick(setup, []);
    await setup.settle();
    reads.release();
    await read;
    await setup.settle();
    expect(setup.game.me.prompt!.picks, isEmpty);
    // The next one shows the server's own.
    answer(setup, _troublemaker, []);
    final next = setup.notifier.refresh();
    await setup.settle();
    reads.release();
    await next;
    expect(setup.game.me.prompt!.picks, isEmpty);
    expect(setup.game.pickHeld, isTrue);
  });

  test('an old server: its 400 is silent, and it is not asked again this '
      'turn', () async {
    final (setup, line) = await phone(old: true, straight: false);
    pick(setup, [_ana]);
    pick(setup, [_ana, _ben]);
    await setup.settle();
    line.out.single.answer();
    line.straight = true;
    await setup.settle();
    pick(setup, [_ben]);
    await setup.wait(testHealTiming.maxRetry * 3);
    expect(line.sent, hasLength(1));
    expect(setup.game.unsent, isEmpty);
    expect(setup.game.me.prompt!.picks, isNull);
    expect(setup.meFetches, 1);
    expect(
      await choose(setup, [_ana, _ben]),
      const Answered(ChooseAnswer.taken),
    );
  });

  test('the turn is chosen already, from another phone: silent', () async {
    final (setup, line) = await phone();
    line.confirmed = json([_cleo]);
    pick(setup, [_ana]);
    await setup.wait(testHealTiming.maxRetry * 3);
    expect(line.sent, hasLength(1));
    expect(setup.meFetches, 1);
    expect(setup.game.unsent, isEmpty);
  });

  test("another phone of this player's with its clock ahead: the tap goes "
      'again above it, once', () async {
    final (setup, line) = await phone();
    final ahead =
        sampleClockStart.millisecondsSinceEpoch +
        const Duration(hours: 1).inMilliseconds;
    line.heldFromElsewhere(json([_cleo]), asked: ahead);
    pick(setup, [_ana]);
    await setup.settle();
    expect(line.sent.map((b) => b['asked']), [lessThan(ahead), ahead + 1]);
    expect(line.holds(json([_ana])), isTrue);
  });

  test('the same with a newer tap waiting: only the newest goes, once, just '
      'above', () async {
    final (setup, line) = await phone(straight: false);
    final ahead =
        sampleClockStart.millisecondsSinceEpoch +
        const Duration(hours: 1).inMilliseconds;
    line.heldFromElsewhere(json([_cleo]), asked: ahead);
    pick(setup, [_ana]);
    pick(setup, [_ana, _ben]);
    await setup.settle();
    line.straight = true;
    line.out.single.answer();
    await setup.wait(testHealTiming.maxRetry * 3);
    expect(line.sent.map((b) => b['asked']), [lessThan(ahead), ahead + 1]);
    expect(line.holds(json([_ana, _ben])), isTrue);
  });

  test(
    'a server that answers every tap stale is asked twice, not for ever',
    () async {
      final (setup, line) = await phone(straight: false);
      pick(setup, [_ana]);
      for (var i = 0; i < 6; i++) {
        await setup.settle();
        line.heldFromElsewhere(json([_cleo]), asked: 1 << (43 + i));
        for (final sent in [...line.out]) {
          sent.answer();
        }
      }
      await setup.wait(testHealTiming.maxRetry * 3);
      expect(line.sent, hasLength(2));
      expect(setup.game.unsent, isEmpty);
      expect(setup.meFetches, 1);
    },
  );

  test("her look chosen while its tap is still on its way: the tap comes to "
      'nothing, and her second question has its own', () async {
    final (setup, line) = await phone(
      me: 'me_choose_prompt_doppelganger_look',
      straight: false,
    );
    pick(setup, [const PlayerPick(33)]);
    unawaited(choose(setup, [const PlayerPick(33)]));
    await setup.settle();
    setup.answerMe(recordedMe('me_choose_doppelganger_followup'));
    line.waiting('choose').answer();
    await setup.settle();
    await setup.notifier.refresh();
    await setup.settle();
    expect(setup.game.me.prompt!.chosen, 1);
    line.waiting('pick').answer();
    await setup.settle();
    expect(setup.game.me.prompt!.picks ?? const [], isEmpty);
    expect(line.sent, hasLength(2));
    // The next question: no pick of hers is held back by the refused one.
    line
      ..confirmed = null
      ..straight = true;
    pick(setup, const [CenterPick(0)]);
    await setup.settle();
    expect(line.sent.last['chosen'], 1);
    expect(line.holds(json(const [CenterPick(0)])), isTrue);
  });

  test('a new turn: what was on its way for the old one is gone', () async {
    final (setup, line) = await phone(
      me: 'me_choose_prompt_doppelganger_look',
      straight: false,
    );
    pick(setup, [const PlayerPick(33)]);
    await setup.settle();
    line.out.single.lose();
    setup.answerMe(recordedMe('me_choose_doppelganger_followup'));
    await setup.notifier.refresh();
    await setup.settle();
    line.out.clear();
    line
      ..sent.clear()
      ..straight = true;
    setup.networkBack();
    await setup.wait(testHealTiming.maxRetry * 3);
    expect(line.sent, isEmpty);
    // Her second question has picks of its own.
    line.chosen = 1;
    pick(setup, const [CenterPick(0)]);
    await setup.settle();
    expect(line.sent.single['chosen'], 1);
    expect(line.holds(json(const [CenterPick(0)])), isTrue);
  });

  for (var seed = 0; seed < 40; seed++) {
    test('a line that drops, reorders and answers late (seed $seed): at rest '
        'the server holds what the player sees', () async {
      final random = Random(seed);
      final (setup, line) = await phone(
        straight: false,
        timing: const HealTiming(
          firstRetry: Duration(milliseconds: 4),
          maxRetry: Duration(milliseconds: 8),
          doubtAfter: Duration(milliseconds: 6),
        ),
      );
      final rule = setup.game.server.prompt!.rule;
      var picks = <NightPick>[];
      var taps = 0;
      for (var step = 0; step < 40; step++) {
        switch (random.nextInt(6)) {
          case 0 || 1:
            picks = rule.tap(picks, [_ana, _ben, _cleo][random.nextInt(3)]);
            pick(setup, picks);
            taps++;
          case 2 when line.out.isNotEmpty:
            line.out[random.nextInt(line.out.length)].arrive();
          case 3 when line.out.isNotEmpty:
            line.out[random.nextInt(line.out.length)].answer();
          case 4 when line.out.isNotEmpty:
            line.out[random.nextInt(line.out.length)].lose();
          default:
            await setup.wait(Duration(milliseconds: random.nextInt(8)));
        }
        await setup.settle();
        if (taps > 0) expect(setup.game.me.prompt!.picks, picks);
        if (taps > 0 && setup.game.pickHeld) {
          expect(line.holds(json(picks)), isTrue, reason: 'step $step');
        }
      }
      final confirms = seed.isEven && rule.fits(picks);
      final chosen = confirms ? choose(setup, picks) : null;
      line.straight = true;
      for (final late in [...line.out]..shuffle(random)) {
        random.nextBool() ? late.answer() : late.lose();
      }
      setup.networkBack();
      await setup.wait(const Duration(milliseconds: 60));
      if (confirms) {
        await chosen;
        expect(line.confirmed, json(picks));
      } else if (taps > 0) {
        expect(line.holds(json(picks)), isTrue);
        expect(setup.game.pickHeld, isTrue);
      }
      expect(setup.game.unsent, isEmpty);
    });
  }
}

/// The next `/me/` is [me] with the server's [picks]; off contract, as only a
/// Seer's tapped card is recorded.
void answer(LiveGameSetup setup, String me, List<NightPick> picks) =>
    setup.http.answer(
      'GET',
      '/onuw/games/${setup.gameId}/me/',
      withPicks(ContractSamples.map('http/game/$me'), json(picks)),
      offContract: true,
    );
