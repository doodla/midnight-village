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

/// Asks once, before anything is read ([refuses]: a test's own answer). Not
/// taken for a refusal: a read or a write that fails later, when an account may
/// well be saved here.
void mindRefusedStorage({bool Function() refuses = platform.refusesStorage}) {
  _refused = refuses();
  if (!_refused) return;
  logger.w('This browser keeps nothing: the sign-in is for this visit only');
  FlutterSecureStoragePlatform.instance = _ThisVisit();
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
