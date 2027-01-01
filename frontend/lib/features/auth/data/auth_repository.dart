import 'dart:async';

import '../../../core/requests/player_request.dart';
import '../../../core/api/api_exception.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/storage/token_claims.dart';
import '../../../core/storage/token_storage.dart';
import '../../../core/storage/user_storage.dart';
import '../domain/user.dart';
import 'auth_service.dart';

/// A new guest account was asked for while this device holds one the server
/// has not refused: refused here, so a seat is never lost to a second
/// account (see [AuthRepository.createGuest]).
class SavedAccountExists implements Exception {
  const SavedAccountExists();

  @override
  String toString() => 'SavedAccountExists';
}

/// Repository coordinating auth service and token storage.
///
/// Single source of truth for authentication state.
class AuthRepository {
  AuthRepository({
    required AuthService authService,
    required TokenStorage tokenStorage,
    required UserStorage userStorage,
    DateTime Function()? now,
  }) : _authService = authService,
       _tokenStorage = tokenStorage,
       _userStorage = userStorage,
       _now = now ?? DateTime.now;

  final AuthService _authService;
  final TokenStorage _tokenStorage;
  final UserStorage _userStorage;
  final DateTime Function() _now;

  /// An access token this close to its end is renewed before it is used,
  /// so the first read does not go out only to be refused.
  static const renewBefore = Duration(minutes: 1);

  /// Reads this device's saved account back.
  ///
  /// - No account saved: null.
  /// - Its access token still works (its own `exp`, or unreadable): the
  ///   account, with no request at all.
  /// - Else the tokens are renewed (one request). The server refusing them
  ///   (401: the account is gone) clears them: null. Anything else (no
  ///   network, a timeout, a 5xx, an answer that is not the server's) keeps
  ///   them and is thrown: the account is there, it could not be asked
  ///   about yet, and the caller asks again. A failure to reach the server
  ///   is never "no account".
  ///
  /// Always one player's, whole: another tab saves a new name one part after
  /// another, so parts of two players are looked at again
  /// ([_lookAgain]) before they are believed.
  Future<User?> tryRestoreSession() => _restore(_looks, {});

  /// How often, and after how long each, a saved account in parts is read
  /// again: a save takes some milliseconds.
  static const _looks = 5;
  static const _lookAgain = Duration(milliseconds: 60);

  /// By the tokens this tab holds, or by [saved], another tab's: held here only
  /// once they are known to be one player's.
  ///
  /// An older try's late answer (the player asked for another meanwhile) changes
  /// nothing once this tab holds another player ([SameSignIn.isStill]).
  ///
  /// [asked] are the refresh tokens this try has asked the server about: none
  /// is asked about twice, so it ends whatever storage holds or keeps.
  Future<User?> _restore(
    int looks,
    Set<String> asked, [
    HeldTokens? saved,
  ]) async {
    String? renewing;
    try {
      if (saved == null &&
          _tokenStorage.held == (access: null, refresh: null)) {
        return await _restore(looks, asked, await _tokenStorage.saved);
      }
      final hasTokens = saved?.isWhole ?? await _tokenStorage.hasTokens;
      if (!hasTokens) {
        logger.d('No tokens found');
        return null;
      }

      final refreshToken = saved?.refresh ?? await _tokenStorage.refreshToken;
      if (refreshToken == null) {
        logger.w('Refresh token unexpectedly null after hasTokens check');
        return null;
      }

      var user = await _userStorage.getUser();
      if (user == null && looks > 0) {
        await Future<void>.delayed(_lookAgain);
        return await _restore(looks - 1, asked, saved);
      }
      if (user == null) {
        logger.w('User data missing or invalid, clearing session');
        await _cleanupSession();
        return null;
      }

      final access = saved?.access ?? await _tokenStorage.accessToken;
      final owner = tokenOwner(refreshToken);
      final accessOwner = access == null ? null : tokenOwner(access);
      final accessIsTheirs =
          owner == null || accessOwner == null || accessOwner == owner;
      final id = owner == null ? null : int.tryParse(owner);
      if (!accessIsTheirs || (id != null && id != user.id)) {
        if (looks > 0) {
          await Future<void>.delayed(_lookAgain);
          return await _restore(looks - 1, asked, await _tokenStorage.saved);
        }
        // Left so by an interrupted save: the sign-in is the account (its seat
        // is the server's); only the name kept beside it was another's.
        logger.w('Saved account in parts: following its sign-in');
        user = User(id: id ?? user.id, displayName: user.displayName);
        unawaited(
          _userStorage
              .correctId(user.id)
              .catchError(
                (Object e) => logger.w('Whose account it is is not saved: $e'),
              ),
        );
      }

      if (asked.contains(refreshToken)) {
        logger.w('The saved sign-in is one already asked about: let go of');
        return null;
      }
      if (saved != null) _tokenStorage.follow(saved);

      final expiry = access == null ? null : accessTokenExpiry(access);
      if (access != null &&
          accessIsTheirs &&
          (expiry == null || _now().add(renewBefore).isBefore(expiry))) {
        logger.i('Session restored from storage: userId=${user.id}');
        return user;
      }

      logger.d('Access token expired, renewing...');
      renewing = refreshToken;
      asked.add(refreshToken);
      final tokens = await _authService.refreshToken(refreshToken);
      if (!await _tokenStorage.isStill(refreshToken)) {
        return await _restore(_looks, asked);
      }
      await _tokenStorage.saveTokens(
        accessToken: tokens.access,
        refreshToken: tokens.refresh,
      );
      logger.i('Session restored: userId=${user.id}');
      return user;
    } on UnauthorizedException catch (e) {
      // The server refused the saved tokens: the account is gone.
      logger.w('Session refused: $e');
      if (renewing != null && !await _tokenStorage.isStill(renewing)) {
        return await _restore(_looks, asked);
      }
      return await _cleanupSession() ? null : await _restore(_looks, asked);
    } on ApiException catch (e) {
      // No usable answer: the account is kept, and asked about again.
      logger.w('Session not restored yet: $e');
      rethrow;
    } catch (e, stack) {
      // This device's storage could not be read: nothing to restore.
      logger.e(
        'Session restore failed (unexpected)',
        error: e,
        stackTrace: stack,
      );
      try {
        await _cleanupSession();
      } catch (cleanupError, cleanupStack) {
        logger.w(
          'Cleanup also failed during session restore error handling',
          error: cleanupError,
          stackTrace: cleanupStack,
        );
      }
      return null;
    }
  }

