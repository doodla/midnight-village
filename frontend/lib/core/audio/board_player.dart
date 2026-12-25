import 'dart:async';
import 'dart:math' as math;

import 'audio_backend.dart';
import 'sound_set.dart';

/// The soundboard's sounds (08): one at a time, a new one cuts the last. The
/// files are asked for when the board is first [open]ed, never before; a sound
/// struck while its file is still on its way starts when it lands, unless
/// another was struck since or [SoundTiming.lateStrike] has passed.
///
/// [SoundEngine]'s, as `ThemePlayer` is: it asks nothing of the output's state
/// but [_audible].
class BoardPlayer {
  BoardPlayer(
    this._backend,
    this._files,
    this._pathOf,
    this._log, {
    required bool Function() audible,
    void Function(Sfx? sound) told = _silent,
  }) : _audible = audible,
       _told = told;

  final AudioBackend _backend;
  final Map<Sfx, SoundFile> _files;
  final String? Function(SoundFile file) _pathOf;
  final void Function(String message) _log;
  final bool Function() _audible;

  /// Told which sound is on, from the strike to its end (null: none).
  final void Function(Sfx? sound) _told;

  /// Whether the board lies open: the output is kept awake for it.
  bool open = false;

  final _clips = <Sfx, Clip>{};
  final _loading = <Sfx>{};

  /// Bumped when the output is dropped: what was decoded on it is stale.
  int _generation = 0;

  Sfx? _struck;
  Shot? _shot;
  Timer? _late;
  double _volume = 1;

  /// Fetches and decodes what is not here yet (one that failed is asked for
  /// again).
  void load() => _files.keys.forEach(_load);

  /// [sound] now, over whatever is on.
  void strike(Sfx sound, double volume) {
    hush();
    if (!_files.containsKey(sound)) return;
    _struck = sound;
    _volume = volume;
    _late = Timer(SoundTiming.lateStrike, hush);
    _told(sound);
    _load(sound);
    ready();
  }

  /// Starts what was struck, once its clip is here and the output runs.
  void ready() {
    final struck = _struck;
    final clip = _clips[struck];
    if (struck == null || clip == null || _shot != null || !_audible()) return;
    _late?.cancel();
    late final Shot shot;
    shot = _backend.shoot(
      clip,
      gain: 1 / math.max(_volume, _quietest),
      ended: () {
        if (identical(_shot, shot)) hush();
      },
    );
    _shot = shot;
  }

  /// The volume is the tune's, soft under a table's talk; a struck sound is
  /// heard over it: at full from this volume up, and softer with it below.
  static const _quietest = 0.6;

  /// The output was taken from under a sound: it does not go on later (one
  /// struck since still waits its turn).
  void broken() {
    if (_shot != null) hush();
  }

  /// Nothing is on any more.
  void hush() {
    _late?.cancel();
    _late = null;
    final shot = _shot;
    _shot = null;
    if (shot != null) {
      _backend.cut(shot, SoundTiming.seconds(SoundTiming.declick));
    }
    if (_struck == null) return;
    _struck = null;
    _told(null);
  }

  /// The output closed: what was decoded on it went with it.
  void drop() {
    _generation++;
    _shot = null;
    hush();
    _clips.values.forEach(_release);
    _clips.clear();
    _loading.clear();
  }

  void _load(Sfx sound) {
    if (_clips.containsKey(sound)) return;
    final path = _pathOf(_files[sound]!);
    if (path == null || !_loading.add(sound)) return;
    final generation = _generation;
    unawaited(
      Future.sync(() => _backend.decode(path)).then(
        (clip) {
          if (generation != _generation) {
            _release(clip);
            return;
          }
          _loading.remove(sound);
          _clips[sound] = clip;
          ready();
        },
        onError: (Object e) {
          if (generation != _generation) return;
          _loading.remove(sound);
          _log('SoundEngine: could not load $path: $e');
        },
      ),
    );
  }

  void _release(Clip clip) {
    try {
      _backend.release(clip);
    } on Object catch (e) {
      _log('SoundEngine: release failed: $e');
    }
  }

  static void _silent(Sfx? _) {}
}
