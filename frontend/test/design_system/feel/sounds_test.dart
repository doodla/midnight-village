import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/audio/audio_backend.dart';
import 'package:midnight_village/core/audio/sound_set.dart';
import 'package:midnight_village/core/storage/device_preferences.dart';
import 'package:midnight_village/design_system/feel/sounds.dart';
import 'package:midnight_village/design_system/primitives/sound_shapes.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/audio/fake_audio_backend.dart';

/// The bundled assets `pubspec.yaml` lists: files, and folders (whose
/// direct files are bundled).
List<String> pubspecAssets(String pubspec) {
  final lines = pubspec.split('\n');
  final start = lines.indexWhere((l) => l.trim() == 'assets:');
  return [
    for (final line in lines.skip(start + 1))
      if (RegExp(r'^\s+- (\S+)').firstMatch(line) case final m?)
        m.group(1)!
      else if (line.trim().isNotEmpty && !line.trim().startsWith('#'))
        null,
  ].takeWhile((a) => a != null).cast<String>().toList();
}

/// The paths of [sounds] that are not a bundled file.
List<String> missingAssets(SoundSet sounds, String pubspec) {
  final listed = pubspecAssets(pubspec);
  bool bundled(String path) => listed.any(
    (a) =>
        a == path ||
        (a.endsWith('/') &&
            File(path).parent.path == a.substring(0, a.length - 1)),
  );
  return [
    for (final path in sounds.paths)
      if (!File(path).existsSync() || !bundled(path)) path,
  ];
}

/// The shell of a phone at a table it opened.
ThemeDriver _atOwnTable() {
  Sounds.opened('K7QX4M');
  return Sounds.claimTheme()..at('K7QX4M');
}

