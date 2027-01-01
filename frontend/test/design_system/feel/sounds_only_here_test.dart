import 'package:flutter_test/flutter_test.dart';

import '../../helpers/lib_scan.dart';

// Every sound goes through `Sounds` (lib/design_system/feel/sounds.dart,
// feel.md section 6), as every vibration goes through `Haptics`: it is the
// one place that never throws, never waits and knows what is muted. Nothing
// else in lib/ reaches the engine, its backends or the browser's audio.
void main() {
  const reaches = [
    'core/audio/',
    'SoundEngine',
    'AudioBackend',
    'AudioContext',
    'AudioBufferSourceNode',
    'HTMLAudioElement',
  ];

  test('nothing in lib/ outside core/audio and Sounds touches the audio', () {
    final offenders = [
      for (final file in libFiles(
        allowed: const {
          'lib/core/audio/': 'the engine and its backends',
          'lib/design_system/feel/sounds.dart': 'Sounds, the one door to them',
        },
      ))
        for (final word in reaches)
          if (file.text.contains(word)) '${file.path}: $word',
    ];
    expect(offenders, isEmpty);
  });

  test('only the table\'s shell drives the theme', () {
    expect([
      for (final file in libFiles(
        allowed: const {
          'lib/design_system/feel/sounds.dart': 'where it is',
          'lib/features/game/presentation/shell/table_sound.dart':
              'the one owner',
        },
      ))
        if (file.text.contains('claimTheme')) file.path,
    ], isEmpty);
  });

  test('the engine is pure Dart: no Flutter in core/audio but the '
      'settings', () {
    final flutter = [
      for (final file in libFiles(
        under: const ['lib/core/audio'],
        deep: false,
        suffixes: const {},
        allowed: const {
          'lib/core/audio/sound_settings.dart':
              'the settings, which a widget reads',
        },
      ))
        if (file.text.contains('package:flutter')) file.path,
    ];
    expect(flutter, isEmpty);
  });
}
