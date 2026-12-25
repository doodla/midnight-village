import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_ground.dart';
import 'package:midnight_village/features/game/presentation/end/bold_end_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/shell/night_screen.dart';

import '../../../helpers/outcome_samples.dart';
import '../../../helpers/shell_setup.dart';

// The painted board's switch is off in every build: the end is today's.
void main() {
  testWidgets('off: the end is today\'s, and no picture of the board is asked '
      'for', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final asked = <String>[];
    messenger.allMessagesHandler = (channel, handler, message) {
      if (channel == 'flutter/assets' && message != null) {
        asked.add(
          String.fromCharCodes(
            message.buffer.asUint8List(
              message.offsetInBytes,
              message.lengthInBytes,
            ),
          ),
        );
      }
      return handler?.call(message) ??
          messenger.delegate.send(channel, message);
    };
    addTearDown(() => messenger.allMessagesHandler = null);
    final results = recordedResults('results');
    final names = [
      for (final p in results['players'] as List)
        (p as Map<String, dynamic>)['display_name'] as String,
    ];
    final s = await ShellSetup.pump(
      tester,
      resultsMeFor(results, viewer: names.first, host: names.first),
      before: (s) => s.answerResults(results),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await s.settle(tester);
    expect(NightScreen.bold, isFalse);
    expect(find.byType(EndBoardView), findsOneWidget);
    expect(find.byType(BoldEndView), findsNothing);
    expect(find.byType(BoldEndWaiting), findsNothing);
    expect(find.byType(BoardGround), findsNothing);
    expect(asked, isNotEmpty);
    expect(asked.where((path) => path.contains('/board/')), isEmpty);
    await s.close(tester);
  });
}