  /// Whether the tokens held here are [user]'s: once this tab's sign-in is
  /// gone, it holds the one another tab saved. By the token's own word
  /// (`user_id`), from memory: a tap's request waits for no storage. A token
  /// that cannot be read is taken as theirs.
  bool holds(User user) {
    final access = _tokenStorage.held?.access;
    final owner = access == null ? null : tokenOwner(access);
    return owner == null || owner == '${user.id}';
  }

  /// Whether this device holds a complete pair of tokens.
  Future<bool> get hasAccount => _tokenStorage.hasTokens;

  /// Creates a guest account and stores tokens.
  ///
  /// [displayName] is optional - server generates one if not provided.
  /// While this device holds a saved account, a new one is made only when
  /// [replacing] it (the player is signed in with it and the server has
  /// said where they sit): otherwise [SavedAccountExists] is thrown and
  /// nothing is sent, so a seat is never lost to a second account.
  /// Returns the created user.
  /// Throws [ApiException] on failure.
  Future<User> createGuest(
    Door door, {
    String? displayName,
    bool replacing = false,
  }) async {
    if (!replacing && await _tokenStorage.hasTokens) {
      throw const SavedAccountExists();
    }
    final response = await _authService.createGuest(
      door,
      displayName: displayName,
    );

    // Save tokens first
    await _tokenStorage.saveTokens(
      accessToken: response.tokens.access,
      refreshToken: response.tokens.refresh,
    );

    // Save user data - rollback tokens if this fails
    try {
      await _userStorage.saveUser(
        id: response.user.id,
        displayName: response.user.displayName,
      );
    } catch (e) {
      logger.w('User save failed, rolling back tokens');
      await _tokenStorage.deleteTokens();
      rethrow;
    }

    logger.i('Guest account created: userId=${response.user.id}');
    return response.user;
  }

  /// The server has given [user] a new name: kept for the next start.
  Future<void> renamed(User user) =>
      _userStorage.correctName(user.displayName, id: user.id);

  /// Clears stored tokens and user data (logout).
  ///
  /// Throws if cleanup fails - caller should handle appropriately.
  Future<void> logout() async {
    await _cleanupSession();
    logger.i('Logged out');
  }

  /// Clears this tab's account, and the saved one when it is the same: false
  /// when another tab has saved another player's, which stays. One that cannot
  /// be read is cleared too: it would keep every new name out.
  Future<bool> _cleanupSession() async {
    final mine = _tokenStorage.held?.owner;
    if (mine != null) {
      User? saved;
      try {
        saved = await _userStorage.getUser();
      } catch (e) {
        logger.w('The saved player cannot be read: $e');
      }
      if (saved != null && '${saved.id}' != mine) {
        await _tokenStorage.deleteTokens();
        return false;
      }
    }
    await Future.wait([_tokenStorage.deleteTokens(), _userStorage.clear()]);
    return true;
  }
}
