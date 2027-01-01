import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../core/audio/audio_backend.dart';
import '../../core/audio/backend_stub.dart'
    if (dart.library.js_interop) '../../core/audio/backend_web.dart';
import '../../core/audio/sound_engine.dart';
import '../../core/audio/sound_set.dart';
import '../../core/audio/sound_settings.dart';
import '../../core/logging/app_logger.dart';

export '../../core/audio/sound_set.dart' show Sfx, ThemeVariant;
export '../../core/audio/sound_settings.dart' show SoundLevel, SoundSettings;

/// The game's sound (`docs/design/feel.md`, section 6): the one place a
/// screen asks for one, as `Haptics` is for a vibration
/// (`sounds_only_here_test.dart` fails anything else in lib/ that reaches
/// the engine or the browser's audio). Never throws, never waits: a cue
/// fires in the frame of its tap or not at all.
///
/// The theme has ONE owner: the table's shell (`table_sound.dart`) claims it
/// ([claimTheme]) and maps the server's stage to its variant. Screens never
/// drive it (`sounds_only_here_test.dart`): the scene switcher keeps the
/// arriving and the leaving screen alive together, so they would fight.
///
/// ONE phone at a table plays: the one that opened it ([opened]), and any
/// other whose player turns the sound on ([turn]). Everywhere else nothing is
/// fetched and no output is opened. [on] is what the switch shows.
///
/// The soundboard (08, [board]) is heard on the phone that was tapped, whether
/// or not it plays the tune, unless its sound was turned off ([silenced]).
abstract final class Sounds {
  /// The soundboard's sounds, in its order: a line taken out here takes the
  /// sound off the board (its files, `assets/sounds/board/`, go with it).
  static const board = [
    Sfx('gasp'),
    Sfx('boo'),
    Sfx('crickets'),
    Sfx('drum'),
    Sfx('cat'),
    Sfx('clock'),
    Sfx('door'),
    Sfx('howl'),
  ];

  /// Every cue and theme variant, by name, to its files in the bundle.
  /// Each path must be in `pubspec.yaml`'s assets (`sounds_test.dart`).
  static final catalogue = SoundSet(
    theme: {
      ThemeVariant.table: _tune(Tone.open),
      // Its low strings, far off; it sinks as the light goes. Under 800 Hz, not
      // lower: a phone's speaker gives nothing below 350.
      ThemeVariant.night: _tune(
        const Tone(lowPass: 800, level: 0.7, turn: Duration(seconds: 4)),
      ),
      ThemeVariant.dawn: _tune(
        const Tone(
          turn: Duration(seconds: 1),
          leave: Duration(milliseconds: 3500),
        ),
      ),
      // Its low strings as a heart, from the tune's own beat (66 a minute).
      ThemeVariant.heart: _tune(
        const Tone(
          lowPass: 1000,
          level: 2,
          turn: Duration(milliseconds: 20),
          leave: Duration(milliseconds: 150),
          pulse: Pulse(length: heart, slow: 60 / 66, quickest: 0.38),
        ),
      ),
      // Its strings held under a bow that trembles, four to the beat; under the
      // table's own loudness, for a table that argues.
      ThemeVariant.vote: _tune(
        const Tone(
          lowPass: 1000,
          level: 0.7,
          turn: Duration(seconds: 1),
          tremble: 4 * 66 / 60,
        ),
      ),
    },
    board: {
      for (final sound in board)
        sound: SoundFile([
          'assets/sounds/board/${sound.name}.ogg',
          'assets/sounds/board/${sound.name}.m4a',
        ]),
    },
  );

  /// How long the tune stays once the talk has begun, before it leaves.
  static const dawn = Duration(seconds: 4);

  /// The longest the vote's music goes on over an end board that never says its
  /// first card is turned.
  static const overEnd = Duration(seconds: 8);

  /// How long before a talk's clock runs out its heart begins ...
  static const heart = Duration(seconds: 13);

  /// ... and the most of a talk that it beats through.
  static const heartShare = 0.25;

