/// The game's sounds as data (`docs/design/feel.md`, section 6): which cue
/// and which piece of the theme is which file. Nothing here plays; the
/// engine (`sound_engine.dart`) reads it. Pure Dart, so the engine and its
/// tests need no Flutter.
library;

/// A short sound fired by a touch or a moment (a knock, a seal). Screens name
/// one as `Sfx.knock` once it exists; none is chosen yet. Const, so it can
/// key a const [SoundSet]; the engine finds one made at run time by its
/// [name].
final class Sfx {
  const Sfx(this.name);

  final String name;

  @override
  String toString() => 'Sfx($name)';
}

/// One stage's version of the theme. The variants are the same piece in
/// the same length (stems of one mix), so switching keeps the music in
/// phase. These are the stages a screen may ask for; which ones have a file
/// is the [SoundSet]'s business (data, not code).
enum ThemeVariant {
  /// The lobby and the table (01 to 03, and between games).
  table,

  /// The deal to the last night window (04 to 06).
  night,

  /// The talk's first moments: the tune's light comes back, then it leaves.
  dawn,

  /// The last seconds of a talk with a clock.
  heart,

  /// The vote (09), and the end board until its first card is turned.
  vote,
}

/// One sound in the bundle, as one or more encodings of the same audio, in
/// order of preference (`.ogg` before `.m4a`, say): the engine takes the
/// first the platform can decode.
final class SoundFile {
  const SoundFile(this.paths, {this.loop, this.tone = Tone.open});

  /// Asset paths as listed in `pubspec.yaml` (`assets/sounds/...`).
  final List<String> paths;

  /// Where a theme variant loops, when it is not the whole file (an
  /// encoder's padding, an intro played once).
  final LoopPoints? loop;

  /// How a theme variant sounds: several may be the same file, so what the
  /// table has fetched and decoded serves the night too.
  final Tone tone;
}

/// One way to play a file: what is let through, how loud, and how it comes
/// and goes.
final class Tone {
  const Tone({
    this.lowPass,
    this.level = 1,
    this.turn,
    this.leave,
    this.pulse,
    this.tremble,
  });

  /// The file as it is.
  static const open = Tone();

  /// Only what lies under this many hertz (24 dB an octave); null: all.
  final double? lowPass;

  /// Its loudness beside the file's own (1).
  final double level;

  /// How long this one takes to come (over the variant before it, or from
  /// silence) and to go when no stage asks for a theme; null: the engine's.
  final Duration? turn;
  final Duration? leave;

  /// The beat it is heard through, once from its start; null: it just sounds.
  final Pulse? pulse;

  /// How many times a second it trembles, as a bow does; null: it is steady.
  final double? tremble;
}

/// A heart that quickens and grows: over [length] the beat closes up from
/// [slow] seconds to [quickest] of that, each one a strong stroke and a weak.
final class Pulse {
  const Pulse({
    required this.length,
    required this.slow,
    required this.quickest,
  });

  final Duration length;
  final double slow;
  final double quickest;

  /// When each stroke lands (seconds from now) and how strong (to 1), for one
  /// who joins the beat [into] seconds after its start.
  Iterable<({double at, double strength})> strokes({double into = 0}) sync* {
    for (final (:at, :strength) in _all) {
      if (at >= into) yield (at: at - into, strength: strength);
    }
  }

  Iterable<({double at, double strength})> get _all sync* {
    final end = length.inMicroseconds / Duration.microsecondsPerSecond;
    var at = 0.0;
    while (at < end) {
      final gone = at / end;
      final beat = slow * (1 - (1 - quickest) * gone);
      final strength = 0.5 + 0.5 * gone;
      yield (at: at, strength: strength);
      yield (at: at + beat * 0.3, strength: strength * 0.6);
      at += beat;
    }
  }
}

/// The stretch of a file that repeats. From the WAV master's loop points in
/// samples (with the master's rate, since a decoded file is resampled to the
/// device's rate) or in seconds.
final class LoopPoints {
  const LoopPoints.seconds(this.start, this.end);

  LoopPoints.samples(int startSample, int endSample, {required int rate})
    : start = startSample / rate,
      end = endSample / rate;

  /// Seconds from the file's start.
  final double start;
  final double end;
}

/// Every cue and theme variant of a look, by name (`Sounds.catalogue`).
final class SoundSet {
  const SoundSet({
    this.cues = const {},
    this.theme = const {},
    this.board = const {},
  });

  static const empty = SoundSet();

  final Map<Sfx, SoundFile> cues;
  final Map<ThemeVariant, SoundFile> theme;

  /// The soundboard's (08), in its order.
  final Map<Sfx, SoundFile> board;

  bool get isEmpty => cues.isEmpty && theme.isEmpty && board.isEmpty;

  /// Every asset path named, for the bundle check.
  Iterable<String> get paths => [
    for (final file in [...cues.values, ...theme.values, ...board.values])
      ...file.paths,
  ];
}

/// Where a variant's playhead is after [elapsed] seconds of the theme, for a
/// file of [duration] seconds looping over [loop] (the whole file when null):
/// the intro before the loop plays once, then the loop repeats.
double loopPosition(double elapsed, double duration, LoopPoints? loop) {
  final end = switch (loop?.end) {
    final e? when e > 0 && e <= duration => e,
    _ => duration,
  };
  final start = switch (loop?.start) {
    final s? when s >= 0 && s < end => s,
    _ => 0.0,
  };
  if (elapsed < 0) return 0;
  if (elapsed < end) return elapsed;
  final span = end - start;
  if (span <= 0) return start;
  return start + (elapsed - start) % span;
}
