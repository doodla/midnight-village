import 'dart:async';
import 'dart:math' as math;

import 'audio_backend.dart';
import 'sound_set.dart';

/// The theme's part of [SoundEngine]: its voices and its decoded variants.
///
/// The music never begins, it goes on: it starts at the place the phone's
/// clock names ([AudioBackend.wallClock]), so no game opens with the same bars
/// as the last, and a phone that comes late starts where the others are. While
/// it sounds it keeps the audio clock ([_t0]: when it was at 0). Every variant
/// is the same length, so a switch starts the new one at the place the old one
/// has reached and the two crossfade in phase. Only a heart ([Tone.pulse]) has
/// a place of its own: the file's first beat, a firm one (some are far weaker).
///
/// Memory is bounded: at most [keptVariants] variants are decoded at once
/// (a 60 s stereo variant is about 20 MB decoded), counting the one being
/// decoded, and one is decoded at a time, only the one wanted. A decode that
/// finishes when it is no longer wanted is released at once. A third variant
/// asked for mid-crossfade waits for the outgoing voice to end (the music
/// playing goes on meanwhile), unless it is already decoded.
class ThemePlayer {
  ThemePlayer(
    this._backend,
    this._set,
    this._pathOf,
    this._log, {
    required Set<String> failed,
    required bool Function() audible,
    required void Function() changed,
  }) : _failed = failed,
       _audible = audible,
       _changed = changed;

  final AudioBackend _backend;
  final SoundSet _set;
  final String? Function(SoundFile) _pathOf;
  final void Function(String) _log;

  /// The engine's files given up on for this visit (one failure each).
  final Set<String> _failed;

  /// Whether the output runs now. A fade asked of one that stands still would
  /// be heard when it runs again, perhaps in the night: the voice is cut.
  final bool Function() _audible;

  /// Something ended or arrived: the engine brings things in line again.
  final void Function() _changed;

  /// The theme variants kept decoded at once: the one playing and the one
  /// it came from.
  static const keptVariants = 2;

  /// The variant a stage asked for.
  ThemeVariant? wanted;

  /// How far into its beat [wanted] is joined, asked as it starts.
  Duration Function()? into;

  Voice? _current;
  final _outgoing = <(Voice, double)>[];
  double? _t0;

  /// Decoded variants by path, least recently used first.
  final _held = <String, Clip>{};
  String? _decoding;

  /// Files whose failed fetch has been logged (once a visit).
  final _unfetched = <String>{};

  /// Muted: nothing decoded is kept (12 MB for a tune nobody hears).
  bool _keepNothing = false;

  /// Bumped when the output is dropped: a decode from before is stale.
  int _generation = 0;

  ThemeVariant? get playing => _current?.variant;

  /// Whether [variant] is decoded: asked for, it starts now.
  bool holds(ThemeVariant variant) {
    final file = _set.theme[variant];
    return file != null && _held.containsKey(_pathOf(file));
  }

  /// Voices sounding now, the fading ones included (at most two).
  int get voices {
    final now = _backend.now;
    return (_current == null ? 0 : 1) +
        _outgoing.where((v) => v.$2 > now).length;
  }

  /// Whether any voice is sounding or about to.
  bool get sounding => _current != null || voices > 0;

  /// Brings what plays in line with what is wanted, as far as it can now.
  void reconcile() {
    _prune();
    final wanted = this.wanted;
    if (wanted == null) {
      final leave = _set.theme[_current?.variant]?.tone.leave;
      stop(SoundTiming.seconds(leave ?? SoundTiming.themeOut));
      return;
    }
    if (_current?.variant == wanted) return;
    final file = _set.theme[wanted];
    final path = file == null ? null : _pathOf(file);
    if (file == null || path == null) return;
    final clip = _held.remove(path);
    if (clip == null) {
      _decode(path);
      return;
    }
    _held[path] = clip;
    _switchTo(clip, wanted, file);
    _evict();
  }

  void _switchTo(Clip clip, ThemeVariant variant, SoundFile file) {
    final old = _current;
    final fade = SoundTiming.seconds(
      file.tone.turn ??
          (old == null ? SoundTiming.themeIn : SoundTiming.crossfade),
    );
    if (old != null) _cutOutgoing();
    // The start is scheduled from the clock read at the moment of the call,
    // never from a time read earlier: a start time already past when the
    // source gets it would start at once, out of phase. The lead is at least
    // what the output says it adds (baseLatency), so the start lands ahead
    // of what is being rendered. A real phone must confirm this (the proof
    // runs headless Chromium, whose baseLatency is 10 ms, on no real device).
    final lead = math.max(
      SoundTiming.seconds(SoundTiming.lead),
      _backend.baseLatency,
    );
    final at = _backend.now + lead;
    final t0 = _t0 ??= at - _backend.wallClock;
    _current = _backend.loop(
      clip,
      variant,
      at: at,
      offset: loopPosition(
        file.tone.pulse == null ? at - t0 : file.loop?.start ?? 0,
        clip.seconds,
        file.loop,
      ),
      fadeIn: fade,
      points: file.loop,
      tone: file.tone,
      into: math.max(0, SoundTiming.seconds(into?.call() ?? Duration.zero)),
    );
    if (old == null) return;
    if (!_audible()) return _backend.fadeOut(old, 0);
    // One that leaves fast (a heart) does, whatever comes after it.
    final leave = _set.theme[old.variant]?.tone.leave;
    _fadeOut(
      old,
      leave == null ? fade : math.min(fade, SoundTiming.seconds(leave)),
      at: at,
    );
  }

