part of 'copy.dart';

/// This phone's settings, a sheet over any screen. Its button is "Close".
abstract final class SettingsCopy {
  static const showCode = Words._('Show the code');

  /// On the page with the code: the table is at another stage than when it was
  /// opened.
  static const movingOn = Words._('The game is moving on');
  static const sound = Words._('Sound');
  static const vibration = Words._('Vibration');
  static const lessMovement = Words._('Less movement');
  static const androidApp = Words._('Android app');
  static const get = Words._('Get');

  /// Spoken only: the opener and the sheet.
  static const spoken = Words._('Settings');
}
