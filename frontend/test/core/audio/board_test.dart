import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/audio/audio_backend.dart';
import 'package:midnight_village/core/audio/sound_set.dart';

import 'engine_fixture.dart';
import 'fake_audio_backend.dart';

// The soundboard over the fake backend: nothing is asked for before it is
// opened, a struck sound starts in the call that struck it, one at a time.

void main() {
  /// Opens the board as the horn's tap does: inside an activation.
  void open(
    FakeAudioBackend backend,
    void Function({required bool open}) board,
  ) {
    backend.activation = true;
    board(open: true);
    backend.activation = false;
  }

  test('nothing is fetched or opened for the board before it is opened', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend()..activated = false;
      final (engine, _) = started(
        backend,
        sounds: SoundSet(board: boardSet.board),
      );
      backend.touch();
      async.elapse(const Duration(minutes: 1));
      expect(backend.fetches, isEmpty);
      expect(backend.opens, 0);
      open(backend, engine.board);
      expect(backend.decodes, [catFile, howlFile]);
    });
  });

  test('a struck sound starts in the same call; the next one cuts it', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend();
      final told = <String?>[];
      final (engine, _) = started(
        backend,
        sounds: boardSet,
        struck: (sound) => told.add(sound?.name),
      );
      open(backend, engine.board);
      async.flushMicrotasks();
      engine.strike(cat);
      expect(backend.on, [catFile]);
      engine.strike(howl);
      expect(backend.on, [howlFile]);
      expect(told, ['cat', null, 'howl']);
      backend.shots.first.ended();
      expect(told.last, 'howl', reason: 'the end of the one cut before');
      backend.shots.last.ended();
      expect(told.last, isNull);
      expect(backend.lateCues, isEmpty);
    });
  });

  test('struck while its file is on its way: the last one struck starts when '
      'it lands, never later than the bound', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend(decodeAtOnce: false);
      final told = <String?>[];
      final (engine, _) = started(
        backend,
        sounds: boardSet,
        struck: (sound) => told.add(sound?.name),
      );
      open(backend, engine.board);
      async.flushMicrotasks();
      engine
        ..strike(cat)
        ..strike(howl);
      backend.finishDecode(catFile);
      async.flushMicrotasks();
      expect(backend.shots, isEmpty, reason: 'the howl was struck since');
      async.elapse(SoundTiming.lateStrike);
      expect(told.last, isNull, reason: 'its picture goes dark again');
      backend.finishDecode(howlFile);
      async.flushMicrotasks();
      expect(backend.shots, isEmpty);
      engine.strike(howl);
      expect(backend.on, [howlFile]);
    });
  });

  test('a file that failed is asked for again by the next strike', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend()..unfetchable.add(catFile);
      final (engine, _) = started(backend, sounds: boardSet);
      open(backend, engine.board);
      async.flushMicrotasks();
      backend.unfetchable.clear();
      engine.strike(cat);
      async.flushMicrotasks();
      expect(backend.on, [catFile]);
    });
  });

  test('the page put away cuts the sound, and coming back plays nothing', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend()..resumeNeedsGesture = false;
      final (engine, _) = started(backend, sounds: boardSet);
      open(backend, engine.board);
      async.flushMicrotasks();
      engine.strike(cat);
      backend.visible!(false);
      async.flushMicrotasks();
      expect(backend.on, isEmpty);
      backend.visible!(true);
      async.flushMicrotasks();
      expect(backend.shots, hasLength(1));
      engine.strike(howl);
      expect(backend.on, [howlFile]);
    });
  });

  for (final after in [AudioState.interrupted, AudioState.suspended]) {
    test('a sound a call cut short does not go on at the next touch '
        '(${after.name})', () {
      fakeAsync((async) {
        final backend = FakeAudioBackend();
        final (engine, _) = started(backend, sounds: boardSet);
        open(backend, engine.board);
        async.flushMicrotasks();
        engine.strike(cat);
        backend
          ..interrupt()
          ..current = after
          ..touch();
        async.flushMicrotasks();
        expect(backend.on, isEmpty);
        expect(backend.current, AudioState.running);
      });
    });
  }

  test('open, the output stays awake; closed, it sleeps once the longest '
      'sound is over', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend();
      final (engine, _) = started(backend, sounds: boardSet);
      open(backend, engine.board);
      async.elapse(const Duration(minutes: 5));
      expect(backend.current, AudioState.running);
      engine
        ..strike(cat)
        ..board(open: false);
      async.flushMicrotasks();
      expect(backend.on, [catFile], reason: 'it rings out');
      async.elapse(SoundTiming.idle);
      expect(backend.current, AudioState.suspended);
    });
  });

  test('a struck sound is at full at the standard volume, softer below it, '
      'and never over full', () {
    for (final (volume, loud) in [(0.6, 1.0), (0.3, 0.5), (1.0, 1.0)]) {
      fakeAsync((async) {
        final backend = FakeAudioBackend();
        final (engine, _) = started(backend, sounds: boardSet);
        engine.setVolume(volume);
        open(backend, engine.board);
        async.flushMicrotasks();
        engine.strike(cat);
        expect(backend.shots.single.gain * volume, closeTo(loud, 1e-9));
      });
    }
  });
}
