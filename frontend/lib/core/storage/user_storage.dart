import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../features/auth/domain/user.dart';
import '../logging/app_logger.dart';

/// Secure storage for user profile data.
class UserStorage {
  UserStorage({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _displayNameKey = 'display_name';
  static const _userIdKey = 'user_id';

  /// Retrieves stored user data.
  ///
  /// Returns [User] if both id and displayName are stored and valid,
  /// null otherwise. Clears corrupted data if validation fails.
  ///
  /// Another tab may be saving a new player meanwhile. The id is read first and
  /// written last, so a new id never comes with the old name; an old id is not
  /// the tokens' player, and its reader looks again.
  Future<User?> getUser() async {
    final userIdStr = await _storage.read(key: _userIdKey);
    final displayName = await _storage.read(key: _displayNameKey);

    if (displayName == null || userIdStr == null) {
      return null;
    }

    final userId = int.tryParse(userIdStr);
    if (userId == null) {
      logger.w(
        'UserStorage.getUser: stored userId "$userIdStr" is not an integer, clearing corrupted data',
      );
      await clear();
      return null;
    }

    try {
      return User(id: userId, displayName: displayName);
    } on ArgumentError catch (e) {
      logger.w(
        'UserStorage.getUser: invalid stored data: $e, clearing corrupted data',
      );
      await clear();
      return null;
    }
  }

  /// Checks if valid user data is stored.
  Future<bool> get hasUser async => await getUser() != null;

  /// Writes the new name of the account saved here, if that is still [id]:
  /// another tab may have saved another player since. Only the name: a write
  /// that fails leaves the account as it was.
  Future<void> correctName(String name, {required int id}) async {
    if (await _storage.read(key: _userIdKey) != '$id') return;
    await _storage.write(key: _displayNameKey, value: name);
  }

  /// Saves user data with rollback on partial failure.
  ///
  /// Throws [ArgumentError] if id is not positive or displayName is empty.
  Future<void> saveUser({required int id, required String displayName}) async {
    if (id <= 0) {
      throw ArgumentError.value(id, 'id', 'must be positive');
    }
    if (displayName.trim().isEmpty) {
      throw ArgumentError.value(
        displayName,
        'displayName',
        'must not be empty',
      );
    }

    try {
      await _storage.write(key: _displayNameKey, value: displayName);
    } catch (e, stack) {
      logger.e('Failed to save display name', error: e, stackTrace: stack);
      rethrow;
    }
    try {
      await _storage.write(key: _userIdKey, value: id.toString());
    } catch (e) {
      // Rollback the first write, but don't mask the original error
      try {
        await _storage.delete(key: _displayNameKey);
      } catch (rollbackError) {
        logger.w('Rollback failed during saveUser: $rollbackError');
      }
      rethrow;
    }
    logger.d('UserStorage.saveUser: id=$id');
  }

  /// Whose account it is, put right alone: the name stays as it is saved.
  Future<void> correctId(int id) async {
    await _storage.write(key: _userIdKey, value: '$id');
  }

  Future<void> clear() async {
    await Future.wait([
      _storage.delete(key: _userIdKey),
      _storage.delete(key: _displayNameKey),
    ]);
    logger.d('UserStorage.clear completed');
  }
}
