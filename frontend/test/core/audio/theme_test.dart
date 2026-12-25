import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/audio/audio_backend.dart';
import 'package:midnight_village/core/audio/sound_engine.dart';
import 'package:midnight_village/core/audio/sound_set.dart';
import 'package:midnight_village/design_system/feel/sounds.dart';

import 'engine_fixture.dart';
import 'fake_audio_backend.dart';

// The theme over the fake backend: in phase, crossfaded, at most two voices
// and two decoded variants, one decode at a time.

void main() {
  test('a switch starts the new variant where the music is and crossfades', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend(lengths: {tableFile: 4, nightFile: 4});
      final (engine, _) = started(backend);
      backend.tap();
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      final table = backend.loops.single;
      expect(table.at, lead);

      // 7.3 s later the table variant is 3.3 s into its second round.
      backend.clock = 7.3;
      engine.theme(ThemeVariant.night);
      async.flushMicrotasks();
      final night = backend.loops.last;
      expect(night.variant, ThemeVariant.night);
      expect(night.at, closeTo(7.3 + lead, 1e-9));
      expect(night.offset, closeTo((7.3 + lead - table.at) % 4, 1e-9));
      expect(night.fadeIn, crossfade);
      expect(table.fadedAt, closeTo(7.3 + lead, 1e-9), reason: 'with the new');
      expect(table.fadeLength, crossfade);
      expect(engine.voices, 2);

      backend.clock = 7.3 + lead + crossfade + 0.01;
      expect(engine.voices, 1, reason: 'the old variant is stopped');
      expect(backend.soundingLoops(), [night]);
    });
  });

  test('one file in three tones: the night and the dawn fetch and decode '
      'nothing, each comes in its own time and stays in phase', () {
    fakeAsync((async) {
      const sinks = Tone(lowPass: 800, level: 0.7, turn: Duration(seconds: 4));
      const light = Tone(leave: Duration(seconds: 3));
      final backend = FakeAudioBackend(lengths: {tableFile: 60});
      final (engine, _) = started(
        backend,
        sounds: const SoundSet(
          theme: {
            ThemeVariant.table: SoundFile([tableFile]),
            ThemeVariant.night: SoundFile([tableFile], tone: sinks),
            ThemeVariant.dawn: SoundFile([tableFile], tone: light),
          },
        ),
      );
      backend.tap();
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      final asked = (backend.fetches.length, backend.decodes.length);
      final table = backend.loops.single;

      backend.clock = 10;
      engine.theme(ThemeVariant.night);
      final night = backend.loops.last;
      expect(night.tone, sinks);
      expect((night.fadeIn, table.fadeLength), (4, 4));
      expect(night.offset, closeTo(10 + lead - table.at, 1e-9));

      backend.clock = 30;
      engine.theme(ThemeVariant.dawn);
      expect(backend.loops.last.tone, light);
      expect(night.fadeLength, crossfade);
      engine.theme(null);
      expect(backend.loops.last.fadeLength, 3);
      async.flushMicrotasks();
      expect((backend.fetches.length, backend.decodes.length), asked);
    });
  });

  group('a deal while the output stands still is not heard later:', () {
    const tune = SoundSet(
      theme: {
        ThemeVariant.table: SoundFile([tableFile]),
      },
    );
    for (final (what, still) in [
      ('hidden', (FakeAudioBackend b) => b.visible!(false)),
      ('interrupted', (FakeAudioBackend b) => b.interrupt()),
      ('suspended', (FakeAudioBackend b) => b.current = AudioState.suspended),
    ]) {
      for (final sounds in [tune, set]) {
        for (final late in [false, true]) {
          final cues = sounds.cues.isEmpty ? 'no cues' : 'cues';
          final when = late ? 'just after the deal' : 'before it';
          test('$what $when, $cues', () {
            fakeAsync((async) {
              final backend = FakeAudioBackend();
              final (engine, _) = started(backend, sounds: sounds);
              backend.tap();
              engine.theme(ThemeVariant.table);
              async.flushMicrotasks();
              backend.advance(3);
              expect(backend.soundingLoops(), hasLength(1));
              if (late) engine.theme(null);
              still(backend);
              async.flushMicrotasks();
              engine.theme(null);
              if (what == 'hidden') backend.visible!(true);
              async.flushMicrotasks();
              final woken = backend.resumes;
              backend.touch();
              async.flushMicrotasks();
              if (sounds.cues.isEmpty) {
                expect(backend.resumes, woken, reason: 'woken for nothing');
              }
              expect(
                backend.current == AudioState.running
                    ? backend.soundingLoops()
                    : const <FakeLoop>[],
                isEmpty,
              );
            });
          });
        }
      }
    }
  });

  test('the next stage while the output stands still: the last one is cut, '
      'never heard fading when it runs again', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend();
      final (engine, _) = started(backend);
      backend.tap();
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      backend.advance(3);
      final table = backend.loops.single;
      backend.interrupt();
      engine.theme(ThemeVariant.night);
      async.flushMicrotasks();
      expect(table.fadeLength, 0);
      backend.touch();
      async.flushMicrotasks();
      backend.advance(1);
      expect(backend.soundingLoops().map((l) => l.variant), [
        ThemeVariant.night,
      ]);
    });
  });

  test('a heart: strokes in pairs, ever closer and stronger, within its '
      'length', () {
    const pulse = Pulse(
      length: Duration(seconds: 13),
      slow: 0.9,
      quickest: 0.4,
    );
    final strokes = pulse.strokes().toList();
    final beats = [for (var i = 0; i < strokes.length; i += 2) strokes[i]];
    expect(beats.first.at, 0);
    for (var i = 1; i < beats.length - 1; i++) {
      expect(
        beats[i + 1].at - beats[i].at,
        lessThan(beats[i].at - beats[i - 1].at),
      );
      expect(beats[i].strength, greaterThan(beats[i - 1].strength));
    }
    for (var i = 0; i < strokes.length; i += 2) {
      expect(strokes[i + 1].at, greaterThan(strokes[i].at));
      expect(strokes[i + 1].strength, lessThan(strokes[i].strength));
    }
    expect(beats.last.at, inExclusiveRange(12, 13));
    expect(beats.last.strength, inInclusiveRange(0.9, 1));
    // Joined late, it is the same beat from there on.
    final late = pulse.strokes(into: 9).toList();
    expect(late, hasLength(strokes.where((s) => s.at >= 9).length));
    expect(late.last.at, closeTo(strokes.last.at - 9, 1e-9));
    expect(late.last.strength, strokes.last.strength);
  });

  test('asking for the variant already playing does nothing', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend();
      final (engine, _) = started(backend);
      backend.tap();
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      backend.clock = 3;
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      expect(backend.loops, hasLength(1));
      expect(backend.loops.single.fadedAt, isNull);
      expect(backend.decodes.where((p) => p == tableFile), hasLength(1));
    });
  });

  test('a variant not decoded yet keeps the music going and switches, in '
      'phase, when it is ready', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend(decodeAtOnce: false);
      final (engine, _) = started(backend);
      backend.tap();
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      backend.finishDecode(tableFile);
      async.flushMicrotasks();
      final table = backend.loops.single;

      backend.clock = 2;
      engine.theme(ThemeVariant.night);
      async.flushMicrotasks();
      expect(engine.playing, ThemeVariant.table, reason: 'not ready: no gap');
      expect(table.fadedAt, isNull);

      backend.clock = 9.5;
      backend.finishDecode(nightFile);
      async.flushMicrotasks();
      final night = backend.loops.last;
      expect(engine.playing, ThemeVariant.night);
      expect(night.offset, closeTo((9.5 + lead - table.at) % 4, 1e-9));
      expect(table.fadedAt, closeTo(9.5 + lead, 1e-9));
    });
  });

  test('a variant that fails to decode is logged and the music goes on', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend(decodeAtOnce: false);
      final (engine, log) = started(backend);
      backend.tap();
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      backend.finishDecode(tableFile);
      async.flushMicrotasks();
      engine.theme(ThemeVariant.night);
      async.flushMicrotasks();
      backend.failDecode(nightFile);
      async.flushMicrotasks();
      expect(engine.playing, ThemeVariant.table);
      expect(log.single, contains(nightFile));
    });
  });

  test('a variant whose decode failed is not tried again this visit', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend(decodeAtOnce: false);
      final (engine, log) = started(backend);
      backend.tap();
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      backend.failDecode(tableFile);
      async.flushMicrotasks();
      for (final v in [null, ThemeVariant.table, null, ThemeVariant.table]) {
        engine.theme(v);
        async.flushMicrotasks();
      }
      expect(backend.decodes.where((p) => p == tableFile), hasLength(1));
      expect(log.where((l) => l.contains(tableFile)), hasLength(1));
      expect(engine.playing, isNull);
    });
  });

  test('a theme whose fetch failed is asked for again the next time, and '
      'said once', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend()..unfetchable.add(tableFile);
      final (engine, log) = started(backend);
      backend.tap();
      for (final v in [ThemeVariant.table, null, ThemeVariant.table, null]) {
        engine.theme(v);
        async.flushMicrotasks();
      }
      expect(backend.fetches.where((p) => p == tableFile), hasLength(2));
      expect(log.where((l) => l.contains(tableFile)), hasLength(1));
      backend.unfetchable.clear();
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      expect(engine.playing, ThemeVariant.table);
    });
  });

  test('a tune that lands when it is no longer wanted (the deal came first) '
      'is not decoded', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend();
      final (engine, _) = started(backend);
      backend.tap();
      engine
        ..theme(ThemeVariant.table)
        ..theme(null);
      async.flushMicrotasks();
      expect(backend.fetches, contains(tableFile));
      expect(backend.decodes, isNot(contains(tableFile)));
    });
  });

  test('the theme fading out is never cut short by a later ask: a touch '
      'or an unmute while it fades leaves it to end', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend();
      final (engine, _) = started(backend);
      backend.tap();
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      backend.advance(3);
      engine.theme(null);
      backend.tap();
      engine
        ..setMuted(true)
        ..setMuted(false);
      async.flushMicrotasks();
      expect(
        backend.loops.single.fadeLength,
        SoundTiming.seconds(SoundTiming.themeOut),
      );
    });
  });

  test('a cut voice is silent before the new one starts', () {
    expect(SoundTiming.declick, lessThan(SoundTiming.lead));
  });

  test('the start is scheduled from the clock at the start call, with a '
      'lead of at least the output\'s base latency, and stays in phase', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend()..baseLatency = 0.08;
      final (engine, _) = started(backend);
      backend.tap();
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      backend.advance(5);
      engine.theme(ThemeVariant.night);
      async.flushMicrotasks();
      backend.advance(0.4);
      // Time passes while the switch cuts the voice fading out.
      backend.slowCalls = 0.05;
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      final table = backend.loops.first;
      for (final l in backend.loops) {
        expect(l.at - l.calledAt, closeTo(0.08, 1e-9));
        expect(l.offset, closeTo((l.at - table.at) % 4, 1e-9));
      }
    });
  });

  int themesHeld(FakeAudioBackend b) =>
      b.held.where((p) => p != knockFile).length;

  test('table, night, vote in quick succession: never three variants '
      'decoded, never three voices; the vote comes once the outgoing ends', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend();
      final (engine, _) = started(backend);
      backend.tap();
      void check() {
        async.flushMicrotasks();
        expect(themesHeld(backend), lessThanOrEqualTo(2));
        expect(backend.soundingLoops().length, lessThanOrEqualTo(2));
        expect(engine.voices, lessThanOrEqualTo(2));
      }

      engine.theme(ThemeVariant.table);
      check();
      backend.advance(5);
      engine.theme(ThemeVariant.night);
      check();
      backend.advance(0.3);
      engine.theme(ThemeVariant.vote);
      check();
      expect(engine.playing, ThemeVariant.night, reason: 'the music goes on');
      expect(backend.decodes, isNot(contains(voteFile)));
      // The table voice ends when the crossfade is over: then the vote.
      for (var i = 0; i < 20; i++) {
        backend.advance(0.1);
        check();
      }
      expect(engine.playing, ThemeVariant.vote);
      expect(backend.released, [tableFile]);
      final [table, night, vote] = backend.loops;
      expect(table.hasEnded, isTrue);
      expect(night.fadeLength, crossfade);
      expect(vote.offset, closeTo((vote.at - table.at) % 4, 1e-9));
    });
  });

  test('a third variant already decoded, asked mid-crossfade, cuts the one '
      'fading out and starts at once', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend();
      final (engine, _) = started(backend);
      backend.tap();
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      backend.advance(5);
      engine.theme(ThemeVariant.night);
      async.flushMicrotasks();
      backend.advance(0.5);
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      final [oldTable, night, table] = backend.loops;
      expect(oldTable.fadeLength, SoundTiming.seconds(SoundTiming.declick));
      expect(night.fadeLength, crossfade);
      expect(table.variant, ThemeVariant.table);
      expect(backend.decodes.where((p) => p == tableFile), hasLength(1));
      backend.advance(lead + 0.001);
      expect(backend.soundingLoops(), [night, table]);
      expect(engine.voices, 2);
    });
  });

  test('fast stage changes: one theme decode at a time, only of what is '
      'wanted; one finished and no longer wanted is released at once', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend(decodeAtOnce: false);
      final (engine, _) = started(backend);
      backend.tap();
      async.flushMicrotasks();
      for (final v in [
        ThemeVariant.table,
        ThemeVariant.night,
        ThemeVariant.vote,
        ThemeVariant.night,
      ]) {
        engine.theme(v);
        async.flushMicrotasks();
        expect(backend.decoding.where((p) => p != knockFile), hasLength(1));
      }
      expect(backend.decodes.where((p) => p != knockFile), [tableFile]);
      backend.finishDecode(tableFile);
      async.flushMicrotasks();
      expect(backend.released, [tableFile], reason: 'not wanted any more');
      expect(backend.decoding.where((p) => p != knockFile), [
        nightFile,
      ], reason: 'only the one wanted');
      backend.finishDecode(nightFile);
      async.flushMicrotasks();
      expect(engine.playing, ThemeVariant.night);
      expect(backend.decodes, isNot(contains(voteFile)));
      expect(themesHeld(backend), 1);
    });
  });

  test(
    'the two most recent variants stay decoded, so going back is at once',
    () {
      fakeAsync((async) {
        final backend = FakeAudioBackend();
        final (engine, _) = started(backend);
        backend.tap();
        for (final v in [
          ThemeVariant.table,
          ThemeVariant.night,
          ThemeVariant.vote,
          ThemeVariant.night,
        ]) {
          engine.theme(v);
          async.flushMicrotasks();
          backend.advance(5);
        }
        expect(backend.released, [tableFile]);
        expect(backend.decodes.where((p) => p == nightFile), hasLength(1));
        expect(themesHeld(backend), 2);
      });
    },
  );

  test('no theme fades the music out', () {
    fakeAsync((async) {
      final backend = FakeAudioBackend();
      final (engine, _) = started(backend);
      backend.tap();
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      backend.clock = 6;
      engine.theme(null);
      expect(
        backend.loops.single.fadeLength,
        SoundTiming.seconds(SoundTiming.themeOut),
      );
      expect(engine.playing, isNull);
    });
  });

  test('the tune goes on while nobody plays it: the next game does not open '
      'with the same bars, and a phone that comes then is at the same place '
      'as one that played all along', () {
    fakeAsync((async) {
      // Phones opened at other moments: each has an audio clock of its own.
      (FakeAudioBackend, SoundEngine) phone() {
        final backend = FakeAudioBackend(lengths: {tableFile: 100});
        final (engine, _) = started(backend);
        backend.tap();
        return (backend, engine);
      }

      void at(FakeAudioBackend backend, double time, {required double opened}) {
        backend
          ..wallClock = time
          ..clock = time - opened;
      }

      const noon = 1798170800.0;
      final (host, hosts) = phone();
      at(host, noon + 7, opened: noon);
      hosts.theme(ThemeVariant.table);
      async.flushMicrotasks();
      final first = host.loops.single;
      hosts.theme(null);
      at(host, noon + 340, opened: noon);
      hosts.theme(ThemeVariant.table);
      async.flushMicrotasks();
      final second = host.loops.last;
      expect(first.offset, closeTo(7, 1e-6));
      expect(second.offset, closeTo(40, 1e-6));

      // Half a minute on, another phone takes the tune up.
      final (late, lates) = phone();
      at(late, noon + 370, opened: noon + 365);
      lates.theme(ThemeVariant.table);
      async.flushMicrotasks();
      final there = second.offset + 370 + lead - second.at;
      expect(late.loops.single.offset, closeTo(there % 100, 1e-6));
    });
  });

  test('at today\'s clock the game\'s own file starts inside its loop, and a '
      'switch stays in phase; a heart opens on the first beat', () {
    fakeAsync((async) {
      final file = Sounds.catalogue.theme[ThemeVariant.table]!;
      final path = file.paths.first;
      final loop = file.loop!;
      final span = loop.end - loop.start;
      final backend = FakeAudioBackend(lengths: {path: loop.end + 0.1})
        ..wallClock = 1798170862.69;
      final (engine, _) = started(backend, sounds: Sounds.catalogue);
      backend.tap();
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      final table = backend.loops.single;
      expect(table.offset, inInclusiveRange(loop.start, loop.end));
      backend.clock = 50;
      engine.theme(ThemeVariant.night);
      final night = backend.loops.last;
      expect(
        (night.offset - table.offset) % span,
        closeTo(night.at - table.at, 1e-5),
      );
      engine
        ..theme(null)
        ..theme(ThemeVariant.heart);
      expect(backend.loops.last.offset, loop.start);
    });
  });

  test('loop points carry to the source and set the phase', () {
    fakeAsync((async) {
      final points = LoopPoints.samples(48000, 240000, rate: 48000);
      final backend = FakeAudioBackend(lengths: {tableFile: 6, nightFile: 6});
      final sounds = SoundSet(
        theme: {
          ThemeVariant.table: SoundFile([tableFile], loop: points),
          ThemeVariant.night: SoundFile([nightFile], loop: points),
        },
      );
      final (engine, _) = started(backend, sounds: sounds);
      backend.tap();
      engine.theme(ThemeVariant.table);
      async.flushMicrotasks();
      expect(backend.loops.single.points, points);
      backend.clock = 9;
      engine.theme(ThemeVariant.night);
      async.flushMicrotasks();
      // 9 s in: the intro (1 s) once, then a 4 s loop from 1 s: 1 + 8 % 4.
      expect(backend.loops.last.offset, closeTo(1, 1e-9));
    });
  });
}