  /// Muted: out over [fade] seconds, and what was decoded let go of.
  void mute(double fade) {
    _keepNothing = true;
    stop(fade);
    _evict();
  }

  void unmute() => _keepNothing = false;

  /// Fetches what is wanted ahead, with no output open yet.
  void fetchAhead() {
    if (_wantedPath case final path? when !_failed.contains(path)) {
      _backend.fetch(path).ignore();
    }
  }

  /// The theme out over [fade] seconds; the next variant starts where the
  /// phone's clock has brought the tune. Nothing playing: nothing to do (a
  /// voice already fading out is left to end, never cut by a second ask).
  void stop(double fade, {bool falls = false}) {
    final old = _current;
    _t0 = null;
    if (old == null) return;
    _cutOutgoing();
    _current = null;
    if (_audible()) return _fadeOut(old, fade, falls: falls);
    _backend.fadeOut(old, 0);
    _evict();
  }

  /// The output is about to stand still: what is fading out is cut now.
  void cutFades() {
    _cutOutgoing(over: 0);
    _evict();
  }

  /// The output is gone: every voice and decoded variant with it.
  void drop() {
    _generation++;
    _decoding = null;
    _current = null;
    _outgoing.clear();
    _t0 = null;
    for (final clip in _held.values) {
      _release(clip);
    }
    _held.clear();
  }

  void _fadeOut(Voice voice, double fade, {double? at, bool falls = false}) {
    final from = at ?? _backend.now;
    _outgoing.add((voice, from + fade));
    _backend.fadeOut(
      voice,
      fade,
      at: at,
      falls: falls,
      ended: () => _ended(voice),
    );
  }

  /// Keeps at most two voices: a variant still fading out when a third is
  /// asked for is cut (with a ramp too short to click, and shorter than the
  /// lead, so it is silent before the new one starts). A cut voice no longer
  /// holds its variant decoded: the platform keeps its buffer until it stops.
  void _cutOutgoing({double? over}) {
    for (final (voice, _) in _outgoing) {
      _backend.fadeOut(voice, over ?? SoundTiming.seconds(SoundTiming.declick));
    }
    _outgoing.clear();
  }

  void _ended(Voice voice) {
    final before = _outgoing.length;
    _outgoing.removeWhere((v) => identical(v.$1, voice));
    if (_outgoing.length == before) return;
    _evict();
    _changed();
  }

  /// Forgets voices whose fade is over (when the platform's end is late).
  void _prune() {
    final now = _backend.now;
    _outgoing.removeWhere((v) => v.$2 <= now);
  }

  Set<String> get _soundingPaths => {
    for (final v in [?_current, for (final (v, _) in _outgoing) v])
      if (_set.theme[v.variant] case final file?) ?_pathOf(file),
  };

  String? get _wantedPath => switch (wanted) {
    final w? => switch (_set.theme[w]) {
      final file? => _pathOf(file),
      null => null,
    },
    null => null,
  };

  /// Releases the least recent decoded variants that are not sounding and
  /// not wanted while more than [keep] are held.
  void _evict({int keep = keptVariants}) {
    if (_keepNothing) keep = 0;
    final sounding = _soundingPaths;
    final wantedPath = _keepNothing ? null : _wantedPath;
    for (final path in [..._held.keys]) {
      if (_held.length <= keep) return;
      if (sounding.contains(path) || path == wantedPath) continue;
      _release(_held.remove(path)!);
    }
  }

  /// Fetches [path], then decodes it if it is still wanted: a tune that lands
  /// after the deal is not decoded while the night falls (its bytes are kept
  /// for the next time). A failed fetch is tried again the next time the
  /// theme is asked for; a file that does not decode is given up on.
  void _decode(String path) {
    if (_decoding != null || _failed.contains(path)) return;
    _evict(keep: keptVariants - 1);
    if (_held.length >= keptVariants) return;
    final generation = _generation;
    final Future<void> fetched;
    try {
      fetched = _backend.fetch(path);
    } on Object catch (e) {
      _notFetched(path, e);
      return;
    }
    _decoding = path;
    unawaited(
      fetched.then(
        (_) {
          if (generation != _generation) return;
          if (path == _wantedPath && !_keepNothing) {
            _decodeFetched(path, generation);
            return;
          }
          _decoding = null;
          _changed();
        },
        onError: (Object e) {
          _notFetched(path, e);
          if (generation != _generation) return;
          _decoding = null;
          if (path != _wantedPath) _changed();
        },
      ),
    );
  }

  void _decodeFetched(String path, int generation) {
    final Future<Clip> decoded;
    try {
      decoded = _backend.decode(path);
    } on Object catch (e) {
      _decoding = null;
      _gaveUp(path, e);
      return;
    }
    unawaited(
      decoded.then(
        (clip) {
          if (generation != _generation) {
            _release(clip);
            return;
          }
          _decoding = null;
          if (path == _wantedPath && !_keepNothing) {
            _held[path] = clip;
          } else {
            _release(clip);
          }
          _changed();
        },
        onError: (Object e) {
          if (generation != _generation) return;
          _decoding = null;
          _gaveUp(path, e);
          _changed();
        },
      ),
    );
  }

  void _notFetched(String path, Object e) {
    if (!_unfetched.add(path)) return;
    _log('SoundEngine: could not fetch $path (asked again later): $e');
  }

  void _gaveUp(String path, Object e) {
    if (!_failed.add(path)) return;
    _log('SoundEngine: could not decode $path (not tried again): $e');
  }

  void _release(Clip clip) {
    try {
      _backend.release(clip);
    } on Object catch (e) {
      _log('SoundEngine: release failed: $e');
    }
  }
}
