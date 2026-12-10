import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/pending_names.dart';

import '../../../helpers/sheet/sheet_data.dart' as sheet;

GameMe _me(Map<String, dynamic> json) => GameMe.fromJson(json);

int _id(GameMe me, String name) =>
    me.seats.firstWhere((seat) => seat.name == name).id;

void main() {
  group('the tags say who is done', () {
    test('not while nobody is done: the count says everyone', () {
      expect(
        PendingNames.shows(_me(sheet.recordedMe('me_discussion_choose_seer'))),
        isFalse,
      );
    });

    test('not while only you are done: the count says everyone but you', () {
      expect(
        PendingNames.shows(_me(sheet.recordedMe('me_talk_ready'))),
        isFalse,
      );
    });

    test('once someone else is done, whether or not you are', () {
      final readyThreeLeft = sheet.pendingOnly(
        sheet.recordedMe('me_talk_ready'),
        {sheet.ben.name, sheet.cleo.name, sheet.esme.name},
      );
      final youLast = sheet.pendingOnly(
        sheet.recordedMe('me_discussion_choose_seer'),
        {sheet.ana.name},
      );
      expect(PendingNames.shows(_me(readyThreeLeft)), isTrue);
      expect(PendingNames.shows(_me(youLast)), isTrue);
    });

    test('once everyone is done, every tag sealed', () {
      final me = _me(
        sheet.pendingOnly(sheet.recordedMe('me_talk_ready'), const {}),
      );
      expect(PendingNames.shows(me), isTrue);
      for (final seat in me.seats) {
        expect(PendingNames.sealedOf(me, seat.id), isTrue, reason: seat.name);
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
        expect(PendingNames.sealedOf(me, seat.id), isNull, reason: seat.name);
      }
    });
  });

  group('each tag', () {
    test('sealed when done, raised while still to go, you among them', () {
      final me = _me(
        sheet.pendingOnly(sheet.recordedMe('me_discussion_choose_seer'), {
          sheet.ana.name,
          sheet.cleo.name,
        }),
      );
      expect(PendingNames.sealedOf(me, _id(me, sheet.ana.name)), isFalse);
      expect(PendingNames.sealedOf(me, _id(me, sheet.cleo.name)), isFalse);
      expect(PendingNames.sealedOf(me, _id(me, sheet.ben.name)), isTrue);
    });

    test('plain for a practice player, never named as pending', () {
      final json = sheet.pendingOnly(sheet.recordedMe('me_talk_ready'), {
        sheet.cleo.name,
      });
      final players = (json['players'] as List).cast<Map<String, dynamic>>();
      players.firstWhere(
        (p) => p['display_name'] == sheet.esme.name,
      )['practice'] = true;
      final me = _me(json);
      expect(PendingNames.sealedOf(me, _id(me, sheet.esme.name)), isNull);
      expect(PendingNames.sealedOf(me, _id(me, sheet.cleo.name)), isFalse);
    });

    test('plain for everyone while only you are done', () {
      final me = _me(sheet.recordedMe('me_talk_ready'));
      for (final seat in me.seats) {
        expect(PendingNames.sealedOf(me, seat.id), isNull, reason: seat.name);
      }
    });
  });
}
