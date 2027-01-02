import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/app.dart';
import 'package:midnight_village/core/config/bold_board.dart';
import 'package:midnight_village/design_system/board/board_pictures.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/load_once_bundle.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/art_precache.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/skin/card_back.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/speed/recorded_table.dart';
import 'package:midnight_village/features/speed/recording.dart';
import 'package:midnight_village/features/speed/speed_scope.dart';

import '../../helpers/fake_wakelock_service.dart';
import 'speed_pump.dart';

/// The painted night as a speed trial would play it: the recorded game of ten,
/// the board turned on while the app runs, its pictures read before the table.
void main() {
  const game = 'a751fe8b-6b9e-4ebe-adca-7897d0a37ccf';

  Future<void> rest(WidgetTester tester) async {
    for (var i = 0; i < 250; i++) {
      if (i % 5 == 0) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
      }
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  for (final tried in const [false, true]) {
    testWidgets(
      tried
          ? 'turned on: nightfall, the own card held and dawn, and no picture '
                'of the night is still to be read'
          : 'not turned on: today\'s night, and no picture of the board is read',
      (tester) async {
        asAPhone(tester);
        boldBoardTried = tried;
        addTearDown(() => boldBoardTried = false);
        final art = SkinId.fallback.skin.art;
        final read = <String>[];
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.allMessagesHandler = (channel, handler, message) {
          if (channel == 'flutter/assets' && message != null) {
            read.add(const StringCodec().decodeMessage(message) ?? '');
          }
          return handler?.call(message) ??
              messenger.delegate.send(channel, message);
        };
        addTearDown(() => messenger.allMessagesHandler = null);

        if (tried) {
          await tester.runAsync(
            () => BoardAhead.night(
              art,
              screen: tester.view.physicalSize / tester.view.devicePixelRatio,
              back: CardBack.forGame(game),
              tokens: TokenId.people,
              bundle: appAssets,
            ),
          );
          addTearDown(BoardAhead.letGo);
          // What the own card shows is every secret's: read at the app's start.
          await tester.runAsync(
            () => precacheArt(
              secretArt(SkinId.fallback.skin, back: CardBack.forGame(game)),
              devicePixelRatio: tester.view.devicePixelRatio,
              bundle: appAssets,
            ),
          );
          expect(read.where((path) => path.contains('/board/')), isNotEmpty);
        }
        read.clear();

        final recording = Recording.parse(recordedText());
        await storeInMemory(recording);
        final table = RecordedTable(recording);
        await tester.pumpWidget(
          ProviderScope(
            overrides: speedScope(table, FakeWakelockService()),
            child: const App(),
          ),
        );
        await rest(tester);
        final before = read.length;
        table.advance('night');
        await rest(tester);
        expect(find.byType(BoldNight), tried ? findsOneWidget : findsNothing);
        expect(find.byType(NightBoard), tried ? findsNothing : findsOneWidget);
        if (tried) {
          final finger = await tester.startGesture(
            tester.getCenter(find.byKey(BoldNight.ownKey)),
          );
          await rest(tester);
          expect(tester.takeException(), isNull);
          await finger.up();
          await rest(tester);
        }
        final atNight = read.sublist(before);
        table.advance('talk');
        await rest(tester);
        expect(find.byType(TalkScreen), findsOneWidget);
        expect(find.byType(BoldNight), findsNothing);
        expect(read.where((path) => path.contains('/board/')), isEmpty);
        // Nor a friend's token, nor the portrait of the own card.
        expect(atNight, tried ? isEmpty : isNotEmpty);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      },
    );
  }
}
