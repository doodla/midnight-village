import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/night/night_turn.dart';

import '../../helpers/sheet/became_samples.dart';
import '../../helpers/sheet/sheet_data.dart';

// The night's turn with no screen: what a board reads of it at every moment,
// each fed from recorded `/me/` bodies.

const _you = SelfPick();
const _left = CenterPick(0);
const _middle = CenterPick(1);
const _right = CenterPick(2);

/// What [me] tells this phone's turn, its choose as far as [choose].
NightNews _news(
  Map<String, dynamic> me, {
  ChooseState choose = ChooseState.none,
  Words? onward,
  int extraSeconds = 10,
  bool over = false,
}) => NightNews.of(
  NightReport.fromMe(me),
  ChoosePrompt.fromMe(me),
  NightSeat.seatsOf(me),
  choose: choose,
  onward: onward,
  extraSeconds: extraSeconds,
  over: over,
);

NightTurn _turn(Map<String, dynamic> me) => NightTurn(_news(me));

/// [me] once its choose is stored: the prompt used, [results] its results.
Map<String, dynamic> _stored(Map<String, dynamic> me, List<dynamic> results) =>
    {
      ...me,
      'action_prompt': {
        ...me['action_prompt'] as Map<String, dynamic>,
        'chosen': 1,
        'chooses_left': 0,
      },
      'night_results': results,
    };

List<dynamic> _results(String sample) =>
    recordedMe(sample)['night_results'] as List;

List<NightPick> _cards(Map<String, dynamic> me) => [
  for (final seat in NightSeat.seatsOf(me))
    if (seat.id == selfIn(me)) _you else PlayerPick(seat.id),
  _left,
  _middle,
  _right,
];

/// A role's prompt, the picks that fill it, and its results as recorded.
typedef _Role = ({
  String name,
  Map<String, dynamic> Function() me,
  List<NightPick> Function(Map<String, dynamic> me) picks,
  String answer,
});

/// The seat called [name] in [me].
PlayerPick _seat(Map<String, dynamic> me, String name) =>
    PlayerPick(NightSeat.seatsOf(me).firstWhere((s) => s.name == name).id);

final _roles = <_Role>[
  (
    name: 'seer',
    me: () => recordedMe('me_choose_prompt_seer'),
    picks: (me) => [_seat(me, 'Cleo')],
    answer: 'choose_submitted_seer',
  ),
  (
    name: 'robber',
    me: () => recordedMe('me_choose_prompt_robber'),
    picks: (me) => [_seat(me, 'Ana')],
    answer: 'choose_submitted_robber',
  ),
  (
    name: 'troublemaker',
    me: () => recordedMe('me_choose_prompt_troublemaker'),
    picks: (me) => [_seat(me, 'Ana'), _seat(me, 'Ben')],
    answer: 'choose_submitted_troublemaker',
  ),
];

/// [body] with every role a player learnt of somebody else's card another
/// one: the same choices in a game whose other players had another night.
dynamic _otherNight(dynamic body) => switch (body) {
  final List<dynamic> list => [for (final item in list) _otherNight(item)],
  final Map<String, dynamic> map => {
    for (final MapEntry(:key, :value) in map.entries)
      key: switch (key) {
        'role' || 'new_role' || 'current_role' when value is String =>
          value == 'Villager' ? 'Tanner' : 'Villager',
        _ => _otherNight(value),
      },
  },
  _ => body,
};

