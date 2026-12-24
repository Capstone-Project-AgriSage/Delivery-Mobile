// core copied from Farmer-Mobile@3eb1305
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// What the app keeps between launches: the access token, when it expires, and the token that renews it.
class StoredSession {
  const StoredSession({required this.accessToken, required this.expiresAt, this.refreshToken});
  final String accessToken;
  final DateTime expiresAt; // UTC

  /// Null for a session saved by a version of the app that did not renew it.
  final String? refreshToken;
}

abstract interface class TokenStore {
  Future<StoredSession?> read();
  Future<void> write(StoredSession session);
  Future<void> clear();
}

/// Android Keystore backed storage. The token never goes to shared preferences, logs or the screen.
class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  static const _tokenKey = 'agrisage.access_token';
  static const _expiresKey = 'agrisage.access_token_expires_at';
  static const _refreshKey = 'agrisage.refresh_token';

  final FlutterSecureStorage _storage;

  @override
  Future<StoredSession?> read() async {
    try {
      final token = await _storage.read(key: _tokenKey);
      final expires = await _storage.read(key: _expiresKey);
      if (token == null || token.isEmpty || expires == null) return null;
      final expiresAt = DateTime.tryParse(expires);
      if (expiresAt == null) return null;
      final refresh = await _storage.read(key: _refreshKey);
      return StoredSession(accessToken: token, expiresAt: expiresAt.toUtc(), refreshToken: refresh);
    } catch (_) {
      // A corrupt keystore entry must not stop the app from starting; the user simply signs in again.
      return null;
    }
  }

  @override
  Future<void> write(StoredSession session) async {
    await _storage.write(key: _tokenKey, value: session.accessToken);
    await _storage.write(key: _expiresKey, value: session.expiresAt.toUtc().toIso8601String());
    // A null value deletes the entry.
    await _storage.write(key: _refreshKey, value: session.refreshToken);
  }

  @override
  Future<void> clear() async {
    try {
      await _storage.delete(key: _tokenKey);
      await _storage.delete(key: _expiresKey);
      await _storage.delete(key: _refreshKey);
    } catch (_) {
      // Nothing more to do: the in-memory session is already gone.
    }
  }
}