  /// The one tune, for every stage.
  static SoundFile _tune(Tone tone) => SoundFile(
    const ['assets/sounds/n.ogg', 'assets/sounds/n.m4a'],
    loop: LoopPoints.samples(4096, 6287677, rate: 48000),
    tone: tone,
  );

  /// Muted, the volume and where this phone plays, remembered on this device.
  static final settings = SoundSettings()..addListener(_follow);

  /// Whether this phone sounds at the table it is at.
  static ValueListenable<bool> get on => _on;
  static final _on = ValueNotifier(false);

  /// Whether this phone's sound was turned off: its soundboard is away too.
  static ValueListenable<bool> get silenced => _silenced;
  static final _silenced = ValueNotifier(false);

  /// The soundboard's sound that is on, from the tap to its end.
  static ValueListenable<Sfx?> get struck => _struck;
  static final _struck = ValueNotifier<Sfx?>(null);

  /// The soundboard was opened in this talk: a phone that does not play the
  /// tune may sound until the talk is left.
  static ValueListenable<bool> get boarded => _boarded;
  static final _boarded = ValueNotifier(false);

  /// Whether this platform can sound: where not, no switch is drawn. The
  /// tests draw what the web does.
  static bool available = platformSounds;

  static String? _table;

  static SoundEngine? _engine;
  static ThemeVariant? _wanted;
  static Duration Function()? _into;
  static AppLifecycleListener? _lifecycle;
  static ThemeDriver? _driver;

  /// Called once from `main.dart`, after the skin's art is in (after the
  /// first frame): reads the settings and listens for the first gesture.
  static void start() => unawaited(startWith(catalogue, platformBackend));

  /// [start] with a given set and backend (the tests).
  @visibleForTesting
  static Future<void> startWith(
    SoundSet set,
    AudioBackend Function() backend, {
    bool watchLifecycle = !backendWatchesVisibility,
  }) async {
    if (set.isEmpty || _engine != null) return;
    try {
      await settings.restore();
      final level = settings.value;
      final engine = SoundEngine(
        backend(),
        set,
        log: logger.w,
        muted: _mutedAt(level),
        volume: level.volume,
        struck: (sound) => _struck.value = sound,
      );
      _engine = engine;
      engine
        ..start()
        ..theme(_tuneHere, into: _into);
      if (watchLifecycle) {
        _lifecycle = AppLifecycleListener(
          onHide: () => engine.visible(false),
          onShow: () => engine.visible(true),
        );
      }
    } on Object catch (e) {
      logger.w('Sounds: could not start: $e');
    }
  }

  /// Fires [cue] now, or drops it when it cannot sound now (before the first
  /// touch, muted, hidden, not decoded yet).
  static void play(Sfx cue) => _engineDo('$cue', (engine) => engine.play(cue));

  /// The soundboard was opened, by the tap being handled: only now are its
  /// files asked for, the first time.
  static void openBoard() {
    _boarded.value = true;
    _follow();
    _engineDo('board', (engine) => engine.board(open: true));
  }

  static void closeBoard() =>
      _engineDo('board', (engine) => engine.board(open: false));

  /// The talk is over (the server's word, or the screen gone): the board shuts
  /// ([boarded]) and nothing of it sounds on.
  static void leaveBoard() {
    if (!_boarded.value) return;
    _boarded.value = false;
    _engineDo(
      'board',
      (engine) => engine
        ..board(open: false)
        ..hush(),
    );
    _follow();
  }

  /// [sound], one of the [board]'s, on the finger's way down; it cuts the one
  /// before it.
  static void strike(Sfx sound) =>
      _engineDo('$sound', (engine) => engine.strike(sound));

  static void _engineDo(String what, void Function(SoundEngine engine) body) {
    final engine = _engine;
    if (engine == null) return;
    try {
      body(engine);
    } on Object catch (e) {
      logger.w('Sounds: $what: $e');
    }
  }

  static bool _mutedAt(SoundLevel level) =>
      level.muted || !(level.soundsAt(_table) || _boarded.value);

