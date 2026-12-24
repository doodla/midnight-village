import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/host/app_binding.dart';
import '../../core/storage/device_preferences.dart';
import '../../design_system/feel/haptics.dart';
import '../../design_system/skin/skin_choice.dart';

part 'phone_settings.g.dart';

/// What this phone is set to, kept on it. It is this phone's alone: the
/// table's settings (the deck, the lengths) are 03's.
@immutable
class PhoneSettings {
  const PhoneSettings({this.vibration = true, this.lessMovement});

  final bool vibration;

  /// The player's own choice, which wins over the phone's system setting;
  /// null until they have made one (`LessMovement`).
  final bool? lessMovement;

  @visibleForTesting
  static const vibrationKey = 'mv.settings.v1.vibration';
  static const _lessMovementKey = 'mv.settings.v1.less_movement';

  static const _onValue = '1';
  @visibleForTesting
  static const offValue = '0';

  static String _kept(bool on) => on ? _onValue : offValue;
  static bool? _read(String? kept) => switch (kept) {
    _onValue => true,
    offValue => false,
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is PhoneSettings &&
      other.vibration == vibration &&
      other.lessMovement == lessMovement;

  @override
  int get hashCode => Object.hash(vibration, lessMovement);
}

PhoneSettings? _restored;

/// Reads what this phone is set to, before the first frame (`main` awaits it),
/// so nothing moves or vibrates once on a phone that has turned it off.
Future<void> restorePhoneSettings({DevicePreferences? preferences}) async {
  final kept = preferences ?? DevicePreferences();
  _restored = PhoneSettings(
    vibration:
        PhoneSettings._read(
          await kept.readString(PhoneSettings.vibrationKey),
        ) ??
        true,
    lessMovement: PhoneSettings._read(
      await kept.readString(PhoneSettings._lessMovementKey),
    ),
  );
}

/// Forgets what [restorePhoneSettings] read, so a test starts as a new phone.
@visibleForTesting
void forgetRestoredPhoneSettings() => _restored = null;

/// This phone's settings. Vibration is obeyed at one place, [Haptics.on]; less
/// movement by all the app draws (`LessMovement`, round the whole app) and by
/// Flutter's own animations ([ChosenMovement]).
@Riverpod(keepAlive: true, name: 'phoneSettingsProvider')
class PhoneSettingsStore extends _$PhoneSettingsStore {
  @override
  PhoneSettings build() {
    final now = _restored ?? const PhoneSettings();
    Haptics.on = now.vibration;
    ChosenMovement.less = now.lessMovement;
    return now;
  }

  Future<void> setVibration({required bool on}) {
    state = PhoneSettings(vibration: on, lessMovement: state.lessMovement);
    Haptics.on = on;
    return _keep(PhoneSettings.vibrationKey, on);
  }

  Future<void> setLessMovement({required bool on}) {
    state = PhoneSettings(vibration: state.vibration, lessMovement: on);
    ChosenMovement.less = on;
    return _keep(PhoneSettings._lessMovementKey, on);
  }

  Future<void> _keep(String key, bool on) => ref
      .read(devicePreferencesProvider)
      .writeString(key, PhoneSettings._kept(on));
}
