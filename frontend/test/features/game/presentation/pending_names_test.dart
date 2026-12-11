import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/player_seal.dart';
import 'package:midnight_village/design_system/primitives/seal_turn.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/pending_names.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;

GameMe _me(Map<String, dynamic> json) => GameMe.fromJson(json);

int _id(GameMe me, String name) =>
    me.seats.firstWhere((seat) => seat.name == name).id;

void main() {
  group('the seals say who is done', () {
    test('from the stage\'s first moment, nobody done yet', () {
      final me = _me(sheet.recordedMe('me_discussion_choose_seer'));
      expect(PendingNames.shows(me), isTrue);
      for (final seat in me.seats) {
        expect(
          PendingNames.stateOf(me, seat.id),
          TagState.pending,
          reason: seat.name,
        );
      }
    });

    test('with only you done: yours wax, every other paper', () {
      final me = _me(sheet.recordedMe('me_talk_ready'));
      expect(PendingNames.shows(me), isTrue);
      expect(PendingNames.stateOf(me, me.playerId), TagState.done);
      for (final seat in me.seats.where((s) => s.id != me.playerId)) {
        expect(
          PendingNames.stateOf(me, seat.id),
          TagState.pending,
          reason: seat.name,
        );
      }
    });

    test('once everyone is done, every seal wax', () {
      final me = _me(
        sheet.pendingOnly(sheet.recordedMe('me_talk_ready'), const {}),
      );
      for (final seat in me.seats) {
        expect(
          PendingNames.stateOf(me, seat.id),
          TagState.done,
          reason: seat.name,
        );
      }
    });

    test('not when the server did not say who: unknown, not nobody', () {
      final json = sheet.pendingOnly(sheet.recordedMe('me_talk_ready'), {
        sheet.ben.name,
      });
      (json['progress'] as Map<String, dynamic>).remove('pending');
      final me = _me(json);
      expect(PendingNames.shows(me), isFalse);
      for (final seat in me.seats) {
        expect(
          PendingNames.stateOf(me, seat.id),
          TagState.plain,
          reason: seat.name,
        );
      }
    });
  });

  group('each seal', () {
    test('wax when done, paper while still to go, you among them', () {
      final me = _me(
        sheet.pendingOnly(sheet.recordedMe('me_discussion_choose_seer'), {
          sheet.ana.name,
          sheet.cleo.name,
        }),
      );
      expect(
        PendingNames.stateOf(me, _id(me, sheet.ana.name)),
        TagState.pending,
      );
      expect(
        PendingNames.stateOf(me, _id(me, sheet.cleo.name)),
        TagState.pending,
      );
      expect(PendingNames.stateOf(me, _id(me, sheet.ben.name)), TagState.done);
    });

    test('wax for a practice player, whom the server plays at once', () {
      final json = sheet.pendingOnly(sheet.recordedMe('me_talk_ready'), {
        sheet.cleo.name,
      });
      final players = (json['players'] as List).cast<Map<String, dynamic>>();
      players.firstWhere(
        (p) => p['display_name'] == sheet.esme.name,
      )['practice'] = true;
      final me = _me(json);
      expect(PendingNames.stateOf(me, _id(me, sheet.esme.name)), TagState.done);
      expect(
        PendingNames.stateOf(me, _id(me, sheet.cleo.name)),
        TagState.pending,
      );
    });

    test('as many to a line as fit, the lines as even as they can be', () {
      expect(PendingNames.linesOf(0, 360), isEmpty);
      expect(PendingNames.linesOf(5, 360), [5]);
      expect(PendingNames.linesOf(7, 336), [7]);
      expect(PendingNames.linesOf(10, 336), [5, 5]);
      expect(PendingNames.linesOf(9, 288), [5, 4]);
      expect(PendingNames.linesOf(3, 10), [1, 1, 1]);
      expect(PendingNames.roomFor(10, 336), 2 * PlayerSeal.cell);
      expect(PendingNames.roomFor(5, 360), PlayerSeal.cell);
    });
  });

  group('a player who left', () {
    test('is torn on every phone the server told, whatever it heard', () {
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
        final torn = [
          for (final seat in me.seats)
            if (PendingNames.stateOf(me, seat.id) == TagState.gone) seat.id,
        ];
        expect(
          torn,
          hasLength(me.seats.length - me.progress!.needed),
          reason: name,
        );
        expect(torn, me.progress!.gone, reason: name);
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
      expect(PendingNames.stateOf(me, _id(me, sheet.esme.name)), TagState.gone);
      expect(PendingNames.stateOf(me, _id(me, sheet.ben.name)), TagState.done);
      expect(
        PendingNames.stateOf(me, _id(me, sheet.dev.name)),
        TagState.pending,
      );
    });

    test('is nobody from a server that does not say who left', () {
      final me = _me(esmeOut(told: false));
      expect(me.progress!.gone, isEmpty);
      expect(PendingNames.stateOf(me, _id(me, sheet.esme.name)), TagState.done);
    });
  });
}
