import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/config/bold_board.dart';
import 'package:midnight_village/design_system/board/board_ground.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/features/game/presentation/shell/night_screen.dart';

import '../../helpers/lib_scan.dart';
import '../../helpers/shell_setup.dart';

/// The painted board's switch: off in every build that does not name it, read
/// in one place, and with it off nothing of the board is there.
const _screen = 'lib/features/game/presentation/shell/night_screen.dart';
const _switch = 'lib/core/config/bold_board.dart';
const _pictures = 'lib/design_system/board/board_pictures.dart';
final _onlySpeed = everyElement(startsWith('lib/features/speed/'));

/// Where a build is made or named: the workflows, and what lies at the head of
/// each part of the repository (their folders hold no recipe).
List<File> _recipes() => [
  ...Directory('../.github').listSync(recursive: true),
  for (final file in [
    ...Directory('..').listSync(),
    ...Directory('../frontend').listSync(),
    ...Directory('../frontend/tool').listSync(),
    ...Directory('../backend').listSync(),
    ...Directory('../tool').listSync(),
  ])
    if (RegExp(
      r'(justfile|vercel\.json|Dockerfile|\.sh|\.ya?ml|\.toml)$',
    ).hasMatch(file.path))
      file,
].whereType<File>().toList();

void main() {
  test('it is off, and read in one place', () {
    expect(boldBoard, isFalse, reason: 'a build that does not name it');
    List<String> having(Pattern words) => [
      for (final file in libFiles())
        if (file.text.contains(words)) file.path,
    ];
    expect(having(RegExp(r'\bboldBoard( \|\||;|\))')), [_screen]);
    final importing = having('config/bold_board.dart');
    expect(importing, contains(_screen));
    expect(importing.where((path) => path != _screen), _onlySpeed);
  });

  test('while the app runs only the speed page may turn it on', () {
    expect(boldBoardTried, isFalse);
    final told = {
      for (final file in libFiles())
        if (file.text.contains('boldBoardTried')) file.path,
    };
    expect(told, containsAll([_switch, _screen]));
    expect(told.difference({_switch, _screen}), _onlySpeed);
    expect([
      for (final file in libFiles())
        if (file.path != _pictures && file.text.contains('BoardAhead'))
          file.path,
    ], _onlySpeed);
    for (final path in [_switch, _screen]) {
      expect(
        RegExp(
          r'boldBoardTried = (?!false;)',
        ).hasMatch(File(path).readAsStringSync()),
        isFalse,
        reason: path,
      );
    }
  });

  test('the board alone sets words at a size of its own', () {
    const type = 'board_type.dart';
    const board = 'lib/design_system/board/';
    final using = [
      for (final file in libFiles())
        if (file.text.contains(type)) file,
    ];
    expect(using, isNotEmpty);
    for (final file in using) {
      expect(file.path, startsWith(board), reason: 'imports $type');
      expect(file.text, isNot(contains(RegExp("export '[^']*$type"))));
    }
  });

  test('no workflow, recipe or deploy file turns it on', () {
    final files = _recipes();
    expect(
      files.map((file) => file.path),
      containsAll(['../justfile', '../frontend/tool/vercel_build.sh']),
    );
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
