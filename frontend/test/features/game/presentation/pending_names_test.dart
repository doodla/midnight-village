import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/pending_names.dart';

import '../../../helpers/sheet/sheet_data.dart' as sheet;

GameMe _me(Map<String, dynamic> json) => GameMe.fromJson(json);

int _id(GameMe me, String name) =>
    me.seats.firstWhere((seat) => seat.name == name).id;

void main() {
  group('the tags say who is done', () {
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

    test('with only you done: your seal, every other name', () {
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

    test('once everyone is done, every tag a seal', () {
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

  group('each tag', () {
    test('a seal when done, named while still to go, you among them', () {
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

    test('a seal for a practice player, whom the server plays at once', () {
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

    test('the table in seat order, the same on every phone', () {
      final json = sheet.recordedMe('me_talk_ready');
      json['player_id'] = _id(_me(json), sheet.cleo.name);
      final me = _me(json);
      expect(PendingNames.ordered(me).map((s) => s.name), [
        sheet.ana.name,
        sheet.ben.name,
        sheet.cleo.name,
        sheet.dev.name,
        sheet.esme.name,
      ]);
    });

    test('on 04, yours first, then the table in seat order', () {
      final json = sheet.recordedMe('me_talk_ready');
      json['player_id'] = _id(_me(json), sheet.cleo.name);
      final me = _me(json);
      expect(PendingNames.ordered(me, yoursFirst: true).map((s) => s.name), [
        sheet.cleo.name,
        sheet.ana.name,
        sheet.ben.name,
        sheet.dev.name,
        sheet.esme.name,
      ]);
    });
  });

  group('a player who left', () {
    Map<String, dynamic> esmeOut() {
      final json = sheet.pendingOnly(sheet.recordedMe('me_talk_ready'), {
        sheet.dev.name,
      });
      final progress = json['progress'] as Map<String, dynamic>;
      progress['needed'] = (progress['needed'] as int) - 1;
      progress['done'] = (progress['done'] as int) - 1;
      return json;
    }

    test('is gone when the count says one left and their phone dropped', () {
      final me = _me(esmeOut());
      final esme = _id(me, sheet.esme.name);
      final gone = PendingNames.goneOf(me, {esme: false});
      expect(gone, {esme});
      expect(PendingNames.stateOf(me, esme, gone: gone), TagState.gone);
    });

    test('is not told from a phone asleep after its tap', () {
      final me = _me(esmeOut());
      final esme = _id(me, sheet.esme.name);
      final ben = _id(me, sheet.ben.name);
      expect(PendingNames.goneOf(me, {esme: false, ben: false}), isEmpty);
    });

    test('is nobody while the count says no one left', () {
      final me = _me(
        sheet.pendingOnly(sheet.recordedMe('me_talk_ready'), {sheet.dev.name}),
      );
      expect(
        PendingNames.goneOf(me, {_id(me, sheet.esme.name): false}),
        isEmpty,
      );
    });
  });
}
