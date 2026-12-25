import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/live_game_setup.dart';
import '../../../helpers/mock_http_client.dart';

// The vote opens, and a phone whose socket stays alive hears neither its own
// view nor the table's `phase_change`: only the beat tells it. The beat comes
// while a read made before the vote opened is still out.

final _talk = recordedMe('me_talk_ready');
final _vote = recordedMe('me_voting_unpicked');
final _end = recordedMe('me_results');

/// The phone in the talk, a read of the talk out ([out]); the server is at the
/// vote by now, so every read after that one brings it.
class _Phone {
  _Phone(this.async, {void Function(LiveGameSetup)? brings}) {
    path = '/onuw/games/${setup.gameId}/me/';
    unawaited(setup.load());
    async.flushMicrotasks();
    async.elapse(Duration.zero);
    expect(setup.game.server.phase, GamePhase.discussion);
    out = setup.http.hold(method: 'GET', path: path);
    brings?.call(setup);
    unawaited(setup.notifier.refresh());
    async.elapse(Duration.zero);
    setup.answerMe(_vote, table: false);
    expect(out.length, 1);
    reads = setup.meFetches;
  }

  final FakeAsync async;
  final setup = LiveGameSetup.create(_talk, timing: const HealTiming());
  late final String path;
  late final HeldReplies out;

  /// The reads made up to and with the one that is out.
  late final int reads;

  GamePhase get phase => setup.game.server.phase;
  int get more => setup.meFetches - reads;

  void beat([String phase = 'voting']) {
    setup.ws.addServerEvent(GameEvents.beat(phase: phase));
    async.elapse(Duration.zero);
  }

  void ownView(Map<String, dynamic> me) {
    setup.ws.addServerEvent(GameEvents.ownView(me));
    async.elapse(Duration.zero);
  }

  void answer() {
    out.release();
    async.elapse(Duration.zero);
  }
}

void _test(
  String name,
  void Function(_Phone phone) body, {
  void Function(LiveGameSetup setup)? brings,
}) => test(name, () {
  fakeAsync((async) {
    final phone = _Phone(async, brings: brings);
    body(phone);
    phone.setup.dispose();
    async.flushTimers(timeout: const Duration(hours: 1));
  });
});

void main() {
  _test('a beat names the vote while a read of the talk is out: one more read '
      'as soon as it is back, and the vote is up', (phone) {
    phone.beat();
    expect(phone.more, 0, reason: 'one read out at a time');
    phone.answer();
    expect(phone.more, 1, reason: 'the talk came: older than the beat');
    phone.answer();
    expect(phone.phase, GamePhase.voting);
    phone.beat();
    expect(phone.more, 1);
  });

  _test('the read brings the vote itself: no further read', (phone) {
    phone.beat();
    phone.answer();
    expect(phone.phase, GamePhase.voting);
    phone.beat();
    expect(phone.more, 0);
  }, brings: (setup) => setup.answerMe(_vote));

  _test('two beats while it is out, one while the next is: one read', (phone) {
    phone
      ..beat()
      ..beat()
      ..answer();
    expect(phone.more, 1);
    phone
      ..beat()
      ..answer();
    expect(phone.more, 1);
    expect(phone.phase, GamePhase.voting);
  });

  _test('something else asked for a read meanwhile: that one read answers the '
      'beat too', (phone) {
    phone.beat();
    unawaited(phone.setup.notifier.refresh());
    phone.answer();
    expect(phone.more, 1);
    phone.answer();
    expect(phone.more, 1);
    expect(phone.phase, GamePhase.voting);
  });

  _test('its own view lands between the beat and the read: no further read', (
    phone,
  ) {
    phone
      ..beat()
      ..ownView(_vote)
      ..answer();
    expect(phone.more, 0);
    expect(phone.phase, GamePhase.voting);
  });

  _test('a later stage is told while the further read is out: exactly one '
      'more', (phone) {
    phone
      ..beat()
      ..answer();
    expect(phone.more, 1);
    phone.setup
      ..answerMe(_end, table: false)
      ..answerResults();
    phone
      ..beat('results')
      ..answer();
    expect(phone.phase, GamePhase.voting);
    expect(phone.more, 2);
    phone.answer();
    expect(phone.phase, GamePhase.results);
    phone.beat('results');
    phone.async.elapse(const Duration(seconds: 5));
    expect(phone.more, 2);
  });

  _test('a beat of the stage it holds, while a read is out: nothing more', (
    phone,
  ) {
    phone
      ..beat('discussion')
      ..answer();
    expect(phone.more, 0);
    expect(phone.phase, GamePhase.discussion);
  });

  _test('the read fails: the ordinary retry reads, nothing before it', (phone) {
    phone.beat();
    phone.out.lose();
    phone.async.elapse(Duration.zero);
    expect(phone.more, 0, reason: 'the retry has its own time');
    phone.async.elapse(const HealTiming().firstRetry);
    expect(phone.more, 1);
    phone.answer();
    expect(phone.phase, GamePhase.voting);
    phone.async.elapse(const Duration(seconds: 5));
    expect(phone.more, 1);
  });

  _test('its own view of the vote lands, a beat tells the end, then the read '
      'fails: the ordinary retry brings the end', (phone) {
    phone
      ..ownView(_vote)
      ..beat('results');
    phone.setup
      ..answerMe(_end, table: false)
      ..answerResults();
    phone.out.lose();
    phone.async.elapse(Duration.zero);
    expect(phone.more, 0, reason: 'the retry has its own time');
    phone.async.elapse(const HealTiming().firstRetry);
    expect(phone.more, 1);
    phone.answer();
    expect(phone.phase, GamePhase.results);
    phone.async.elapse(const Duration(seconds: 5));
    expect(phone.more, 1);
  });

  _test(
    'the player left and the game is gone: the read says so, nothing more is '
    'read',
    (phone) {
      phone
        ..beat()
        ..answer();
      phone.async.elapse(const Duration(seconds: 1));
      expect(phone.more, 0);
      expect(phone.setup.game.tableClosed, isTrue);
    },
    brings: (setup) => setup
      ..answerTable(ContractSamples.map('http/lobby/my_table_none'))
      ..http.answer(
        'GET',
        '/onuw/games/${setup.gameId}/me/',
        ContractSamples.load('http/game/me_not_found'),
        status: 404,
      ),
  );

  _test("the phone left the game's screens: the read comes back to nobody", (
    phone,
  ) {
    phone.beat();
    phone.setup.container.dispose();
    phone.answer();
    phone.async.elapse(const Duration(seconds: 1));
    expect(phone.more, 0);
  });
}
