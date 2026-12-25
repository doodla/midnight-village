// PROBE, not a guard: it has never run and checks nothing. It prints which
// pictures the change from 04 to the night board decodes with ten players
// (`debugPacedDecode`), what is already held, and the image cache's size.

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/art_precache.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/werewolf_portrait.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/shell/art_ahead.dart';

import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';

const _deck = {
  RoleId.werewolf: 2,
  RoleId.seer: 1,
  RoleId.robber: 1,
  RoleId.troublemaker: 1,
  RoleId.drunk: 1,
  RoleId.insomniac: 1,
  RoleId.minion: 1,
  RoleId.mason: 2,
  RoleId.villager: 3,
};

Map<String, dynamic> _night() => sheet.withDeck(
  sheet.tableOf(recordedMe('me_choose_prompt_troublemaker'), add: 5),
  _deck,
);
Map<String, dynamic> _look() {
  final look = recordedMe('me_look_stage');
  final night = _night();
  return {
    ...night,
    'current_wave': 0,
    'stage': look['stage'],
    'ready': false,
    'action_prompt': null,
    'progress': look['progress'],
  };
}

void main() {
  testWidgets('probe: the pictures decoded from 04 to the night board', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    imageCache
      ..clear()
      ..clearLiveImages();
    final skin = SkinId.fallback.skin;
    await tester.runAsync(
      () => precacheArt(
        secretArt(skin),
        devicePixelRatio: 2.625,
        bundle: rootBundle,
      ),
    );
    debugPrint(
      'start: ${imageCache.currentSize} ${imageCache.currentSizeBytes}',
    );
    final log = <Object>[];
    debugPacedDecode = log.add;
    addTearDown(() => debugPacedDecode = null);
    final s = await ShellSetup.pump(tester, _look());
    Future<void> frames(int n) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    await frames(200);
    debugPrint(
      '04: ${s.screenOn(tester)} ${imageCache.currentSize} pending ${imageCache.pendingImageCount} ${imageCache.currentSizeBytes} paced ${log.length}',
    );
    final before = imageCache.currentSize;
    final names = <Object, String>{};
    final held = <String>[];
    for (final wolf in WerewolfPortrait.values) {
      for (final (image, box) in ArtAhead.of(
        AppScreen.nightBoard,
        GameMe.fromJson(_night()),
        skin,
        wolf,
      )) {
        final key = await image
            .decodedFor(box, 2.625)
            .obtainKey(const ImageConfiguration(devicePixelRatio: 2.625));
        final n =
            '${image.path} ${image.decodeWidth(box, 2.625)} of ${image.pixels}';
        if (names.containsKey(key)) continue;
        names[key] = n;
        if (imageCache.statusForKey(key).tracked) held.add(n);
      }
    }
    debugPrint('held at 04 (${held.length}):\n${held.join("\n")}');
    s.answerMe(_night());
    s.resume();
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 0; i < 8; i++) {
      await frames(15);
      debugPrint(
        '06 +${(i + 1) * 15} frames: ${s.screenOn(tester)} new ${imageCache.currentSize - before} pend ${imageCache.pendingImageCount} paced ${log.length} bytes ${imageCache.currentSizeBytes}',
      );
    }
    for (final k in log) {
      debugPrint('PACED ${names[k]}');
    }
    await s.close(tester);
  });
}
