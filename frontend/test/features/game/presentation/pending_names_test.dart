import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/pending_names.dart';

import '../../../helpers/sheet/sheet_data.dart' as sheet;

GameMe _me(Map<String, dynamic> json) => GameMe.fromJson(json);

void main() {
  group('who is still to go is named', () {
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

    test('not when the server did not say who', () {
      final json = sheet.pendingOnly(sheet.recordedMe('me_talk_ready'), {
        sheet.ben.name,
      });
      (json['progress'] as Map<String, dynamic>).remove('pending');
      expect(PendingNames.shows(_me(json)), isFalse);
    });
  });
}
