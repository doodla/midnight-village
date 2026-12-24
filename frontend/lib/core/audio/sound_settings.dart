import 'package:flutter/foundation.dart';

import '../storage/device_preferences.dart';

/// Muted, the volume and where this phone plays, as this device last left
/// them.
@immutable
final class SoundLevel {
  const SoundLevel({this.muted = false, this.volume = 1, this.playsAt});

  /// Soft: the phone that plays may lie in somebody's hand.
  static const standard = SoundLevel(volume: 0.6);

  final bool muted;

  /// 0 (silent) to 1 (as mixed).
  final double volume;

  /// The table (its code) this phone plays the music of: the one it opened,
  /// or where its player turned the sound on. One phone at a table plays
  /// unless somebody asks for another.
  final String? playsAt;

  /// Whether this phone sounds at [table].
  bool soundsAt(String? table) => !muted && table != null && playsAt == table;

  SoundLevel _with({bool? muted, double? volume, String? playsAt}) =>
      SoundLevel(
        muted: muted ?? this.muted,
        volume: volume ?? this.volume,
        playsAt: playsAt ?? this.playsAt,
      );

  @override
  bool operator ==(Object other) =>
      other is SoundLevel &&
      other.muted == muted &&
      other.volume == volume &&
      other.playsAt == playsAt;

  @override
  int get hashCode => Object.hash(muted, volume, playsAt);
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

  /// Something was set this visit: it is newer than what the device held.
  bool _set = false;

  /// Reads what this device remembered (fast; never throws).
  Future<void> restore() async {
    final muted = await _preferences.readString(mutedKey);
    final volume = double.tryParse(
      await _preferences.readString(volumeKey) ?? '',
    );
    final playsAt = await _preferences.readString(playsAtKey);
    if (_set) return;
    value = SoundLevel(
      muted: muted == '1',
      playsAt: playsAt,
      volume: volume == null || volume.isNaN
          ? SoundLevel.standard.volume
          : volume.clamp(0, 1).toDouble(),
    );
  }

  Future<void> setMuted(bool muted) async {
    _change(value._with(muted: muted));
    await _preferences.writeString(mutedKey, muted ? '1' : '0');
  }

  Future<void> setVolume(double volume) async {
    final v = volume.isNaN ? value.volume : volume.clamp(0, 1).toDouble();
    _change(value._with(volume: v));
    await _preferences.writeString(volumeKey, '$v');
  }

  Future<void> setPlaysAt(String table) async {
    _change(value._with(playsAt: table));
    await _preferences.writeString(playsAtKey, table);
  }

  void _change(SoundLevel level) {
    _set = true;
    value = level;
  }

  /// As a device that has never set anything (`Sounds.reset`, the tests).
  void forget() {
    _set = false;
    value = SoundLevel.standard;
  }
}
