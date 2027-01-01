import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';

import '../../../helpers/contract/server_json.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/live_game_setup.dart';
import '../../../helpers/mock_http_client.dart';

// The phone's own view can come on its socket while `/me/` hangs on a dead
// connection: it is shown at once, as the first load too. Whichever way two
// views come, the later stage stays.

typedef _Me = Map<String, dynamic>;

void main() {
  final look = recordedMe('me_look_stage');
  final night = recordedMe('me_choose_prompt_seer');
  final talk = recordedMe('me_discussion_choose_seer');
  final vote = recordedMe('me_voting_unpicked');
  final results = recordedMe('me_results');

  _Me untimed(_Me me) =>
      withValues(me, {'deadline': null, 'stage_started_at': null});

  String mePath(LiveGameSetup setup) => '/onuw/games/${setup.gameId}/me/';

  /// A phone with nothing loaded: its first read, which will answer [read],
  /// is out ([fails]: it will fail).
  Future<(LiveGameSetup, HeldReplies)> opening(
    _Me read, {
    bool fails = false,
  }) async {
    final setup = LiveGameSetup.create(read);
    addTearDown(setup.dispose);
    if (fails) setup.failGet(mePath(setup));
    final reads = setup.http.hold(method: 'GET', path: mePath(setup));
    unawaited(setup.load().then<void>((_) {}, onError: (_) {}));
    await setup.settle();
    expect(reads.length, 1);
    return (setup, reads);
  }

  void tell(LiveGameSetup setup, _Me me) =>
      setup.ws.addServerEvent(GameEvents.ownView(me));

  LiveGame? shown(LiveGameSetup setup) =>
      setup.container.read(liveGameProvider(setup.gameId)).value;

  group('nothing loaded, the first read hangs', () {
    test('the view is the first load, at once', () async {
      final (setup, _) = await opening(night);
      tell(setup, vote);
      expect(shown(setup)?.me.phase, GamePhase.voting);
      expect(
        setup.container.read(liveGameProvider(setup.gameId)).isLoading,
        isFalse,
      );
      await setup.settle();
      expect(shown(setup)?.me.phase, GamePhase.voting);
      expect(setup.meFetches, 1);
    });

    test('an older read landing later changes nothing', () async {
      final (setup, reads) = await opening(night);
      tell(setup, vote);
      await setup.settle();
      reads.releaseAll();
      await setup.settle();
      expect(shown(setup)?.me.phase, GamePhase.voting);
      expect(setup.meFetches, 1);
    });

    test('a newer read landing later is shown', () async {
      final (setup, reads) = await opening(vote);
      tell(setup, talk);
      await setup.settle();
      reads.releaseAll();
      await setup.settle();
      expect(shown(setup)?.me.phase, GamePhase.voting);
    });

    test('a read as new, landing later, keeps the choice just made', () async {
      final (setup, reads) = await opening(vote);
      tell(setup, vote);
      await setup.settle();
      setup.answerPost('/vote/', 'game/vote_locked');
      await setup.notifier.lockVote(29);
      await setup.settle();
      expect(shown(setup)?.me.myVote, const MyVote.local(29, locked: true));
      reads.releaseAll();
      await setup.settle();
      expect(shown(setup)?.me.myVote, const MyVote.local(29, locked: true));
    });

    test('the read failing after it is no error; it is tried again until one '
        'answers, for the clock', () async {
      final (setup, reads) = await opening(night, fails: true);
      tell(setup, vote);
      await setup.settle();
      setup.answerMe(vote);
      reads.releaseAll();
      await setup.settle();
      expect(shown(setup)?.me.phase, GamePhase.voting);
      expect(shown(setup)?.fetchFailing, isFalse);
      await setup.wait(const Duration(milliseconds: 60));
      reads.releaseAll();
      await setup.wait(const Duration(milliseconds: 200));
      expect(setup.meFetches, 2);
    });

    test('the first view and the read landing in the same moment: the later '
        'stage, whichever is first', () async {
      for (final viewFirst in [true, false]) {
        for (final (read, view) in [(night, vote), (vote, night)]) {
          final (setup, reads) = await opening(read);
          if (viewFirst) tell(setup, view);
          reads.releaseAll();
          if (!viewFirst) tell(setup, view);
          await setup.settle();
          expect(
            shown(setup)?.me.phase,
            GamePhase.voting,
            reason: 'view first: $viewFirst, read ${read['phase']}',
          );
        }
      }
    });

    test(
      'what was asked for meanwhile is still read, after the hanging one',
      () async {
        final (setup, reads) = await opening(vote);
        setup.back(); // the socket opened: everything is read again
        await setup.settle();
        tell(setup, vote);
        await setup.settle();
        expect(setup.meFetches, 1);
        reads.release();
        await setup.settle();
        expect(setup.meFetches, 2);
      },
    );

    _Me counted(int done) => withValues(vote, {
      'progress': {
        ...vote['progress'] as Map<String, dynamic>,
        'done': done,
        'pending': [27, 28, 29, 30, 31].sublist(done),
      },
    });

    test('a read of the same stage, made before the view and landing after '
        'it, takes no vote back: the read that follows decides', () async {
      final (setup, reads) = await opening(counted(0));
      setup.back();
      await setup.settle();
      tell(setup, counted(1));
      await setup.settle();
      expect(shown(setup)?.me.progress?.done, 1);
      setup.answerMe(counted(2));
      reads.release();
      await setup.settle();
      expect(shown(setup)?.me.progress?.done, 1);
      expect(reads.length, 1);
      reads.release();
      await setup.settle();
      expect(shown(setup)?.me.progress?.done, 2);
      expect(setup.meFetches, 2);
    });

    test('a read of the same stage that nothing follows is taken', () async {
      final (setup, reads) = await opening(counted(2));
      tell(setup, counted(1));
      await setup.settle();
      reads.releaseAll();
      await setup.settle();
      expect(shown(setup)?.me.progress?.done, 2);
      expect(setup.meFetches, 1);
    });
  });

  group('nothing loaded, the first read failed', () {
    Future<LiveGameSetup> failed() async {
      final setup = LiveGameSetup.create(night);
      addTearDown(setup.dispose);
      setup.failGet(mePath(setup));
      unawaited(setup.load().then<void>((_) {}, onError: (_) {}));
      await setup.settle();
      expect(shown(setup), isNull);
      return setup;
    }

    test('the view answers it: shown, and one read more, for the clock, '
        'when the stage has one', () async {
      for (final (view, more) in [(vote, 1), (untimed(vote), 0)]) {
        final setup = await failed();
        setup.answerMe(view);
        tell(setup, view);
        expect(shown(setup)?.me.phase, GamePhase.voting);
        final reads = setup.meFetches;
        await setup.wait(const Duration(milliseconds: 200));
        expect(setup.meFetches, reads + more);
        expect(shown(setup)?.fetchFailing, isFalse);
      }
    });

    test(
      'its retry, out as the view comes and failing after, is no failure',
      () async {
        final setup = await failed();
        final reads = setup.http.hold(method: 'GET', path: mePath(setup));
        await setup.wait(const Duration(milliseconds: 60));
        expect(reads.length, 1);
        tell(setup, vote);
        final asked = setup.meFetches;
        setup.answerMe(vote);
        reads.releaseAll();
        await setup.settle();
        expect(shown(setup)?.fetchFailing, isFalse);
        await setup.wait(const Duration(milliseconds: 60));
        reads.releaseAll();
        await setup.wait(const Duration(milliseconds: 200));
        expect(shown(setup)?.fetchFailing, isFalse);
        expect(setup.meFetches, asked + 1);
      },
    );
  });

  group("a view that is not this phone's is never taken:", () {
    final others = {
      'another player': withValues(vote, {'player_id': 28}),
      'another game': withValues(vote, {
        'game_id': '00000000-0000-0000-0000-00000000ffff',
      }),
    };
    for (final MapEntry(key: name, value: other) in others.entries) {
      test('$name, with nothing loaded', () async {
        final (setup, _) = await opening(look);
        tell(setup, other);
        await setup.settle();
        expect(shown(setup), isNull);
      });

      test('$name, over a game held', () async {
        final setup = LiveGameSetup.create(look);
        addTearDown(setup.dispose);
        await setup.load();
        tell(setup, other);
        await setup.settle();
        expect(shown(setup)?.me.phase, GamePhase.night);
      });
    }
  });

  group('mid-game, a read hangs', () {
    Future<(LiveGameSetup, HeldReplies)> reading(_Me held, _Me read) async {
      final setup = LiveGameSetup.create(held);
      addTearDown(setup.dispose);
      await setup.load();
      await setup.settle();
      setup.answerMe(read);
      final reads = setup.http.hold(method: 'GET', path: mePath(setup));
      unawaited(setup.notifier.refresh());
      await setup.settle();
      expect(reads.length, 1);
      return (setup, reads);
    }

    test(
      'a view is shown at once; the older read then changes nothing',
      () async {
        final (setup, reads) = await reading(talk, talk);
        tell(setup, vote);
        expect(shown(setup)?.me.phase, GamePhase.voting);
        reads.releaseAll();
        await setup.settle();
        expect(shown(setup)?.me.phase, GamePhase.voting);
      },
    );

    test('an older view changes nothing, nor the choice just made', () async {
      final (setup, _) = await reading(vote, vote);
      setup.answerPost('/vote/', 'game/vote_locked');
      await setup.notifier.lockVote(29);
      tell(setup, talk);
      tell(setup, vote);
      await setup.settle();
      expect(shown(setup)?.me.phase, GamePhase.voting);
      expect(shown(setup)?.me.myVote, const MyVote.local(29, locked: true));
    });

    test('the read failing after the view is no failure', () async {
      final setup = LiveGameSetup.create(talk);
      addTearDown(setup.dispose);
      await setup.load();
      await setup.settle();
      setup.failGet(mePath(setup));
      final reads = setup.http.hold(method: 'GET', path: mePath(setup));
      unawaited(setup.notifier.refresh());
      await setup.settle();
      tell(setup, vote);
      reads.releaseAll();
      await setup.wait(const Duration(milliseconds: 200));
      expect(shown(setup)?.fetchFailing, isFalse);
      expect(setup.meFetches, 2);
    });
  });

  group(
    'the end, told as the socket opens (a beat follows, no game_results)',
    () {
      int resultReads(LiveGameSetup setup) =>
          setup.http.requests.where((r) => r.path.endsWith('/results/')).length;

      test('the results are read at once, once, though /me/ hangs', () async {
        final setup = LiveGameSetup.create(vote);
        addTearDown(setup.dispose);
        await setup.load();
        setup.back();
        await setup.settle();
        setup
          ..answerMe(results)
          ..answerResults();
        final reads = setup.http.hold(method: 'GET', path: mePath(setup));
        setup.drop();
        await setup.settle();
        setup.back();
        await setup.settle();
        tell(setup, results);
        setup.ws.addServerEvent(GameEvents.beat(phase: 'results'));
        await setup.settle();
        expect(shown(setup)?.outcome, isNotNull);
        reads.releaseAll();
        await setup.settle();
        expect(resultReads(setup), 1);
      });

      test('with nothing loaded too', () async {
        final (setup, _) = await opening(vote);
        setup.answerResults();
        tell(setup, results);
        setup.ws.addServerEvent(GameEvents.beat(phase: 'results'));
        await setup.settle();
        expect(shown(setup)?.outcome, isNotNull);
        expect(resultReads(setup), 1);
      });
    },
  );
}
