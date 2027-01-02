import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/live_game_setup.dart';
import '../../../helpers/pick_phone.dart';

// A tapped card counts: every state of the picks goes to the server as it is
// tapped, and what is on the way costs the player nothing. The line drops,
// reorders and answers late; the server is PickLine's.

void main() {
  test('every state goes as it is tapped: one card, both, one again, none; '
      'with the stage, the count and a rising tap time', () async {
    final (setup, line) = await phone();
    for (final picks in <List<NightPick>>[
      [ana],
      [ana, ben],
      [ben],
      [],
    ]) {
      pick(setup, picks);
      await setup.settle();
      expect(line.holds(json(picks)), isTrue, reason: '$picks');
      expect(setup.game.me.prompt!.picks, picks);
      expect(setup.game.pickHeld, isTrue);
    }
    expect(line.picksSent.map((b) => b['picks']), [
      json([ana]),
      json([ana, ben]),
      json([ben]),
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

  test('a card changed while the one before is on its way goes at once, and '
      'counts whichever of them lands first', () async {
    for (final late in [false, true]) {
      final (setup, line) = await phone(straight: false);
      for (var i = 0; i < 9; i++) {
        pick(setup, i.isEven ? [ana] : [ana, ben]);
      }
      pick(setup, [cleo]);
      await setup.settle();
      expect(line.sent, hasLength(10), reason: 'none waits for an answer');
      for (final sent in late ? line.out.reversed.toList() : [...line.out]) {
        sent.answer();
        await setup.settle();
      }
      expect(line.holds(json([cleo])), isTrue);
      expect(setup.game.me.prompt!.picks, [cleo]);
      expect(setup.game.pickHeld, isTrue);
      expect(line.sent, hasLength(10), reason: 'nothing goes twice');
    }
  });

  test('a card tapped again as it stands is not sent again', () async {
    final (setup, line) = await phone(straight: false);
    pick(setup, [ana]);
    pick(setup, [ana]);
    await setup.settle();
    expect(line.sent, hasLength(1));
  });

  test('Choose goes at once while a pick is on its way, and nothing of the '
      'picks goes after it', () async {
    final (setup, line) = await phone(straight: false);
    pick(setup, [ana]);
    pick(setup, [ana, ben]);
    final chosen = choose(setup, [ana, ben]);
    await setup.settle();
    expect(line.sent.map((b) => b['action_type']), ['pick', 'pick', 'choose']);
    line.waiting('choose').answer();
    expect(await chosen, const Answered(ChooseAnswer.taken));
    // The picks arrive behind it: refused, and nobody hears of it.
    for (final late in [...line.out]) {
      late.answer();
    }
    await setup.wait(testHealTiming.maxRetry * 3);
    expect(line.sent, hasLength(3));
    expect(line.confirmed, json([ana, ben]));
    expect(setup.game.tapOf(OutboxLane.choose), TapState.landed);
    expect(setup.game.unsent, isEmpty);
  });

  test('on a dead line the Choose waits for no pick, and is alone what goes '
      'again', () async {
    final (setup, line) = await phone(straight: false);
    pick(setup, [ana]);
    await setup.settle();
    line.out.single.lose();
    await setup.settle();
    pick(setup, [ana, ben]);
    final chosen = choose(setup, [ana, ben]);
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
    expect(line.confirmed, json([ana, ben]));
  });

  test('a pick the line lost goes again by itself, as it stands by then, and '
      'nothing is said', () async {
    final (setup, line) = await phone(straight: false);
    pick(setup, [ana]);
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

  test('a tap changed while the one before hangs, and the server heard from '
      'since: the changed one is out, and the old one does not go '
      'again', () async {
    final (setup, line) = await phone(
      straight: false,
      timing: const HealTiming(
        firstRetry: Duration(milliseconds: 10),
        maxRetry: Duration(milliseconds: 40),
        doubtAfter: Duration(milliseconds: 60),
      ),
    );
    pick(setup, [ana]);
    await setup.settle();
    pick(setup, [ben]);
    await setup.settle();
    expect(line.out, hasLength(2), reason: 'the changed one waits for none');
    setup.ws.addServerEvent(GameEvents.beat());
    await setup.wait(const Duration(milliseconds: 90));
    expect(line.sent.first['picks'], json([ana]));
    expect(line.sent.skip(1).map((b) => b['picks']), everyElement(json([ben])));
    for (final sent in [...line.out]) {
      sent.answer();
    }
    await setup.settle();
    expect(line.holds(json([ben])), isTrue);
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
      pick(setup, [ana]);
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
    final (setup, _) = await phone(held: [ana]);
    expect(setup.game.me.prompt!.picks, [ana]);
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
    answer(setup, troublemaker, []);
    final next = setup.notifier.refresh();
    await setup.settle();
    reads.release();
    await next;
    expect(setup.game.me.prompt!.picks, isEmpty);
    expect(setup.game.pickHeld, isTrue);
  });

  test(
    'the server fails a new tap until it rests and is well again: the next read '
    'brings the tap there',
    () async {
      final (setup, line) = await phone(
        held: [ana],
        straight: false,
        timing: const HealTiming(
          firstRetry: Duration(milliseconds: 10),
          maxRetry: Duration(milliseconds: 40),
          doubtAfter: Duration(milliseconds: 20),
        ),
      );
      pick(setup, [ben]);
      await setup.settle();
      for (var i = 0; i < 3; i++) {
        line.out.single.refuse(503);
        await setup.wait(testHealTiming.maxRetry * 3);
      }
      expect(line.sent, hasLength(3), reason: 'it rests');
      expect(setup.game.pickHeld, isFalse);
      line.straight = true;
      await setup.notifier.refresh();
      await setup.settle();
      expect(line.sent, hasLength(4));
      expect(line.holds(json([ben])), isTrue);
      expect(setup.game.pickHeld, isTrue);
      expect(setup.game.me.prompt!.picks, [ben]);
    },
  );

  test(
    'an old server, whose prompt lists no tapped cards, is not asked',
    () async {
      final (setup, line) = await phone(old: true);
      pick(setup, [ana]);
      pick(setup, [ana, ben]);
      await setup.wait(testHealTiming.maxRetry * 3);
      expect(line.sent, isEmpty);
      expect(setup.game.unsent, isEmpty);
      expect(setup.game.me.prompt!.picks, isNull);
      expect(setup.meFetches, 1);
      expect(
        await choose(setup, [ana, ben]),
        const Answered(ChooseAnswer.taken),
      );
    },
  );

  for (final (me, whole, left) in [
    (robber, const [ana], const <NightPick>[]),
    (troublemaker, const [ana, ben], const [ben]),
  ]) {
    test('a whole pick taken back while it is on its way: that goes at once, '
        'whichever arrives first (${left.length} left)', () async {
      for (final late in [false, true]) {
        final (setup, line) = await phone(me: me, straight: false);
        pick(setup, whole);
        await setup.settle();
        pick(setup, left);
        await setup.settle();
        expect(line.picksSent.map((b) => b['picks']), [
          json(whole),
          json(left),
        ]);
        for (final sent in late ? line.out.reversed.toList() : [...line.out]) {
          sent.answer();
          await setup.settle();
        }
        expect(line.holds(json(left)), isTrue);
        expect(setup.game.me.prompt!.picks, left);
        expect(setup.game.pickHeld, isTrue);
        expect(line.sent, hasLength(2));
      }
    });
  }

  for (final status in [400, 409]) {
    test('a tapped card refused with $status is silent, and the card taken '
        'back is sent all the same', () async {
      final (setup, line) = await phone(me: robber, held: const [ben]);
      line
        ..heldFromElsewhere(json(const [ben]), asked: 1)
        ..straight = false;
      pick(setup, const [ana]);
      await setup.settle();
      line.out.single.refuse(status);
      await setup.settle();
      expect(setup.game.unsent, isEmpty);
      expect(setup.game.pickHeld, isFalse);
      expect(setup.meFetches, 1);
      line.straight = true;
      pick(setup, const []);
      await setup.settle();
      expect(line.holds(const []), isTrue);
      expect(setup.game.pickHeld, isTrue);
    });
  }

  test('the turn is chosen already, from another phone: silent', () async {
    final (setup, line) = await phone();
    line.confirmed = json([cleo]);
    pick(setup, [ana]);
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
    line.heldFromElsewhere(json([cleo]), asked: ahead);
    pick(setup, [ana]);
    await setup.settle();
    expect(line.sent.map((b) => b['asked']), [lessThan(ahead), ahead + 1]);
    expect(line.holds(json([ana])), isTrue);
  });

  test('the same with two taps on their way: only the newest goes again, '
      'once, just above', () async {
    final (setup, line) = await phone(straight: false);
    final ahead =
        sampleClockStart.millisecondsSinceEpoch +
        const Duration(hours: 1).inMilliseconds;
    line.heldFromElsewhere(json([cleo]), asked: ahead);
    pick(setup, [ana]);
    pick(setup, [ana, ben]);
    await setup.settle();
    line.straight = true;
    for (final sent in [...line.out]) {
      sent.answer();
    }
    await setup.wait(testHealTiming.maxRetry * 3);
    expect(line.sent.map((b) => b['asked']), [
      lessThan(ahead),
      lessThan(ahead),
      ahead + 1,
    ]);
    expect(line.holds(json([ana, ben])), isTrue);
  });

  test(
    'a server that answers every tap stale is asked twice, not for ever',
    () async {
      final (setup, line) = await phone(straight: false);
      pick(setup, [ana]);
      for (var i = 0; i < 6; i++) {
        await setup.settle();
        line.heldFromElsewhere(json([cleo]), asked: 1 << (43 + i));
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

  for (final (what, last) in [
    ('changed', const [cleo]),
    ('taken back', const <NightPick>[]),
  ]) {
    test('the line drops just after the tap, the card is $what, and the page '
        'is opened again: the last tap stands on the server and on the board, '
        'and the first one coming late undoes nothing', () async {
      final (setup, line) = await phone(me: robber, straight: false);
      pick(setup, const [ana]);
      await setup.settle();
      final first = line.out.single;
      first.lose();
      pick(setup, last);
      await setup.settle();
      expect(setup.game.me.prompt!.picks, last);
      line.straight = true;
      setup.networkBack();
      await setup.wait(testHealTiming.maxRetry * 3);
      expect(line.picksSent.last['picks'], json(last));
      expect(line.holds(json(last)), isTrue);
      line.arrivesLate(line.picksSent.first);
      expect(line.holds(json(last)), isTrue);
      expect(setup.game.pickHeld, isTrue);

      final (again, after) = await phone(me: robber, held: last);
      expect(again.game.me.prompt!.picks, last);
      after.heldFromElsewhere(
        json(last),
        asked: line.picksSent.last['asked'] as int,
      );
      pick(again, const [PlayerPick(31)]);
      await again.wait(testHealTiming.maxRetry * 3);
      expect(after.holds(json(const [PlayerPick(31)])), isTrue);
      expect(again.game.pickHeld, isTrue);
    });
  }

  for (var seed = 0; seed < 40; seed++) {
    test('a line that drops, reorders and answers late, with reads between: '
        'at rest the server holds what the player sees (seed $seed)', () async {
      final random = Random(seed);
      final (setup, line) = await phone(
        straight: false,
        timing: const HealTiming(
          firstRetry: Duration(milliseconds: 4),
          maxRetry: Duration(milliseconds: 8),
          doubtAfter: Duration(milliseconds: 6),
        ),
      );
      line.reads = recordedMe(troublemaker);
      final rule = setup.game.server.prompt!.rule;
      var picks = <NightPick>[];
      var taps = 0;
      for (var step = 0; step < 50; step++) {
        switch (random.nextInt(8)) {
          case 0 || 1:
            picks = rule.tap(picks, [ana, ben, cleo][random.nextInt(3)]);
            pick(setup, picks);
            taps++;
          case 2 when line.out.isNotEmpty:
            line.out[random.nextInt(line.out.length)].arrive();
          case 3 when line.out.isNotEmpty:
            line.out[random.nextInt(line.out.length)].answer();
          case 4 when line.out.isNotEmpty:
            line.out[random.nextInt(line.out.length)].lose();
          case 5 when line.out.isNotEmpty:
            line.out[random.nextInt(line.out.length)].refuse(503);
          case 6:
            unawaited(setup.notifier.refresh());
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
