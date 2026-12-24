import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../logging/app_logger.dart';
import 'other_tab_writes.dart';
import 'token_claims.dart';

/// The session's two tokens as this app holds them.
typedef HeldTokens = ({String? access, String? refresh});

extension WholePair on HeldTokens {
  /// A complete pair for the refresh flow (an access token alone is not a
  /// session).
  bool get isWhole =>
      (access?.isNotEmpty ?? false) && (refresh?.isNotEmpty ?? false);

  /// Whose sign-in it is: the refresh token's player, whom every renewal is
  /// for; the access token's only when that one says nothing. Null when neither
  /// does.
  String? get owner =>
      [refresh, access].nonNulls.map(tokenOwner).nonNulls.firstOrNull;
}

/// The session's JWT tokens: kept in memory, and in the platform's secure
/// storage (Keychain on iOS, EncryptedSharedPreferences on Android, WebCrypto
/// over localStorage on the web) so they outlive the app.
///
/// Storage is read once, on the first read of a token (the saved session
/// read back at start), and written through on every change: from then on
/// every reader (a request's `Authorization`, the socket's connect, a
/// refresh) gets the value in memory, and [held] gives it without waiting,
/// so a tap's request leaves the phone in the tap's own task. (On the web a
/// read of secure storage is WebCrypto, whose answers come in later tasks,
/// behind the app's frames: a request that waited for it left 0.4 to 1.6 s
/// after the finger.)
///
/// A change made here is in memory at once (a token a refresh rotated is the
/// next one sent) and then in storage. A new sign-in that cannot be written is
/// thrown, and memory is read again from storage; a renewed one goes on in
/// memory alone, and storage keeps tokens of the same player. A write can hang
/// for good, so no change waits for the one before it, and nobody waits for a
/// renewed sign-in's: one that ends late is put right ([_putRight]).
///
/// Two tabs of one browser share one saved session: a change another tab
/// writes ([otherTabWrites]: the browser's `storage` event) is read back into
/// this tab's memory, and until that read is done this tab sends what it held.
/// A change in this tab wins over a read back that was under way.
///
/// A tab goes on as the player it holds. Another player saved by another tab
/// (a new name there) is not taken into this tab's memory, and this tab's
/// player, renewed or gone, is not written over that one: the saved session is
/// the last new name's, and a tab that opens follows it.
class TokenStorage {
  TokenStorage({FlutterSecureStorage? storage, Stream<void>? otherTabWrites})
    : _storage = storage ?? const FlutterSecureStorage() {
    _otherTab = (otherTabWrites ?? secureStorageWritesInOtherTabs()).listen(
      (_) => _readBack(),
    );
  }

  final FlutterSecureStorage _storage;
  late final StreamSubscription<void> _otherTab;

  static const _accessTokenKey = 'access_token';
  static const _refreshTokenKey = 'refresh_token';

  /// The tokens in memory; null until storage has been read.
  HeldTokens? _held;

  /// The read of storage under way.
  Future<HeldTokens>? _reading;

  /// Moves on with every change made here and every read back started, so
  /// a read that began before it does not overwrite it.
  var _version = 0;

  /// The tokens, without waiting: null only before storage has been read
  /// once (then [accessToken] and [refreshToken] read it).
  HeldTokens? get held => _held;

  Future<String?> get accessToken async => (await _tokens()).access;

  Future<String?> get refreshToken async => (await _tokens()).refresh;

  /// Whether both tokens are present and non-empty.
  Future<bool> get hasTokens async => (await _tokens()).isWhole;

  Future<HeldTokens> _tokens() {
    final held = _held;
    if (held != null) return Future.value(held);
    return _reading ??= _read();
  }

  /// Reads storage into memory (unless a change made here meanwhile is
  /// newer). A failed read is tried again by the next reader.
  Future<HeldTokens> _read() async {
    final version = _version;
    try {
      final read = await saved;
      if (version == _version && _mayHold(read)) {
        _held = read;
        logger.d(
          'TokenStorage: read from storage (access '
          '${read.access != null ? "present" : "absent"}, refresh '
          '${read.refresh != null ? "present" : "absent"})',
        );
      }
      return _held ?? read;
    } finally {
      _reading = null;
    }
  }

  /// What storage holds now, whoever's: this tab goes on with what it holds,
  /// until it is to [follow] it.
  Future<HeldTokens> get saved async {
    final values = await Future.wait([
      _storage.read(key: _accessTokenKey),
      _storage.read(key: _refreshTokenKey),
    ]);
    return (access: values[0], refresh: values[1]);
  }

  /// Whether [read] may take the place of what this tab holds: while it holds
  /// a player, only that player's own pair.
  bool _mayHold(HeldTokens read) {
    final held = _held;
    if (held?.owner == null) return true;
    return read.access != null &&
        read.refresh != null &&
        !_isAnothers(read, held);
  }