  /// Makes the caller the theme's one owner. A shell that arrives while the
  /// one before it is still leaving takes it over: the earlier handle drives
  /// nothing from then on.
  static ThemeDriver claimTheme() => _driver = ThemeDriver._();

  /// The piece of the theme asked for (the tests).
  @visibleForTesting
  static ThemeVariant? get wanted => _wanted;

  /// The piece this phone plays: none where it does not play the tune, though
  /// its soundboard sounds.
  static ThemeVariant? get _tuneHere =>
      settings.value.soundsAt(_table) ? _wanted : null;

  static void _theme(ThemeVariant? variant, Duration Function()? into) {
    _wanted = variant;
    _into = into;
    _engineDo(
      'theme $variant',
      (engine) => engine.theme(_tuneHere, into: into),
    );
  }

  /// The end board's first moment has come: a [hanged] card stamped (the vote's
  /// music falls), or anything else (it fades). Nothing waits for it.
  static void verdict({required bool hanged}) =>
      _driver?.verdict?.call(hanged: hanged);

  /// This phone opened [table]: it is the one that plays there (unless it was
  /// turned off on this phone before: that is remembered).
  static void opened(String table) => unawaited(settings.setPlaysAt(table));

  /// The switch: on, this phone plays at the table it is at, whoever opened
  /// it; off, it is silent, here and at the next table, until turned on.
  static void turn({required bool on}) {
    final table = _table;
    if (on && table != null) unawaited(settings.setPlaysAt(table));
    unawaited(settings.setMuted(!on));
  }

  static void setVolume(double volume) => unawaited(settings.setVolume(volume));

  static void _follow() {
    final level = settings.value;
    _on.value = level.soundsAt(_table);
    _silenced.value = level.muted;
    _engineDo(
      'settings',
      (engine) => engine
        ..setMuted(_mutedAt(level))
        ..theme(_tuneHere, into: _into)
        ..setVolume(level.volume),
    );
  }

  /// Forgets the engine (the tests).
  @visibleForTesting
  static void reset() {
    settings.forget();
    _lifecycle?.dispose();
    _lifecycle = null;
    _engine = null;
    _wanted = null;
    _into = null;
    _driver = null;
    _table = null;
    _boarded.value = false;
    _on.value = false;
    _struck.value = null;
  }
}

/// The theme's one owner's handle ([Sounds.claimTheme]).
final class ThemeDriver {
  ThemeDriver._();

  bool get _drives => identical(Sounds._driver, this);

  /// The table this phone is at (its code; null at none).
  void at(String? table) {
    if (!_drives || table == Sounds._table) return;
    Sounds._table = table;
    Sounds._follow();
  }

  /// The stage's piece of the theme; null lets it fade out. Asked before the
  /// first touch, it starts on that touch; the same one again does nothing.
  /// Never throws, never waits. [into]: how far into its beat it is joined,
  /// asked the moment it starts.
  void set(ThemeVariant? variant, {Duration Function()? into}) {
    if (_drives) Sounds._theme(variant, into);
  }

  /// Told of the end board's first moment ([Sounds.verdict]).
  void Function({required bool hanged})? verdict;

  /// No piece is wanted any more, and the one that plays falls.
  void fall() {
    if (!_drives) return;
    Sounds._wanted = null;
    Sounds._engineDo('fall', (engine) => engine.fall());
  }

  /// The piece this phone sounds now, if any.
  ThemeVariant? get playing => _drives ? Sounds._engine?.playing : null;

  /// Whether [variant] would start now, with nothing to open, fetch or decode.
  bool ready(ThemeVariant variant) =>
      _drives && (Sounds._engine?.ready(variant) ?? false);

  /// A moment at rest: what [set] asked for may be opened, fetched and
  /// decoded now. False while it still waits for the page's first touch.
  bool quiet() {
    if (!_drives) return true;
    Sounds._engine?.quiet();
    return Sounds._engine?.settled ?? false;
  }

  /// Gives the theme up: it fades out, unless another shell has taken it
  /// over.
  void release() {
    if (!_drives) return;
    set(null);
    Sounds._driver = null;
  }
}
