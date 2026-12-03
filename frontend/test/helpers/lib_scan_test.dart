import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'lib_scan.dart';

/// The listing every scan of the app reads (lib_scan.dart) is the whole of
/// `lib/`: what git holds there, tracked or new, and nothing it ignores.
void main() {
  test('every scan reads every file git holds in lib/', () {
    final git = Process.runSync('git', [
      'ls-files',
      '--cached',
      '--others',
      '--exclude-standard',
      '--',
      'lib',
    ]);
    expect(git.exitCode, 0, reason: '${git.stderr}');
    final held = [
      for (final line in '${git.stdout}'.split('\n'))
        if (line.isNotEmpty && File(line).existsSync()) line,
    ]..sort();
    expect(held.where((p) => p.endsWith('.dart')), hasLength(greaterThan(300)));
    expect([for (final f in libFiles(suffixes: const {})) f.path], held);
  });

  test('a folder of its own lists its files and, deep, those below it', () {
    final own = libFiles(under: const ['lib/core/audio'], deep: false);
    expect(own, isNotEmpty);
    expect(own.every((f) => f.path.startsWith('lib/core/audio/')), isTrue);
    final deep = libFiles(under: const ['lib/design_system']);
    expect(deep.any((f) => f.path.contains('/skin/skins/')), isTrue);
    expect(
      libFiles(under: const ['lib/design_system'], deep: false),
      isNot(contains(predicate((LibFile f) => f.path.contains('/skin/')))),
    );
  });

  test('generated code is left out on asking', () {
    bool made(LibFile f) => f.path.endsWith('.g.dart');
    expect(libFiles().any(made), isTrue);
    expect(libFiles(generated: false).any(made), isFalse);
    expect(
      libFiles(generated: false).any((f) => f.path.endsWith('.freezed.dart')),
      isFalse,
    );
  });

  test('a file or folder allowed is not read, and only that', () {
    const haptics = 'lib/design_system/feel/haptics.dart';
    final all = libFiles();
    final some = libFiles(
      allowed: const {
        haptics: 'the one home of the vibrations',
        'lib/features/debug/': 'the developer toolbar, not a player screen',
      },
    );
    final gone = {
      for (final f in all) f.path,
    }.difference({for (final f in some) f.path});
    expect(gone, contains(haptics));
    expect(
      gone.where((p) => p != haptics),
      everyElement(startsWith('lib/features/debug/')),
    );
    expect(gone.length, greaterThan(1));
  });

  test('an allowed entry with no reason, or naming nothing, is refused', () {
    expect(
      () => libFiles(allowed: const {'lib/main.dart': ''}),
      throwsArgumentError,
    );
    expect(
      () => libFiles(allowed: const {'lib/gone.dart': 'it was here once'}),
      throwsArgumentError,
    );
    expect(
      () => libFiles(allowed: const {'lib/features': 'a folder without /'}),
      throwsArgumentError,
      reason: 'a folder is named with its /, or it names nothing',
    );
  });

  test('a folder that is not there is refused, never read as empty', () {
    expect(() => libFiles(under: const ['lib/featurs']), throwsArgumentError);
  });

  test('code is the text with its comments blanked and its strings whole', () {
    const source =
        "// a comment HapticFeedback\n"
        "final a = 'http://x'; // trailing\n"
        "/* block\n   two */ final b = \"/* kept */\";\n"
        "/// doc\n";
    final code = withoutComments(source);
    expect(code.length, source.length);
    expect(code.split('\n'), hasLength(source.split('\n').length));
    expect(code, isNot(contains('HapticFeedback')));
    expect(code, isNot(contains('trailing')));
    expect(code, isNot(contains('block')));
    expect(code, isNot(contains('doc')));
    expect(code, contains("'http://x'"));
    expect(code, contains('"/* kept */"'));
    expect(withoutComments('OutlinedButton(x) // y'), isNot(contains('y')));
  });
}
