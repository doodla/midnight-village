import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';

import '../logging/app_logger.dart';
import 'refused_storage_stub.dart'
    if (dart.library.js_interop) 'refused_storage_web.dart'
    as platform;

/// Whether this browser keeps nothing for the page: site data blocked, an
/// in-app browser without storage, a page not served securely. The sign-in
/// then lives in memory, for this visit, so the player can still play; a
/// reload would lose it, so the app does not reload itself (`newBuild`).
bool get storageRefused => _refused;
var _refused = false;

/// Asks once, before anything is read ([refuses]: a test's own answer), and
/// [onWeb] goes on listening: a browser can let itself be read and refuse the
/// first write ([_UntilRefused]).
void mindRefusedStorage({
  bool Function() refuses = platform.refusesStorage,
  bool onWeb = kIsWeb,
}) {
  _refused = false;
  if (refuses()) {
    _goOnInMemory();
  } else if (onWeb) {
    FlutterSecureStoragePlatform.instance = _UntilRefused(
      FlutterSecureStoragePlatform.instance,
    );
  }
}

FlutterSecureStoragePlatform _goOnInMemory() {
  _refused = true;
  logger.w('This browser keeps nothing: the sign-in is for this visit only');
  return FlutterSecureStoragePlatform.instance = _ThisVisit();
}

/// The browser's storage, until it refuses a write while it holds nothing.
/// Where something is saved, or that cannot be told, the failure is thrown as
/// ever: it may be a player's account.
class _UntilRefused extends FlutterSecureStoragePlatform {
  _UntilRefused(this._browser);

  final FlutterSecureStoragePlatform _browser;

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {
    try {
      await _browser.write(key: key, value: value, options: options);
    } catch (_) {
      final saved = await _browser.readAll(options: options);
      if (saved.isNotEmpty) rethrow;
      final now = storageRefused
          ? FlutterSecureStoragePlatform.instance
          : _goOnInMemory();
      await now.write(key: key, value: value, options: options);
    }
  }

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) => _browser.read(key: key, options: options);

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) => _browser.containsKey(key: key, options: options);

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) => _browser.delete(key: key, options: options);

  @override
  Future<Map<String, String>> readAll({required Map<String, String> options}) =>
      _browser.readAll(options: options);

  @override
  Future<void> deleteAll({required Map<String, String> options}) =>
      _browser.deleteAll(options: options);
}

/// The secure storage's place taken by plain memory.
class _ThisVisit extends FlutterSecureStoragePlatform {
  final _values = <String, String>{};

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async => _values[key] = value;

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async => _values[key];

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async => _values.containsKey(key);

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async => _values.remove(key);

  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async => {..._values};

  @override
  Future<void> deleteAll({required Map<String, String> options}) async =>
      _values.clear();
}
