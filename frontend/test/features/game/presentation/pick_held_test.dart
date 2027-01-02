import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/live_game_setup.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/pick_line.dart';
import '../../../helpers/pick_phone.dart';

// When the phone may say that the tapped cards count, and when a tap has
// nothing to send.

void main() {
  // What the server holds is not known once the phone let go of its taps: an
  // older /me/ is no word on it.
  group('held is not said on the word of an older /me/', () {
    Future<void> untilRead(LiveGameSetup setup, PickLine line) async {
      expect(setup.game.pickHeld, isFalse);
      line.reads = recordedMe(troublemaker);
      await setup.notifier.refresh();
      await setup.settle();
      expect(setup.game.pickHeld, isTrue);
      expect(line.holds(json(setup.game.me.prompt!.picks!)), isTrue);
    }

    test('after a pick refused by a 4xx', () async {
      final (setup, line) = await phone(held: [ana, ben]);
      pick(setup, [ana, cleo]);
      await setup.settle();
      line.straight = false;
      pick(setup, [ana, ben]);
      await setup.settle();
      line.straight = true;
      line.out.single.refuse(429);
      await setup.settle();
      expect(line.holds(json([ana, cleo])), isTrue);
      await untilRead(setup, line);
    });

    test(
      'after a refused Choose, which had dropped the pick before it',
      () async {
        final (setup, line) = await phone(held: [ana, ben]);
        pick(setup, [ana, cleo]);
        await setup.settle();
        line.straight = false;
        pick(setup, [ana, ben]);
        await setup.settle();
        line.out.single.lose();
        unawaited(choose(setup, [ana, ben]));
        await setup.settle();
        line.waiting('choose').refuse(429);
        await setup.settle();
        line.straight = true;
        expect(line.holds(json([ana, cleo])), isTrue);
        await untilRead(setup, line);
      },
    );

    test(
      'the same cards tapped again after a refused Choose go again',
      () async {
        final (setup, line) = await phone(held: [ana], straight: false);
        pick(setup, [ana, ben]);
        await setup.settle();
        line.out.single.lose();
        unawaited(choose(setup, [ana, ben]));
        await setup.settle();
        line.waiting('choose').refuse(429);
        await setup.settle();
        expect(setup.game.pickHeld, isFalse);
        line.straight = true;
        pick(setup, [ana, ben]);
        await setup.settle();
        expect(line.holds(json([ana, ben])), isTrue);
        expect(setup.game.pickHeld, isTrue);
      },
    );

    test('nor of one that had left before, and lands after', () async {
      final (setup, line) = await phone(held: [ana, ben]);
      line
        ..picks = json([ana, ben])
        ..reads = recordedMe(troublemaker)
        ..straight = false;
      final read = setup.notifier.refresh();
      await setup.settle();
      final older = line.out.single..arrive();
      pick(setup, [ana, cleo]);
      await setup.settle();
      line.waiting('pick')
        ..arrive()
        ..refuse(429);
      await setup.settle();
      older.answer();
      await read;
      await setup.settle();
      expect(line.holds(json([ana, cleo])), isTrue);
      line.straight = true;
      await untilRead(setup, line);
    });

    test("after another phone of this player's kept the last word", () async {
      final (setup, line) = await phone();
      pick(setup, [ana]);
      await setup.settle();
      line.straight = false;
      pick(setup, [ana, ben]);
      for (var i = 0; i < 2; i++) {
        await setup.settle();
        line.heldFromElsewhere(json([cleo]), asked: 1 << (43 + i));
        line.out.single.answer();
      }
      await setup.settle();
      line.straight = true;
      await untilRead(setup, line);
    });

    test('a Choose refused with no tap of its own to drop: the /me/ held '
        'still says it', () async {
      final (setup, line) = await phone(held: [ana, ben], straight: false);
      unawaited(choose(setup, [ana, ben]));
      await setup.settle();
      line.waiting('choose').refuse(429);
      await setup.settle();
      expect(setup.game.pickHeld, isTrue);
    });
  });

  group('a tap that has nothing to say is not sent', () {
    test('while the Choose is out', () async {
      final (setup, line) = await phone(straight: false);
      unawaited(choose(setup, [ana, ben]));
      await setup.settle();
      pick(setup, [cleo]);
      await setup.settle();
      expect(line.picksSent, isEmpty);
    });

    test('of a turn that is used', () async {
      final (setup, line) = await phone(me: 'me_choose_chosen');
      expect(setup.game.server.prompt!.used, isTrue);
      pick(setup, [ana]);
      await setup.settle();
      expect(line.sent, isEmpty);
    });

    test('of a sleeper, whatever the count of chooses says', () async {
      const villager = 'me_choose_prompt_villager';
      final (setup, line) = await phone(me: villager);
      final open = recordedMe(villager);
      (open['action_prompt'] as Map)['chooses_left'] = 1;
      setup.http.answer(
        'GET',
        '/onuw/games/${setup.gameId}/me/',
        open,
        offContract: true, // a sleeper's count is 0 today
      );
      await setup.notifier.refresh();
      await setup.settle();
      expect(setup.game.server.prompt!.sleeps, isTrue);
      expect(setup.game.server.prompt!.used, isFalse);
      pick(setup, [ana]);
      await setup.settle();
      expect(line.sent, isEmpty);
    });
  });
}
