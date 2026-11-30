import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';

import '../../helpers/lib_scan.dart';

// One layout, two skins: layout code reads the active skin's values and never
// asks which skin is active. This scans lib/ for code that names a skin or
// compares skins, outside the few files whose job that is.

const _allowed = {
  'lib/design_system/skin/skins/': 'the skins\' own definitions',
  'lib/design_system/skin/skin_id.dart': 'the registry of the skins',
  'lib/design_system/skin/skin_choice.dart':
      'the theme that holds the one look',
  'lib/design_system/skin/skin_choice.g.dart':
      'the theme\'s generated provider',
  'lib/main.dart': 'main, which decodes the look\'s art at start',
};

/// Every skin's name in the registry, so a new skin is scanned for too.
final _names = SkinId.values.map((id) => id.name).join('|');

final _identity = [
  // Naming a skin: SkinId.shadowPaper, shadowPaper.
  RegExp('\\b(SkinId|$_names)\\b'),
  // Comparing skins: skin == x, x != skin, identical(skin, x); a null check
  // is not a comparison.
  RegExp(
    r'\bskin\b\s*[!=]=(?!\s*null\b)|[!=]=\s*\w*\.?skin\b|identical\([^)]*\bskin\b',
  ),
];

List<String> findIdentityChecks(Map<String, String> files) => [
  for (final MapEntry(key: path, value: source) in files.entries)
    for (final (number, line) in withoutComments(source).split('\n').indexed)
      if (_identity.any((pattern) => pattern.hasMatch(line)))
        '$path:${number + 1}: ${line.trim()}',
];

void main() {
  test('no layout code branches on which skin is active', () {
    final files = {
      for (final file in libFiles(allowed: _allowed)) file.path: file.text,
    };
    expect(files, isNotEmpty);
    expect(findIdentityChecks(files), isEmpty);
  });

  test('the scan catches the ways a screen could ask', () {
    const offenders = {
      'lib/a.dart': 'if (ref.watch(skinChoiceProvider) == SkinId.nightPrint) {',
      'lib/b.dart': 'final round = context.skin == shadowPaper;',
      'lib/c.dart': 'if (identical(context.skin, other)) {}',
      'lib/d.dart': 'return other != skin ? a : b;',
    };
    expect(findIdentityChecks(offenders), hasLength(offenders.length));
  });

  test('the scan lets skin values through', () {
    const fine = {
      'lib/a.dart': 'final r = context.skin.shape.radius;',
      'lib/b.dart': 'color: context.ground.text,',
      'lib/c.dart': '// SkinId.nightPrint is named in a comment only',
      'lib/d.dart': 'if (skin == null) throw StateError(\'no skin\');',
    };
    expect(findIdentityChecks(fine), isEmpty);
  });
}
