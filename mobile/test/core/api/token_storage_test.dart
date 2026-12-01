import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/storage/token_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (name, create) in <(String, TokenStorage Function())>[
    ('Em memória', InMemoryTokenStorage.new),
    (
      'Seguro (flutter_secure_storage)',
      () {
        FlutterSecureStorage.setMockInitialValues({});
        return SecureTokenStorage();
      },
    ),
  ]) {
    group(name, () {
      test('1-2 salva e lê os tokens', () async {
        final storage = create();
        expect(await storage.readAccessToken(), isNull);
        expect(await storage.readRefreshToken(), isNull);

        await storage.saveTokens(const AuthTokens(access: 'a1', refresh: 'r1'));
        expect(await storage.readAccessToken(), 'a1');
        expect(await storage.readRefreshToken(), 'r1');
      });

      test('3 substitui os tokens', () async {
        final storage = create();
        await storage.saveTokens(const AuthTokens(access: 'a1', refresh: 'r1'));
        await storage.saveTokens(const AuthTokens(access: 'a2', refresh: 'r2'));
        expect(await storage.readAccessToken(), 'a2');
        expect(await storage.readRefreshToken(), 'r2');
      });

      test('4 limpa os tokens', () async {
        final storage = create();
        await storage.saveTokens(const AuthTokens(access: 'a1', refresh: 'r1'));
        await storage.clear();
        expect(await storage.readAccessToken(), isNull);
        expect(await storage.readRefreshToken(), isNull);
      });
    });
  }

  test('AuthTokens nunca expõe os tokens em texto', () {
    expect(
      const AuthTokens(access: 'segredo-a', refresh: 'segredo-r').toString(),
      isNot(contains('segredo')),
    );
  });
}