  /// Whether any part of [saved] is another player's than [mine]'s: a new name
  /// in another tab, perhaps still being written. Not when it is [mine] itself,
  /// parts of two players and all: no other tab has written since.
  static bool _isAnothers(HeldTokens saved, HeldTokens? mine) {
    final owner = mine?.owner;
    if (owner == null || saved == mine) return false;
    return [
      saved.access,
      saved.refresh,
    ].nonNulls.map(tokenOwner).nonNulls.any((other) => other != owner);
  }

  /// Whether another player than [mine]'s is saved now. What cannot be read is
  /// nobody's: it can always be cleared and written over.
  Future<bool> _anothersIsSaved(HeldTokens? mine) async {
    if (mine?.owner == null) return false;
    try {
      return _isAnothers(await saved, mine);
    } catch (e) {
      logger.w('TokenStorage: what is saved cannot be read: $e');
      return false;
    }
  }

  /// After a change to storage that left [owner]'s tokens there (null: none):
  /// if this tab's player changed meanwhile, it may have ended on top of that
  /// change, so what the tab holds is written again, until it is still the
  /// tab's player once written.
  Future<void> _putRight(String? owner) async {
    final held = _held;
    if (held == null || held.owner == owner) return;
    if (held.isWhole) {
      await _storage.write(key: _accessTokenKey, value: held.access);
      await _storage.write(key: _refreshTokenKey, value: held.refresh);
    } else {
      await _delete();
    }
    return _putRight(held.owner);
  }

  Future<void> _delete() => Future.wait([
    _storage.delete(key: _accessTokenKey),
    _storage.delete(key: _refreshTokenKey),
  ]);

  /// From here on this tab is the player of [saved], and signs as them.
  void follow(HeldTokens saved) {
    _version++;
    _held = saved;
  }

  /// Another tab changed the saved session: read it back.
  void _readBack() {
    if (_held == null && _reading != null) return;
    _version++;
    _reading = _read();
    unawaited(
      _reading!.then<void>(
        (_) {},
        onError: (Object e) =>
            logger.w('TokenStorage: reading another tab\'s change failed: $e'),
      ),
    );
  }

  /// Memory no longer says what storage holds: read it again when asked.
  void _forget() {
    _version++;
    _held = null;
    _reading = null;
  }

  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    logger.d('TokenStorage.saveTokens');
    final before = _held;
    final tokens = (access: accessToken, refresh: refreshToken);
    _version++;
    _held = tokens;
    if (before?.owner == null || before?.owner != tokens.owner) {
      return _write(accessToken, refreshToken);
    }
    unawaited(_writeRenewed(before, tokens));
  }

  /// Never fails. Storage is looked at before each write: that narrows the gap
  /// in which another tab's new name is written over, it does not close it.
  Future<void> _writeRenewed(HeldTokens? before, HeldTokens renewed) async {
    try {
      if (await _anothersIsSaved(before)) return;
      await _storage.write(key: _accessTokenKey, value: renewed.access);
      if (!await _anothersIsSaved(before)) {
        await _storage.write(key: _refreshTokenKey, value: renewed.refresh);
      }
      await _putRight(renewed.owner);
    } catch (e) {
      logger.w('TokenStorage: a renewed sign-in is not saved: $e');
    }
  }

  Future<void> _write(String accessToken, String refreshToken) async {
    try {
      await _storage.write(key: _accessTokenKey, value: accessToken);
    } catch (e, stack) {
      logger.e('Failed to save access token', error: e, stackTrace: stack);
      _forget();
      rethrow;
    }
    try {
      await _storage.write(key: _refreshTokenKey, value: refreshToken);
    } catch (e) {
      _forget();
      // Rollback the first write, but don't mask the original error
      try {
        await _storage.delete(key: _accessTokenKey);
      } catch (rollbackError) {
        logger.w('Rollback failed during saveTokens: $rollbackError');
      }
      rethrow;
    }
  }

  /// Lets go of this tab's player, saved too. Another player's saved session
  /// stays, and is not held until this tab is to [follow] it: what the old
  /// player's screen still sends is not signed as that one.
  Future<void> deleteTokens() async {
    final mine = _held;
    _version++;
    _held = (access: null, refresh: null);
    try {
      if (await _anothersIsSaved(mine)) return;
      await _delete();
      await _putRight(null);
    } catch (_) {
      _forget();
      rethrow;
    }
    logger.d('TokenStorage.deleteTokens completed');
  }

  /// Stops reading other tabs' changes (a test's storage, thrown away).
  Future<void> dispose() => _otherTab.cancel();
}

extension SameSignIn on TokenStorage {
  /// Whether this tab still holds the player of [refreshToken] (another tab
  /// may have renewed it too: both work). A new name's account may have taken
  /// its place while the server answered: what the server says of the old one
  /// is not about it.
  Future<bool> isStill(String refreshToken) async {
    final held = await this.refreshToken;
    if (held == null || held == refreshToken) return held != null;
    final owner = tokenOwner(held);
    return owner != null && owner == tokenOwner(refreshToken);
  }
}
