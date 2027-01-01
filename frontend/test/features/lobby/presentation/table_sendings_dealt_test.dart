import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/api_exception.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/features/lobby/domain/meant_for.dart';
import 'package:midnight_village/features/lobby/domain/where_am_i.dart';
import 'package:midnight_village/features/lobby/presentation/table_sendings.dart';
import 'package:midnight_village/features/lobby/presentation/where_am_i_provider.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/contract/server_json.dart';
import '../../../helpers/sendings_phone.dart';

// What becomes of a Leave the server refuses because the table has dealt since
// the game it names (`TableSendings`).

const _dealt = UnhandledHttpException(409, 'dealt', code: 'game_dealt');

void main() {
  setUpAll(() {
    registerFallbackValue(Door.forTest());
    registerFallbackValue(const MeantFor.unknownGame());
  });

  group('the table has dealt since (409)', () {
    MyTable? at(String game, {bool playing = false}) => MyTable.parse(
      serverMyTable(
        code: sendingsCode,
        status: playing ? 'in_game' : 'waiting',
        gameId: game,
        phase: playing ? 'night' : 'results',
      ),
    );

    /// `/me/table/` as this phone holds it, then as the server has it.
    void seated(SendingsPhone phone, {required MyTable? held, MyTable? now}) {
      when(() => phone.service.fetchMyTable()).thenAnswer((_) async => held);
      phone.container.listen(myTableProvider, (_, _) {});
      phone.clock.flushMicrotasks();
      when(() => phone.service.fetchMyTable()).thenAnswer((_) async => now);
    }

    final none = MyTable.parse(serverMyTable(code: sendingsCode));

    /// Each Leave's answer in turn, the last one for all after.
    void answers(SendingsPhone phone, List<Object?> inTurn) {
      final left = [...inTurn];
      phone.line = () async {
        final next = left.length > 1 ? left.removeAt(0) : left.single;
        if (next != null) throw next;
      };
    }

    void nothingMore(SendingsPhone phone, List<MeantFor> sent) {
      expect(phone.now, isNull);
      phone.network.add(null);
      phone.pass(120);
      expect(phone.meant, sent);
    }

    const none0 = MeantFor.after(null);
    const g1 = MeantFor.after('g1');

    test('a game runs: it is not left, and nothing more is sent', () {
      onSendingsPhone((phone) {
        seated(phone, held: none, now: at('g1', playing: true));
        answers(phone, [_dealt]);
        phone.leave();
        expect(phone.ended, 'false');
        nothingMore(phone, [none0]);
      });
    });

    test('none runs and the tap knew of no game: it goes once more, for the '
        'game just read', () {
      onSendingsPhone((phone) {
        seated(phone, held: none, now: at('g1'));
        answers(phone, [_dealt, null]);
        phone.leave();
        expect(phone.ended, 'true');
        nothingMore(phone, [none0, g1]);
      });
    });

    /// The tap is told as not sent, and no copy of it goes any more, whatever
    /// comes back and however long it waits; one more tap leaves, for the
    /// game just read.
    void notSentThenLeaves(SendingsPhone phone, String game) {
      const lost = TableSending(TableTap.leave, sendingsCode, lost: true);
      expect(phone.ended, 'LeaveTooOld');
      final sent = [...phone.meant];
      for (final minutes in [2, 90]) {
        phone.pass(minutes * 60);
        expect(phone.now, lost);
        phone.network.add(null);
        phone.pass(5);
        phone.resumes.add(minutes);
        phone.pass(5);
        expect(phone.now, lost);
        expect(phone.meant, sent);
      }
      phone
        ..line = (() async {})
        ..leave();
      expect(phone.ended, 'true');
      expect(phone.meant, [...sent, MeantFor.after(game)]);
    }

    test('the phone slept between the tap and that answer: a game may have '
        'been played meanwhile, so it is not sent', () {
      onSendingsPhone((phone) {
        seated(phone, held: none, now: at('g1'));
        final answer = Completer<void>();
        phone
          ..line = (() => answer.future)
          ..leave()
          ..slept = const Duration(minutes: 20);
        answer.completeError(_dealt);
        phone.clock.flushMicrotasks();
        expect(phone.meant, [none0]);
        notSentThenLeaves(phone, 'g1');
      });
    });

    test('the phone slept while where it sits was read: the same', () {
      onSendingsPhone((phone) {
        seated(phone, held: none);
        final read = Completer<MyTable?>();
        when(() => phone.service.fetchMyTable()).thenAnswer((_) => read.future);
        answers(phone, [_dealt, null]);
        phone
          ..leave()
          ..slept = const Duration(minutes: 20);
        when(
          () => phone.service.fetchMyTable(),
        ).thenAnswer((_) async => at('g2'));
        read.complete(at('g2'));
        phone.clock.flushMicrotasks();
        expect(phone.meant, [none0]);
        notSentThenLeaves(phone, 'g2');
      });
    });

    test('told as too old, then the player taps to stay: it is over', () {
      onSendingsPhone((phone) {
        seated(phone, held: none, now: at('g1'));
        final answer = Completer<void>();
        phone
          ..line = (() => answer.future)
          ..leave()
          ..slept = const Duration(minutes: 20);
        answer.completeError(_dealt);
        phone.clock.flushMicrotasks();
        phone.sendings.stays();
        nothingMore(phone, [none0]);
      });
    });

    MyTable? board(String id) => MyTable.parse(
      serverMyTable(
        code: sendingsCode,
        status: 'finished',
        gameId: id,
        phase: 'results',
      ),
    );

    test('as old, and the phone wakes on the board of a finished game: '
        'dropped, no line on that board', () {
      onSendingsPhone((phone) {
        seated(phone, held: none, now: board('g1'));
        final answer = Completer<void>();
        phone
          ..line = (() => answer.future)
          ..leave()
          ..slept = const Duration(minutes: 20);
        answer.completeError(_dealt);
        phone.clock.flushMicrotasks();
        expect(phone.ended, 'false');
        nothingMore(phone, [none0]);
      });
    });

    test('told as too old, then the phone wakes on the board of the game '
        'after: the line does not follow it there', () {
      onSendingsPhone((phone) {
        seated(phone, held: none, now: at('g1'));
        final answer = Completer<void>();
        phone
          ..line = (() => answer.future)
          ..leave()
          ..slept = const Duration(minutes: 20);
        answer.completeError(_dealt);
        phone.clock.flushMicrotasks();
        expect(phone.now?.lost, isTrue);
        when(
          () => phone.service.fetchMyTable(),
        ).thenAnswer((_) async => board('g2'));
        phone.container.invalidate(myTableProvider);
        phone.pass(1);
        nothingMore(phone, [none0]);
      });
    });

    test('as old, and a game runs: dropped', () {
      onSendingsPhone((phone) {
        seated(phone, held: none, now: at('g1', playing: true));
        final answer = Completer<void>();
        phone
          ..line = (() => answer.future)
          ..leave()
          ..slept = const Duration(minutes: 20);
        answer.completeError(_dealt);
        phone.clock.flushMicrotasks();
        expect(phone.ended, 'false');
        nothingMore(phone, [none0]);
      });
    });

    test('dealt again before that one lands: dropped, with no third', () {
      onSendingsPhone((phone) {
        seated(phone, held: none, now: at('g1'));
        answers(phone, [_dealt]);
        phone.leave();
        expect(phone.ended, 'false');
        nothingMore(phone, [none0, g1]);
      });
    });

    test(
      'the tap was for a game, and a whole one was played since: dropped',
      () {
        onSendingsPhone((phone) {
          seated(phone, held: at('g1'), now: at('g2'));
          answers(phone, [_dealt]);
          phone.leave();
          expect(phone.ended, 'false');
          nothingMore(phone, [g1]);
        });
      },
    );

    test('the second one gets no answer: every copy after it is for that '
        'game, and one the table has dealt since ends it', () {
      onSendingsPhone((phone) {
        seated(phone, held: none, now: at('g1'));
        answers(phone, [_dealt, noLine, noLine, _dealt]);
        phone
          ..leave()
          ..pass(30);
        expect(phone.ended, 'false');
        nothingMore(phone, [none0, g1, g1, g1]);
      });
    });

    test('where the phone sits cannot be read: the Leave is not dropped, and '
        'goes again', () {
      onSendingsPhone((phone) {
        seated(phone, held: none);
        when(() => phone.service.fetchMyTable()).thenThrow(noLine);
        answers(phone, [_dealt, null]);
        phone.leave();
        expect(phone.ended, isNull);
        when(
          () => phone.service.fetchMyTable(),
        ).thenAnswer((_) async => at('g1'));
        phone.pass(5);
        expect(phone.ended, 'true');
        nothingMore(phone, [none0, none0]);
      });
    });

    for (final held in [null, 'g0']) {
      test('a Leave from before (${held ?? 'no game'}) is still out as the '
          'player taps Leave on the board of g1: that one goes too, and '
          'leaves', () {
        onSendingsPhone((phone) {
          final results = MyTable.parse(
            serverMyTable(
              code: sendingsCode,
              status: 'finished',
              gameId: 'g1',
              phase: 'results',
            ),
          );
          final before = held == null ? none : at(held);
          seated(phone, held: before, now: before);
          final out = <Completer<void>>[];
          phone.line = () {
            out.add(Completer<void>());
            return out.last.future;
          };
          phone
            ..leave()
            ..pass(3)
            ..slept = const Duration(minutes: 20);
          when(
            () => phone.service.fetchMyTable(),
          ).thenAnswer((_) async => results);
          phone
            ..resumes.add(1)
            ..container.invalidate(myTableProvider)
            ..pass(1);
          final old = phone.meant.length;
          phone
            ..leave(gameId: 'g1')
            ..pass(1);
          for (final (i, copy) in out.indexed) {
            if (phone.meant[i] == g1) {
              copy.complete();
            } else {
              copy.completeError(_dealt);
            }
          }
          phone.pass(1);
          expect(phone.meant.skip(old), [g1]);
          expect(phone.ended, 'true');
        });
      });
    }
  });
}
