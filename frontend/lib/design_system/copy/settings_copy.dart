part of 'copy.dart';

/// This phone's settings, a sheet over any screen. Its button is "Close".
abstract final class SettingsCopy {
  static const sound = Words._('Sound');
  static const vibration = Words._('Vibration');
  static const lessMovement = Words._('Less movement');
  static const androidApp = Words._('Android app');
  static const get = Words._('Get');

  /// Spoken only: the opener and the sheet.
  static const spoken = Words._('Settings');
}
