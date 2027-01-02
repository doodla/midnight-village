import 'package:flutter/foundation.dart';

import '../storage/device_preferences.dart';

/// Muted, the volume, where this phone plays and which table it opened, as
/// this device last left them.
@immutable
final class SoundLevel {
  const SoundLevel({
    this.muted = false,
    this.volume = 1,
    this.playsAt,
    this.opened,
  });

  /// Soft: the phone that plays may lie in somebody's hand.
  static const standard = SoundLevel(volume: 0.6);

  final bool muted;

  /// 0 (silent) to 1 (as mixed).
  final double volume;

  /// The table (its code) this phone plays the music of: the one it opened,
  /// or where its player turned the sound on. One phone at a table plays
  /// unless somebody asks for another.
  final String? playsAt;

  /// The last table (its code) this phone opened: turned off there, it is
  /// still the one that plays.
  final String? opened;

  /// Whether this phone sounds at [table].
  bool soundsAt(String? table) => !muted && table != null && playsAt == table;

  SoundLevel _with({
    bool? muted,
    double? volume,
    String? playsAt,
    String? opened,
  }) => SoundLevel(
    muted: muted ?? this.muted,
    volume: volume ?? this.volume,
    playsAt: playsAt ?? this.playsAt,
    opened: opened ?? this.opened,
  );

  @override
  bool operator ==(Object other) =>
      other is SoundLevel &&
      other.muted == muted &&
      other.volume == volume &&
      other.playsAt == playsAt &&
      other.opened == opened;

  @override
  int get hashCode => Object.hash(muted, volume, playsAt, opened);
}

/// The sound settings, remembered on the device (`DevicePreferences`) and
/// listenable. A failed read is the standard level; a failed write is logged
/// and the level holds for this visit.
class SoundSettings extends ValueNotifier<SoundLevel> {
  SoundSettings({DevicePreferences? preferences})
    : _preferences = preferences ?? DevicePreferences(),
      super(SoundLevel.standard);

  final DevicePreferences _preferences;

  static const mutedKey = 'sound.muted';
  static const volumeKey = 'sound.volume';
  static const playsAtKey = 'sound.playsAt';
  static const openedKey = 'sound.opened';

  /// For [setPlaysAt]: no table.
  static const nowhere = '';

  /// The keys set this visit: each is newer than what the device held.
  final _set = <String>{};

  /// Reads what this device remembered (fast; never throws).
  Future<void> restore() async {
    final muted = await _preferences.readString(mutedKey);
    final volume = double.tryParse(
      await _preferences.readString(volumeKey) ?? '',
    );
    final playsAt = await _preferences.readString(playsAtKey);
    final opened = await _preferences.readString(openedKey);
    value = SoundLevel(
      muted: _set.contains(mutedKey) ? value.muted : muted == '1',
      playsAt: _set.contains(playsAtKey) ? value.playsAt : playsAt,
      opened: _set.contains(openedKey) ? value.opened : opened,
      volume: _set.contains(volumeKey) || volume == null || volume.isNaN
          ? value.volume
          : volume.clamp(0, 1).toDouble(),
    );
  }

  Future<void> setMuted(bool muted) async {
    _change(mutedKey, value._with(muted: muted));
    await _preferences.writeString(mutedKey, muted ? '1' : '0');
  }

  Future<void> setVolume(double volume) async {
    final v = volume.isNaN ? value.volume : volume.clamp(0, 1).toDouble();
    _change(volumeKey, value._with(volume: v));
    await _preferences.writeString(volumeKey, '$v');
  }

  Future<void> setPlaysAt(String table) async {
    _change(playsAtKey, value._with(playsAt: table));
    await _preferences.writeString(playsAtKey, table);
  }

  Future<void> setOpened(String table) async {
    _change(openedKey, value._with(opened: table));
    await _preferences.writeString(openedKey, table);
  }

  void _change(String key, SoundLevel level) {
    _set.add(key);
    value = level;
  }

  /// As a device that has never set anything (`Sounds.reset`, the tests).
  void forget() {
    _set.clear();
    value = SoundLevel.standard;
  }
}