void main() {
  group('before the first pick', () {
    for (final sample in [
      'me_choose_prompt_seer',
      'me_choose_prompt_robber',
      'me_choose_prompt_troublemaker',
      'me_choose_prompt_drunk',
      'me_choose_prompt_insomniac',
      'me_choose_prompt_werewolf_lone',
      'me_choose_prompt_werewolf_pack',
      'me_choose_prompt_villager',
      'me_choose_prompt_window1_sleeper',
      'me_choose_prompt_doppelganger_look',
      'me_choose_doppelganger_followup',
    ]) {
      test('$sample: no card is told apart from another', () {
        final me = recordedMe(sample);
        final turn = _turn(me);
        for (final card in _cards(me)) {
          expect(turn.card(card), CardStand.open, reason: '$card');
          expect(turn.dims(card), isFalse, reason: '$card');
        }
        expect(turn.picks, isEmpty);
        expect(turn.step, TurnStep.idle);
        expect(turn.complete, isFalse);
        expect(turn.move, isNull);
        expect(turn.result, turn.told ? TurnResult.waits : TurnResult.none);
      });
    }

    test('a pick put back leaves every card open again', () {
      final me = recordedMe('me_choose_prompt_seer');
      final turn = _turn(me).tap(_left).tap(_left);
      expect(turn, _turn(me));
      expect(turn.card(_middle), CardStand.open);
    });
  });

  group('picking', () {
    final me = recordedMe('me_choose_prompt_seer');

    test('a card that joins the pick is open, one that would take its place '
        'replaces', () {
      final turn = _turn(me).tap(_left);
      expect(turn.step, TurnStep.picking);
      expect(turn.complete, isFalse);
      expect(turn.card(_left), CardStand.picked);
      expect(turn.card(_middle), CardStand.open);
      expect(turn.card(_seat(me, 'Ben')), CardStand.replaces);
      expect(turn.card(_you), CardStand.replaces);
    });

    test('the picks stand in tap order', () {
      final turn = _turn(me).tap(_right).tap(_left);
      expect(turn.picks, [_right, _left]);
      expect(turn.complete, isTrue);
      expect(turn.card(_middle), CardStand.replaces);
    });

    test('a card the prompt does not offer is shut once a pick has begun', () {
      final robber = recordedMe('me_choose_prompt_robber');
      final turn = _turn(robber).tap(_seat(robber, 'Ana'));
      expect(turn.card(_left), CardStand.shut);
      expect(turn.tap(_left), turn);
    });

    test('a sleeper\'s tap picks nothing', () {
      final turn = _turn(recordedMe('me_choose_prompt_villager'));
      expect(turn.tap(_left), turn);
      expect(turn.step, TurnStep.idle);
    });
  });

  group('the choose', () {
    final me = recordedMe('me_choose_prompt_seer');
    final chosen = _turn(me).tap(_right).tap(_left).choose();

    test('nothing goes out for half a pick', () {
      final half = _turn(me).tap(_left);
      expect(half.choose(), half);
    });

    test('on its way the picks stand and every other card is shut', () {
      final turn = chosen.hear(_news(me, choose: ChooseState.sending));
      expect(turn.step, TurnStep.sending);
      expect(turn.result, TurnResult.coming);
      expect(turn.card(_right), CardStand.picked);
      expect(turn.card(_middle), CardStand.shut);
      expect(turn.tap(_middle), turn);
      expect(turn.tap(_right), turn);
    });

    test('lost stays lost while it goes again by itself, until it lands', () {
      var turn = chosen.hear(_news(me, choose: ChooseState.sending));
      turn = turn.hear(_news(me, choose: ChooseState.lost));
      expect(turn.step, TurnStep.lost);
      expect(turn.result, TurnResult.none);
      turn = turn.hear(_news(me, choose: ChooseState.sending));
      expect(turn.step, TurnStep.lost);
      turn = turn.hear(_news(me, choose: ChooseState.landed));
      expect(turn.step, TurnStep.chosen);
      expect(turn.picks, [_right, _left]);
    });

    test('"Try again" is on its way until it is known how it went', () {
      final lost = chosen.hear(_news(me, choose: ChooseState.lost));
      final again = lost.tryAgain();
      expect(again.step, TurnStep.sending);
      expect(again.again, isTrue);
      expect(again.tryAgain(), again);
      expect(again.triedAgain(), lost);
    });

    test('there is nothing to try again before it is lost', () {
      expect(chosen.tryAgain(), chosen);
    });

    test('refused, the board is armed again with the picks still on it', () {
      final turn = chosen
          .hear(_news(me, choose: ChooseState.sending))
          .hear(_news(me));
      expect(turn.step, TurnStep.picking);
      expect(turn.tap(_right).picks, [_left]);
    });
  });

  group('once the server has answered', () {
    for (final role in _roles) {
      test('${role.name}: told, with the picks and the move it did', () {
        final me = role.me();
        final answer = recordedMe(role.answer)['night_results'] as List;
        var turn = _turn(me);
        for (final pick in role.picks(me)) {
          turn = turn.tap(pick);
        }
        turn = turn.choose().hear(_news(me, choose: ChooseState.sending));
        expect(turn.told, isFalse);
        expect(turn.move, isNull);
        turn = turn.hear(
          _news(_stored(me, answer), choose: ChooseState.landed),
        );
        expect(turn.step, TurnStep.chosen);
        expect(turn.told, isTrue);
        expect(turn.result, TurnResult.up);
        expect(turn.picks, role.picks(me));
        expect(turn.move, switch (role.name) {
          'seer' => NightMove(NightVerb.looked, role.picks(me)),
          'robber' => NightMove(NightVerb.swapped, [_you, ...role.picks(me)]),
          _ => NightMove(NightVerb.swapped, role.picks(me)),
        });
        turn = turn.putAway();
        expect(turn.result, TurnResult.putAway);
        expect(turn.putAway(), turn);
      });
    }

    test('the way onward is there only while the card is up', () {
      final me = recordedMe('me_choose_prompt_seer');
      final answer = _stored(me, _results('choose_submitted_seer'));
      NightTurn on(NightTurn turn) => turn.hear(
        _news(
          answer,
          choose: ChooseState.landed,
          onward: NightCopy.joinTheTalk,
          over: true,
        ),
      );
      final sent = _turn(me).tap(_seat(me, 'Cleo')).choose();
      expect(sent.onward, isNull);
      final up = on(sent);
      expect(up.onward, NightCopy.joinTheTalk);
      expect(up.putAway().onward, isNull);
      expect(on(up.putAway()).onward, isNull, reason: 'put away it stays so');
    });

    test('the picks are what the server did, not what came too late', () {
      final me = recordedMe('me_choose_prompt_drunk');
      final did = _results('me_discussion_choose_drunk');
      final turn = _turn(me)
          .tap(_right)
          .choose()
          .hear(_news(me, choose: ChooseState.notStored))
          .hear(_news({...me, 'night_results': did}));
      expect(turn.step, TurnStep.chosen);
      expect(turn.picks, [_middle]);
      expect(turn.card(_right), CardStand.shut);
      expect(turn.move, const NightMove(NightVerb.swapped, [_you, _middle]));
    });

    test('a turn the server did nothing for has no pick and no move', () {
      final me = recordedMe('me_choose_prompt_werewolf_lone');
      final did = _results('me_talk_untimed');
      final turn = _turn(me)
          .tap(_left)
          .choose()
          .hear(_news(me, choose: ChooseState.notStored))
          .hear(_news({...me, 'night_results': did}));
      expect(turn.picks, isEmpty);
      expect(turn.move, isNull);
    });
  });

  group('told with nothing chosen', () {
    Map<String, dynamic> untold(Map<String, dynamic> me) => {
      ...me,
      'night_results': [
        for (final entry in me['night_results'] as List)
          if ((entry as Map)['wave'] == 1) entry,
      ],
    };

    final teams = <String, Map<String, dynamic>>{
      for (final role in ['werewolf_pack', 'mason', 'minion'])
        role: recordedMe('me_choose_prompt_$role'),
      'a lone Mason': {
        ...recordedMe('me_choose_prompt_mason'),
        'night_results': _results('me_discussion_choose_mason_lone'),
      },
      for (final role in [RoleId.werewolf, RoleId.mason])
        'the Doppelganger who copied ${role.name}': nightOver(role),
    };

    for (final MapEntry(key: name, value: me) in teams.entries) {
      test('$name: it waits for a look, there from the start or come '
          'during the turn', () {
        final before = _turn(untold(me));
        expect(before.result, TurnResult.none);
        final came = before.hear(_news(me));
        expect(came.result, TurnResult.waits);
        expect(came, _turn(me));

        final up = came.look();
        expect(up.result, TurnResult.up);
        expect(up.look(), up);
        final away = up.putAway();
        expect(away.result, TurnResult.putAway);
        expect(away.look(), away);
        expect(
          away.hear(_news(me, over: true)).result,
          TurnResult.putAway,
          reason: 'more news of the turn does not make it wait again',
        );
        expect(_turn(me).result, TurnResult.waits, reason: 'after a reload');
      });
    }

    test('there is nothing to look at before it is told', () {
      final turn = _turn(recordedMe('me_choose_prompt_villager'));
      expect(turn.look(), turn);
    });

    test('the Insomniac\'s card never waits: it comes up by itself', () {
      final me = recordedMe('me_choose_prompt_insomniac');
      final told = {
        ...me,
        'night_results': _results('me_discussion_choose_insomniac'),
      };
      expect(_turn(me).hear(_news(told)).result, TurnResult.up);
      expect(_turn(told).result, TurnResult.none);
    });

    test('what the Doppelganger\'s own look brought comes up by itself, the '
        'team her new role is told with it', () {
      final look = recordedMe('me_choose_prompt_doppelganger_look');
      final asked = lookAnswered(RoleId.minion);
      final turn = _turn(
        {...look, 'stage': asked['stage']},
      ).tap(_seat(look, copiedName(RoleId.minion))).choose().hear(_news(asked));
      expect(turn.told, isTrue);
      expect(turn.result, TurnResult.up);
      expect(turn.putAway().result, TurnResult.putAway);
    });

    test('a choice made is never one that waits, passed or not', () {
      final me = recordedMe('me_choose_prompt_werewolf_lone');
      for (final sample in [
        'me_discussion_choose_werewolf_lone',
        'me_talk_untimed',
      ]) {
        final told = _news({...me, 'night_results': _results(sample)});
        expect(NightTurn(told).result, TurnResult.none, reason: sample);
        expect(_turn(me).hear(told).result, TurnResult.up, reason: sample);
      }
    });
  });

  group('a new turn is a fresh one', () {
    final look = recordedMe('me_choose_prompt_doppelganger_look');

    test('the Doppelganger\'s second question: nothing picked, the card that '
        'came up still up', () {
      final name = copiedName(RoleId.seer);
      final asked = afterLook(RoleId.seer);
      final turn = _turn({
        ...look,
        'stage': asked['stage'],
      }).tap(_seat(look, name)).choose().hear(_news(asked));
      expect(turn.picks, isEmpty);
      expect(turn.step, TurnStep.idle);
      expect(turn.turn, NightHalf.first);
      expect(turn.result, TurnResult.up);
      expect(turn.move, isNull, reason: 'the new question has no answer yet');
    });

    test('a new stage: nothing of the old one is left', () {
      final me = recordedMe('me_choose_prompt_seer');
      final before = _turn({...me, 'stage': 'the one before'}).tap(_left);
      expect(before.hear(_news(me)), _turn(me));
      expect(_turn(me).turn, NightHalf.second);
    });
  });

  group('late', () {
    final me = recordedMe('me_choose_prompt_seer');

    test('at 0 with a choice owed, and never before 0', () {
      final turn = _turn(me);
      expect(turn.late(zero: false), isFalse);
      expect(turn.late(zero: true), isTrue);
      expect(turn.tap(_left).late(zero: true), isTrue);
    });

    test('a choose on its way is a choice made, a lost one is owed', () {
      final sent = _turn(me)
          .tap(_seat(me, 'Ben'))
          .choose()
          .hear(_news(me, choose: ChooseState.sending));
      expect(sent.late(zero: true), isFalse);
      final lost = sent.hear(_news(me, choose: ChooseState.lost));
      expect(lost.late(zero: true), isTrue);
      expect(lost.tryAgain().late(zero: true), isTrue);
    });

    test('a table without extra time, a turn kept past its end, the first '
        'half and a sleeper owe nothing', () {
      for (final news in [
        _news(me, extraSeconds: 0),
        _news(me, over: true),
        _news(recordedMe('me_choose_prompt_doppelganger_look')),
        _news(recordedMe('me_choose_prompt_villager')),
      ]) {
        expect(NightTurn(news).late(zero: true), isFalse);
      }
    });
  });

  group('two games that differ only in the others\' night give the same turn '
      'at every moment', () {
    for (final role in _roles) {
      test(role.name, () {
        final me = role.me();
        final other = _otherNight(me) as Map<String, dynamic>;
        final told = recordedMe(role.answer)['night_results'] as List;
        final toldOther = _otherNight(told) as List;
        // The Troublemaker is told of no role, so her two games read alike.
        expect(
          toldOther,
          role.name == 'troublemaker' ? told : isNot(equals(told)),
        );

        var (a, b) = (_turn(me), _turn(other));
        void both(NightTurn Function(NightTurn turn) act) {
          (a, b) = (act(a), act(b));
          expect(a, b);
          for (final card in _cards(me)) {
            expect(a.card(card), b.card(card));
          }
        }

        void hear(ChooseState choose, {bool done = false}) {
          a = a.hear(_news(done ? _stored(me, told) : me, choose: choose));
          b = b.hear(
            _news(done ? _stored(other, toldOther) : other, choose: choose),
          );
          both((turn) => turn);
        }

        both((turn) => turn);
        for (final pick in role.picks(me)) {
          both((turn) => turn.tap(pick));
        }
        both((turn) => turn.choose());
        hear(ChooseState.sending);
        hear(ChooseState.lost);
        both((turn) => turn.tryAgain());
        hear(ChooseState.sending);
        both((turn) => turn.triedAgain());
        hear(ChooseState.landed, done: true);
        both((turn) => turn.putAway());
        hear(ChooseState.none, done: true);
      });
    }

    for (final role in RoleId.values) {
      if (!copiedNights.containsKey(role)) continue;
      test('the Doppelganger who copied ${role.name}', () {
        // Her look is her own; what her new role showed her is not.
        List<dynamic> changed(List<dynamic> results) => [
          results.first,
          ..._otherNight(results.skip(1).toList()) as List,
        ];
        NightTurn play(List<dynamic> Function(List<dynamic> results) game) {
          Map<String, dynamic> of(Map<String, dynamic> me) => {
            ...me,
            'night_results': game(me['night_results'] as List),
          };
          return _turn(
            of(afterLook(role)),
          ).hear(_news(of(nightOver(role)))).putAway();
        }

        expect(play((results) => results), play(changed));
      });
    }
  });
}
