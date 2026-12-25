import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/config/bold_board.dart';
import 'package:midnight_village/design_system/board/board_ground.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/features/game/presentation/shell/night_screen.dart';

import '../../helpers/shell_setup.dart';

/// The painted board's switch: off in every build that does not name it, read
/// once a screen, and with it off nothing of the board is there.
const _lobby = 'lib/features/lobby/presentation';
const _night = 'lib/features/game/presentation/shell/night_screen.dart';
const _switch = 'lib/core/config/bold_board.dart';

Iterable<File> _filesUnder(String folder, bool Function(String path) wanted) =>
    Directory(folder)
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => wanted(file.path));

void main() {
  test('it is off, and read once a screen', () {
    expect(boldBoard, isFalse, reason: 'a build that does not name it');
    final readers = [
      for (final file in _filesUnder('lib', (path) => path.endsWith('.dart')))
        if (RegExp(r'= boldBoard[;,]').hasMatch(file.readAsStringSync()))
          file.path,
    ];
    expect(
      readers,
      unorderedEquals([
        _night,
        '$_lobby/join_view.dart',
        '$_lobby/at_table_view.dart',
        '$_lobby/deck_view.dart',
      ]),
    );
    final namers = [
      for (final file in _filesUnder('lib', (path) => path.endsWith('.dart')))
        if (file.readAsStringSync().contains('config/bold_board.dart'))
          file.path,
    ];
    expect(
      namers,
      unorderedEquals([
        _night,
        '$_lobby/join_screen.dart',
        '$_lobby/at_table_screen.dart',
        '$_lobby/deck_screen.dart',
      ]),
    );
  });

  test('no workflow, recipe or deploy file turns it on', () {
    final files = [
      ..._filesUnder('../.github', (_) => true),
      ..._filesUnder(
        '..',
        (path) => RegExp(
          r'^\.\./(frontend/|backend/|scripts/|tool/)?'
          r'[^/]*(justfile|vercel\.json|Dockerfile|\.sh|\.ya?ml|\.toml)$',
        ).hasMatch(path),
      ),
    ];
    expect(files, isNotEmpty);
    for (final file in files) {
      expect(
        file.readAsStringSync(),
        isNot(contains('BOLD_BOARD')),
        reason: file.path,
      );
    }
    expect(File(_switch).readAsStringSync(), isNot(contains('defaultValue')));
  });

  testWidgets('off: the night is today\'s, and no picture of the board is '
      'asked for', (tester) async {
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
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_choose_prompt_seer'),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await s.settle(tester);
    expect(NightScreen.bold, isFalse);
    expect(find.byType(NightBoard), findsOneWidget);
    expect(find.byType(BoldNight), findsNothing);
    expect(find.byType(BoardGround), findsNothing);
    expect(asked, isNotEmpty);
    expect(asked.where((path) => path.contains('/board/')), isEmpty);
    await s.close(tester);
  });
}
