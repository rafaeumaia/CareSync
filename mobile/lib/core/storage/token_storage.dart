import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Par de tokens JWT da sessão.
class AuthTokens {
  const AuthTokens({required this.access, required this.refresh});

  final String access;
  final String refresh;

  @override
  String toString() => 'AuthTokens(***)'; // nunca expõe os tokens
}

/// Onde os tokens da sessão ficam guardados. Só armazenamento seguro do
/// aparelho: nunca SharedPreferences, código ou logs.
abstract interface class TokenStorage {
  Future<String?> readAccessToken();
  Future<String?> readRefreshToken();
  Future<void> saveTokens(AuthTokens tokens);
  Future<void> clear();
}

/// Keychain (iOS) / Keystore + EncryptedSharedPreferences (Android), via
/// `flutter_secure_storage`.
class SecureTokenStorage implements TokenStorage {
  SecureTokenStorage([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  static const _accessKey = 'caresync.access_token';
  static const _refreshKey = 'caresync.refresh_token';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readAccessToken() => _storage.read(key: _accessKey);

  @override
  Future<String?> readRefreshToken() => _storage.read(key: _refreshKey);

  @override
  Future<void> saveTokens(AuthTokens tokens) async {
    await _storage.write(key: _accessKey, value: tokens.access);
    await _storage.write(key: _refreshKey, value: tokens.refresh);
  }

  @override
  Future<void> clear() async {
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
  }
}

/// Em memória (testes e ambientes sem armazenamento seguro).
class InMemoryTokenStorage implements TokenStorage {
  InMemoryTokenStorage([AuthTokens? initial])
    : _access = initial?.access,
      _refresh = initial?.refresh;

  String? _access;
  String? _refresh;

  @override
  Future<String?> readAccessToken() async => _access;

  @override
  Future<String?> readRefreshToken() async => _refresh;

  @override
  Future<void> saveTokens(AuthTokens tokens) async {
    _access = tokens.access;
    _refresh = tokens.refresh;
  }

  @override
  Future<void> clear() async {
    _access = null;
    _refresh = null;
  }
}
