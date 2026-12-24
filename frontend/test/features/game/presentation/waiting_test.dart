import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/waiting_tags.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;

GameMe _me(Map<String, dynamic> json) => GameMe.fromJson(json);

int _id(GameMe me, String name) =>
    me.seats.firstWhere((seat) => seat.name == name).id;

void main() {
  group('the tags say who is still to go', () {
    test('from the stage\'s first moment, nobody done yet', () {
      final me = _me(sheet.recordedMe('me_discussion_choose_seer'));
      expect(WaitingTags.shows(me), isTrue);
      for (final seat in me.seats) {
        expect(
          Waiting.stateOf(me, seat.id),
          TagState.pending,
          reason: seat.name,
        );
      }
    });

    test('with only you done: every other still to go', () {
      final me = _me(sheet.recordedMe('me_talk_ready'));
      expect(WaitingTags.shows(me), isTrue);
      expect(Waiting.stateOf(me, me.playerId), TagState.done);
      for (final seat in me.seats.where((s) => s.id != me.playerId)) {
        expect(
          Waiting.stateOf(me, seat.id),
          TagState.pending,
          reason: seat.name,
        );
      }
    });

    test('once everyone is done, nobody still to go', () {
      final me = _me(
        sheet.pendingOnly(sheet.recordedMe('me_talk_ready'), const {}),
      );
      for (final seat in me.seats) {
        expect(Waiting.stateOf(me, seat.id), TagState.done, reason: seat.name);
      }
    });

    test('not when the server did not say who: unknown, not nobody', () {
      final json = sheet.pendingOnly(sheet.recordedMe('me_talk_ready'), {
        sheet.ben.name,
      });
      (json['progress'] as Map<String, dynamic>).remove('pending');
      final me = _me(json);
      expect(WaitingTags.shows(me), isFalse);
      for (final seat in me.seats) {
        expect(Waiting.stateOf(me, seat.id), TagState.plain, reason: seat.name);
      }
    });
  });

  group('each player', () {
    test('done, or still to go, you among them', () {
      final me = _me(
        sheet.pendingOnly(sheet.recordedMe('me_discussion_choose_seer'), {
          sheet.ana.name,
          sheet.cleo.name,
        }),
      );
      expect(Waiting.stateOf(me, _id(me, sheet.ana.name)), TagState.pending);
      expect(Waiting.stateOf(me, _id(me, sheet.cleo.name)), TagState.pending);
      expect(Waiting.stateOf(me, _id(me, sheet.ben.name)), TagState.done);
    });

    test('done, a practice player, whom the server plays at once', () {
      final json = sheet.pendingOnly(sheet.recordedMe('me_talk_ready'), {
        sheet.cleo.name,
      });
      final players = (json['players'] as List).cast<Map<String, dynamic>>();
      players.firstWhere(
        (p) => p['display_name'] == sheet.esme.name,
      )['practice'] = true;
      final me = _me(json);
      expect(Waiting.stateOf(me, _id(me, sheet.esme.name)), TagState.done);
      expect(Waiting.stateOf(me, _id(me, sheet.cleo.name)), TagState.pending);
    });
  });

  group('"Waiting on everyone else"', () {
    GameMe left(Set<String> pending) =>
        _me(sheet.pendingOnly(sheet.recordedMe('me_talk_ready'), pending));
    final others = {
      for (final seat in sheet.fiveSeats)
        if (seat.id != sheet.ana.id) seat.name,
    };

    test('while this phone is done and nobody else is', () {
      expect(Waiting.onEveryoneElse(left(others)), isTrue);
    });

    test('not once another is done, nor while you are still to go', () {
      expect(
        Waiting.onEveryoneElse(left({...others}..remove(sheet.dev.name))),
        isFalse,
      );
      expect(Waiting.onEveryoneElse(left({...others, 'Ana'})), isFalse);
      expect(Waiting.onEveryoneElse(left(const {})), isFalse);
    });

    test('one other is named, and one who left is not waited on', () {
      final json = sheet.pendingOnly(sheet.recordedMe('me_talk_ready'), {
        sheet.ben.name,
      });
      final progress = json['progress'] as Map<String, dynamic>;
      progress['needed'] = 2;
      progress['done'] = 1;
      progress['gone'] = [sheet.cleo.id, sheet.dev.id, sheet.esme.id];
      expect(Waiting.onEveryoneElse(_me(json)), isFalse);
      progress['needed'] = 3;
      progress['pending'] = [sheet.ben.id, sheet.cleo.id];
      progress['gone'] = [sheet.dev.id, sheet.esme.id];
      expect(Waiting.onEveryoneElse(_me(json)), isTrue);
    });
  });

  group('a player who left', () {
    test('is gone on every phone the server told, whatever it heard', () {
      final told =
          [
            for (final sample in ContractSamples.index)
              if (sample.path == '/onuw/games/{game_id}/me/' &&
                  sample.status == 200)
                (sample.name, _me(ContractSamples.map(sample.name))),
          ].where((told) {
            final progress = told.$2.progress;
            return progress?.pending != null &&
                told.$2.seats.length > progress!.needed;
          }).toList();
      expect(told, isNotEmpty);
      for (final (name, me) in told) {
        final gone = [
          for (final seat in me.seats)
            if (Waiting.stateOf(me, seat.id) == TagState.gone) seat.id,
        ];
        expect(
          gone,
          hasLength(me.seats.length - me.progress!.needed),
          reason: name,
        );
        expect(gone, me.progress!.gone, reason: name);
      }
    });

    Map<String, dynamic> esmeOut({bool told = true}) {
      final json = sheet.pendingOnly(sheet.recordedMe('me_talk_ready'), {
        sheet.dev.name,
      });
      final progress = json['progress'] as Map<String, dynamic>;
      progress['needed'] = (progress['needed'] as int) - 1;
      progress['done'] = (progress['done'] as int) - 1;
      if (told) {
        progress['gone'] = [
          for (final player in (json['players'] as List).cast<Map>())
            if (player['display_name'] == sheet.esme.name) player['player_id'],
        ];
      } else {
        progress.remove('gone');
      }
      return json;
    }

    test('is the one the server names, the rest done or still to go', () {
      final me = _me(esmeOut());
      expect(Waiting.stateOf(me, _id(me, sheet.esme.name)), TagState.gone);
      expect(Waiting.stateOf(me, _id(me, sheet.ben.name)), TagState.done);
      expect(Waiting.stateOf(me, _id(me, sheet.dev.name)), TagState.pending);
    });

    test('is nobody from a server that does not say who left', () {
      final me = _me(esmeOut(told: false));
      expect(me.progress!.gone, isEmpty);
      expect(Waiting.stateOf(me, _id(me, sheet.esme.name)), TagState.done);
    });
  });
}
