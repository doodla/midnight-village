import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/night/night_turn.dart';
import '../../helpers/contract/contract_samples.dart';
import '../../helpers/sheet/sheet_data.dart';
import '../../helpers/night_turns.dart';

// A card tapped and not confirmed, on the turn itself: the server gives it
// back, counts it and plays it.

const _you = SelfPick();

void main() {
  group('a tapped card counts', () {
    final me = recordedMe('me_choose_prompt_troublemaker');
    final ana = seatCalled(me, 'Ana');
    final ben = seatCalled(me, 'Ben');
    final cleo = seatCalled(me, 'Cleo');

    test('the server gives the taps back to a phone that starts again: '
        'lifted, and Choose ready', () {
      final turn = turnOf(withTapped(me, [ana, ben]));
      expect(turn.picks, [ana, ben]);
      expect(turn.step, TurnStep.picking);
      expect(turn.complete, isTrue);
    });

    test('until this phone taps, its picks follow the server; from then on '
        'nothing it hears moves them', () {
      final given = turnOf(withTapped(me, [ana]));
      expect(given.hear(newsOf(withTapped(me, [ana, ben]))).picks, [ana, ben]);
      expect(given.hear(newsOf(withTapped(me, []))).picks, isEmpty);
      final back = given.tap(ana);
      expect(back.picks, isEmpty);
      expect(back.hear(newsOf(withTapped(me, [cleo]))).picks, isEmpty);
      final pressed = turnOf(withTapped(me, [ana, ben])).choose();
      expect(pressed.hear(newsOf(withTapped(me, []))).picks, [ana, ben]);
    });

    test('a turn confirmed already lifts nothing by itself', () {
      final turn = turnOf(storedAs(withTapped(me, [ana, ben]), const []));
      expect(turn.picks, isEmpty);
      expect(turn.step, TurnStep.chosen);
    });

    test(
      'they count once the server is known to hold these, and are whole',
      () {
        NightTurn at(
          List<NightPick> tapped,
          List<NightPick> has, {
          bool? held,
        }) => tapped
            .fold(turnOf(me), (turn, card) => turn.tap(card))
            .hear(newsOf(withTapped(me, has), held: held ?? true));
        expect(at([ana, ben], [ana, ben]).counts, isTrue);
        expect(at([ana, ben], [ana, ben], held: false).counts, isFalse);
        expect(at([ana, ben], [ana]).counts, isFalse);
        expect(at([ana], [ana]).counts, isFalse);
        expect(at([], []).counts, isFalse);
        expect(at([_you], [_you]).counts, isTrue);
        final old = turnOf(me).tap(ana).tap(ben).hear(newsOf(me, held: true));
        expect(old.counts, isFalse, reason: 'a server that does not take them');
        expect(old.plays, isFalse);
      },
    );

    for (final role in nightRoles) {
      test('${role.name}: played as tapped, the result opens and the turn '
          'reads as after Choose', () {
        final me = role.me();
        final picks = role.picks(me);
        final results = ContractSamples.map(
          'http/game/${role.answer}',
        )['night_results'];
        final after = newsOf({
          ...withTapped(me, picks),
          'night_results': results,
        }, over: true);
        final tapped = picks.fold(turnOf(me), (turn, card) => turn.tap(card));
        final played = tapped.hear(newsOf(withTapped(me, picks))).hear(after);
        final confirmed = tapped
            .hear(newsOf(withTapped(me, picks)))
            .choose()
            .hear(after);
        expect(played, confirmed);
        expect(played.result, TurnResult.up);
        expect(played.step, TurnStep.chosen);
        expect(played.picks, picks);
        expect(played.move, isNotNull);
      });
    }

    test('one of two tapped is not played: a result that comes all the same '
        'is not called chosen', () {
      final results = ContractSamples.map(
        'http/game/choose_submitted_troublemaker',
      )['night_results'];
      final turn = turnOf(me)
          .tap(cleo)
          .hear(newsOf(withTapped(me, [cleo])))
          .hear(
            newsOf({
              ...withTapped(me, [cleo]),
              'night_results': results,
            }),
          );
      expect(turn.step, isNot(TurnStep.chosen));
    });
  });
}