void main() {
  final pubspec = File('pubspec.yaml').readAsStringSync();

  test('every file in the catalogue is a bundled asset', () {
    expect(pubspecAssets(pubspec), contains('assets/fonts/gloock/OFL.txt'));
    expect(missingAssets(Sounds.catalogue, pubspec), isEmpty);
  });

  test('the bundle check catches a file that is not bundled', () {
    const sounds = SoundSet(
      cues: {
        Sfx('knock'): SoundFile(['assets/sounds/knock.ogg']),
      },
      theme: {
        ThemeVariant.table: SoundFile(['assets/fonts/gloock/OFL.txt']),
      },
    );
    expect(missingAssets(sounds, pubspec), ['assets/sounds/knock.ogg']);
  });

  test('one tune, one file: the table, the night, the dawn, the '
      'heart and the vote', () {
    final theme = Sounds.catalogue.theme;
    expect(theme.keys, [
      ThemeVariant.table,
      ThemeVariant.night,
      ThemeVariant.dawn,
      ThemeVariant.heart,
      ThemeVariant.vote,
    ]);
    expect({for (final file in theme.values) ...file.paths}, hasLength(2));
    expect(Sounds.catalogue.cues, isEmpty);
  });

  test('every sound on the board has a picture and a spoken name, and no '
      'file, picture or name is left over', () {
    final names = {for (final sound in Sounds.board) sound.name};
    for (final name in names) {
      expect(soundShape(name), isNotNull, reason: name);
      expect(soundNames[name], isNotNull, reason: name);
    }
    final files = {
      for (final file in Directory('assets/sounds/board').listSync()) file.path,
    };
    expect(files, {
      for (final file in Sounds.catalogue.board.values) ...file.paths,
    });
  });

  group('Sounds', () {
    setUp(() {
      Sounds.reset();
      SharedPreferences.setMockInitialValues({});
    });
    tearDown(Sounds.reset);

    const knock = Sfx('knock');
    const sounds = SoundSet(
      cues: {
        knock: SoundFile(['assets/sounds/knock.ogg']),
      },
      theme: {
        ThemeVariant.night: SoundFile(['assets/sounds/night.ogg']),
      },
    );

    test('with an empty catalogue nothing is made', () async {
      var made = 0;
      await Sounds.startWith(SoundSet.empty, () {
        made++;
        return FakeAudioBackend();
      });
      expect(made, 0);
      expect(() => Sounds.play(knock), returnsNormally);
    });

    test('a theme asked for before the start plays on the first touch', () {
      fakeAsync((async) {
        final backend = FakeAudioBackend();
        _atOwnTable().set(ThemeVariant.night);
        Sounds.startWith(sounds, () => backend, watchLifecycle: false);
        async.flushMicrotasks();
        expect(backend.opens, 0);
        backend.tap();
        async.flushMicrotasks();
        expect(backend.loops.single.variant, ThemeVariant.night);
      });
    });

    test('the theme has one owner: a shell that arrives takes it over, the '
        'one before drives nothing, and the last one gone it fades', () {
      fakeAsync((async) {
        final backend = FakeAudioBackend();
        Sounds.startWith(sounds, () => backend, watchLifecycle: false);
        async.flushMicrotasks();
        final leaving = _atOwnTable()..set(ThemeVariant.night);
        backend.tap();
        final arriving = Sounds.claimTheme();
        async.flushMicrotasks();
        leaving
          ..set(null)
          ..at(null)
          ..release();
        expect(backend.loops.single.fadedAt, isNull, reason: 'still plays');
        expect(Sounds.on.value, isTrue);
        arriving.release();
        expect(backend.loops.single.fadedAt, isNotNull);
      });
    });

    test('mute and volume are remembered and restored on this device', () {
      fakeAsync((async) {
        final backend = FakeAudioBackend();
        Sounds.startWith(sounds, () => backend, watchLifecycle: false);
        async.flushMicrotasks();
        _atOwnTable();
        backend.tap();
        Sounds.setVolume(0.25);
        async.flushMicrotasks();
        expect(backend.masterGain, 0.25);
        Sounds.turn(on: false);
        async.flushMicrotasks();
        expect(backend.masterGain, 0);

        final again = SoundSettings();
        again.restore();
        async.flushMicrotasks();
        expect(
          again.value,
          const SoundLevel(
            muted: true,
            volume: 0.25,
            playsAt: 'K7QX4M',
            opened: 'K7QX4M',
          ),
        );
      });
    });

    test(
      'a device that cannot read its preferences gets the standard level',
      () async {
        final settings = SoundSettings(
          preferences: DevicePreferences(open: () => throw StateError('no')),
        );
        await settings.restore();
        expect(settings.value, SoundLevel.standard);
        await settings.setMuted(true);
        expect(settings.value.muted, isTrue, reason: 'holds for this visit');
      },
    );

    test('a nonsense volume on the device is the standard one', () async {
      SharedPreferences.setMockInitialValues({SoundSettings.volumeKey: 'loud'});
      final settings = SoundSettings();
      await settings.restore();
      expect(settings.value.volume, SoundLevel.standard.volume);
    });

    test('muted on this device: started muted, nothing opened', () {
      fakeAsync((async) {
        SharedPreferences.setMockInitialValues({SoundSettings.mutedKey: '1'});
        final backend = FakeAudioBackend();
        Sounds.claimTheme()
          ..at('K7QX4M')
          ..set(ThemeVariant.night);
        Sounds.startWith(sounds, () => backend, watchLifecycle: false);
        async.flushMicrotasks();
        backend.tap();
        async.flushMicrotasks();
        expect(backend.opens, 0);
        expect(backend.decodes, isEmpty);
      });
    });

    test('one phone at a table plays: a phone that joined fetches and opens '
        'nothing until its player turns the sound on', () {
      fakeAsync((async) {
        final backend = FakeAudioBackend();
        Sounds.startWith(sounds, () => backend, watchLifecycle: false);
        async.flushMicrotasks();
        Sounds.claimTheme()
          ..at('K7QX4M')
          ..set(ThemeVariant.night);
        backend.touch();
        async.flushMicrotasks();
        expect(Sounds.on.value, isFalse);
        expect(backend.opens, 0);
        expect(backend.fetches, isEmpty);

        Sounds.turn(on: true);
        async.flushMicrotasks();
        expect(Sounds.on.value, isTrue);
        backend.touch();
        async.flushMicrotasks();
        expect(backend.loops.single.variant, ThemeVariant.night);
      });
    });

    test('the phone that opened a table plays there, not at the next one it '
        'joins; turned off, it stays off at the next one it opens', () {
      fakeAsync((async) {
        final shell = Sounds.claimTheme();
        Sounds.opened('AAAAAA');
        shell.at('AAAAAA');
        expect(Sounds.on.value, isTrue);
        shell.at('BBBBBB');
        expect(Sounds.on.value, isFalse);
        Sounds.turn(on: true);
        expect(Sounds.on.value, isTrue);
        Sounds.turn(on: false);
        Sounds.opened('CCCCCC');
        shell.at('CCCCCC');
        expect(Sounds.on.value, isFalse);
        Sounds.turn(on: true);
        expect(Sounds.on.value, isTrue);
      });
    });

    test('a phone that plays no tune opens its soundboard: asked for only '
        'then, heard on it, and silent again once the talk is left', () {
      fakeAsync((async) {
        final backend = FakeAudioBackend();
        Sounds.startWith(
          Sounds.catalogue,
          () => backend,
          watchLifecycle: false,
        );
        async.flushMicrotasks();
        Sounds.claimTheme().at('K7QX4M');
        backend.touch();
        expect(backend.fetches, isEmpty);
        expect(backend.opens, 0);

        backend.activation = true;
        Sounds.openBoard();
        backend.activation = false;
        async.flushMicrotasks();
        expect(backend.decodes, hasLength(Sounds.board.length));
        expect(backend.loops, isEmpty, reason: 'no tune comes with it');
        Sounds.strike(Sounds.board.first);
        expect(Sounds.struck.value, Sounds.board.first);
        expect(backend.on, [Sounds.catalogue.board.values.first.paths.first]);

        Sounds.leaveBoard();
        expect(Sounds.struck.value, isNull);
        expect(backend.on, isEmpty);
        expect(backend.masterGain, 0);
        async.elapse(const Duration(seconds: 5));
        expect(backend.current, AudioState.suspended);
      });
    });

    test('turned off and on beside the soundboard, a phone that plays no tune '
        'stays out of the next one', () {
      fakeAsync((async) {
        final backend = FakeAudioBackend();
        Sounds.startWith(sounds, () => backend, watchLifecycle: false);
        async.flushMicrotasks();
        final shell = Sounds.claimTheme()..at('K7QX4M');
        backend.touch();
        expect(Sounds.heard.value, isFalse);

        final board = Object();
        Sounds.boardStands(board, here: true);
        expect(Sounds.heard.value, isTrue);
        Sounds.turnHeard(on: false);
        expect(Sounds.heard.value, isFalse);
        expect(Sounds.silenced.value, isTrue);
        Sounds.turnHeard(on: true);
        expect(Sounds.heard.value, isTrue);
        expect(Sounds.silenced.value, isFalse);

        Sounds.boardStands(board, here: false);
        expect(Sounds.heard.value, isFalse);
        shell.set(ThemeVariant.table);
        backend.touch();
        async.flushMicrotasks();
        expect(backend.loops, isEmpty);
        expect(backend.fetches, isEmpty);
      });
    });

    for (final opened in [true, false]) {
      test(
        'the tune turned off at the table, then the horn turned on: '
        '${opened ? 'the phone that opened the table plays it again' : 'a phone that had asked for it does not get it back'}',
        () {
          for (final reload in [true, false]) {
            fakeAsync((async) {
              void start() {
                Sounds.reset();
                Sounds.startWith(
                  sounds,
                  FakeAudioBackend.new,
                  watchLifecycle: false,
                );
                async.flushMicrotasks();
                Sounds.claimTheme().at('K7QX4M');
              }

              SharedPreferences.setMockInitialValues({});
              start();
              opened ? Sounds.opened('K7QX4M') : Sounds.turn(on: true);
              async.flushMicrotasks();
              if (reload) start();
              expect(Sounds.on.value, isTrue);
              Sounds.turn(on: false);

              final board = Object();
              Sounds.boardStands(board, here: true);
              Sounds.turnHeard(on: true);
              expect(Sounds.heard.value, isTrue);
              Sounds.boardStands(board, here: false);
              expect(Sounds.on.value, opened, reason: 'reload: $reload');
            });
          }
        },
      );
    }

    test('turned off, the soundboard is silent and says so', () {
      fakeAsync((async) {
        final backend = FakeAudioBackend();
        Sounds.startWith(
          Sounds.catalogue,
          () => backend,
          watchLifecycle: false,
        );
        async.flushMicrotasks();
        expect(Sounds.silenced.value, isFalse);
        Sounds.turn(on: false);
        expect(Sounds.silenced.value, isTrue);
        Sounds.openBoard();
        Sounds.strike(Sounds.board.first);
        async.flushMicrotasks();
        expect(backend.opens, 0);
        expect(Sounds.struck.value, isNull);
      });
    });

    test('one setting made while the device is still being read leaves the '
        'others as they were left', () {
      for (final (key, set) in [
        (SoundSettings.mutedKey, (SoundSettings s) => s.setMuted(false)),
        (SoundSettings.volumeKey, (SoundSettings s) => s.setVolume(0.9)),
        (SoundSettings.playsAtKey, (SoundSettings s) => s.setPlaysAt('BBBBBB')),
      ]) {
        fakeAsync((async) {
          SharedPreferences.setMockInitialValues({
            SoundSettings.mutedKey: '1',
            SoundSettings.volumeKey: '0.3',
            SoundSettings.playsAtKey: 'AAAAAA',
          });
          final settings = SoundSettings()..restore();
          set(settings);
          async.flushMicrotasks();
          expect(
            settings.value,
            SoundLevel(
              muted: key != SoundSettings.mutedKey,
              volume: key == SoundSettings.volumeKey ? 0.9 : 0.3,
              playsAt: key == SoundSettings.playsAtKey ? 'BBBBBB' : 'AAAAAA',
            ),
            reason: key,
          );
        });
      }
    });

    test('a table opened while the device is still being read is not '
        'forgotten', () {
      fakeAsync((async) {
        SharedPreferences.setMockInitialValues({
          SoundSettings.playsAtKey: 'AAAAAA',
        });
        final shell = Sounds.claimTheme();
        Sounds.startWith(sounds, FakeAudioBackend.new, watchLifecycle: false);
        Sounds.opened('BBBBBB');
        shell.at('BBBBBB');
        async.flushMicrotasks();
        expect(Sounds.on.value, isTrue);
      });
    });
  });
}
