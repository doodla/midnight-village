import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';

import '../../../helpers/live_game_setup.dart';
import '../../../helpers/mock_http_client.dart';

// What a screen is told of a tap: how far it has come (`LiveGame.tapOf`), and
// the game with only what the server has (`LiveGame.settledMe`).

void main() {
  Future<LiveGameSetup> phone(String meName) async {
    final setup = LiveGameSetup.create(recordedMe(meName));
    addTearDown(setup.dispose);
    await setup.load();
    await setup.settle();
    return setup;
  }

  HeldReplies hold(LiveGameSetup setup, String endpoint) => setup.http.hold(
    method: 'POST',
    path: '/onuw/games/${setup.gameId}/$endpoint/',
  );

  test('ready: none, sending, landed; settledMe has it, and its count, only '
      'once the server does', () async {
    final setup = await phone('me_discussion_choose_villager');
    setup.answerPost('/ready/', 'game/ready_talk'); // done 1 of 5
    final posts = hold(setup, 'ready');
    expect(setup.game.tapOf(OutboxLane.ready), TapState.none);

    final tap = setup.notifier.setReady(true);
    expect(setup.game.tapOf(OutboxLane.ready), TapState.sending);
    expect(setup.game.me.ready, isTrue, reason: 'shown as tapped');
    expect(setup.game.settledMe.ready, isFalse);
    expect(setup.game.settledMe.progress, setup.game.server.progress);

    await setup.settle();
    posts.releaseAll();
    await tap;
    expect(setup.game.tapOf(OutboxLane.ready), TapState.landed);
    expect(setup.game.settledMe.ready, isTrue);
    expect(setup.game.settledMe.progress?.done, 1);
    expect(setup.game.tapOf(OutboxLane.vote), TapState.none);
  });

  test('a vote overtakes its pick and settles when the lock lands', () async {
    final setup = await phone('me_voting_unpicked');
    final cleo = setup.game.server.seats
        .firstWhere((seat) => seat.name == 'Cleo')
        .id;
    setup.answerPost('/vote/', 'game/vote_repicked');
    final posts = hold(setup, 'vote');
    final pick = setup.notifier.pickVote(cleo);
    await setup.settle();
    setup.answerPost('/vote/', 'game/vote_locked');
    final lock = setup.notifier.lockVote(cleo);
    expect(setup.game.tapOf(OutboxLane.vote), TapState.sending);
    expect(setup.game.me.myVote, MyVote.local(cleo, locked: true));
    expect(setup.game.settledMe.myVote, setup.game.server.myVote);

    await setup.settle();
    posts.release();
    await pick;
    expect(setup.game.tapOf(OutboxLane.vote), TapState.sending);
    expect(setup.game.settledMe.myVote?.locked ?? false, isFalse);
    posts.releaseAll();
    await lock;
    expect(setup.game.settledMe.myVote?.locked, isTrue);
    await setup.settle();
  });

  test('a choose keeps its own state; the other lanes stay none', () async {
    final setup = await phone('me_choose_prompt_seer');
    setup.answerPost('/action/', 'game/choose_submitted_seer');
    final posts = hold(setup, 'action');
    final prompt = setup.game.me.prompt!;
    final tap = setup.notifier.choose(prompt.stage, const [
      CenterPick(0),
      CenterPick(2),
    ]);
    expect(setup.game.tapOf(OutboxLane.choose), TapState.sending);
    expect(setup.game.settledMe.prompt!.used, isTrue, reason: 'as in me');
    await setup.settle();
    posts.releaseAll();
    await tap;
    expect(setup.game.tapOf(OutboxLane.choose), TapState.landed);
    expect(setup.game.tapOf(OutboxLane.ready), TapState.none);
  });

  test('a tap without an answer is lost', () async {
    final setup = await phone('me_discussion_choose_villager');
    setup.failPost('/ready/');
    await setup.notifier.setReady(true);
    expect(setup.game.tapOf(OutboxLane.ready), TapState.lost);
    expect(setup.game.me.ready, isTrue);
    expect(setup.game.settledMe.ready, isFalse);
  });
}
