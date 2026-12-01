import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_client.dart';
import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/storage/token_storage.dart';
import 'package:caresync/features/auth/data/auth_api.dart';
import 'package:caresync/features/auth/data/auth_repository.dart';
import 'package:caresync/features/auth/data/legal_documents_repository.dart';
import 'package:caresync/features/auth/domain/documento_legal.dart';
import 'package:caresync/features/auth/domain/signup.dart';

import '../../../helpers/fake_http.dart';

const _me = {
  'id': '3f1c2b8e-1d8a-4a55-9c4e-2b7d9f0a1c23',
  'email': 'ana@example.com',
  'full_name': 'Ana Lima',
  'phone': '11987654321',
  'user_type': 'responsavel',
  'terms_version': '1.0',
  'terms_accepted_at': '2026-12-01T10:00:00-03:00',
  'created_at': '2026-12-01T10:00:00-03:00',
  'updated_at': '2026-12-01T10:00:00-03:00',
};

typedef _Setup = ({
  ApiAuthRepository repository,
  FakeHttpAdapter http,
  InMemoryTokenStorage storage,
  AuthApi api,
});

_Setup _setup(
  Future<ResponseBody> Function(RequestOptions) handler, {
  AuthTokens? tokens,
}) {
  final storage = InMemoryTokenStorage(tokens);
  final http = FakeHttpAdapter(handler);
  final api = AuthApi(
    ApiClient(
      tokenStorage: storage,
      onSessionExpired: () {},
      baseUrl: 'https://api.test/api/v1/',
      adapter: http,
    ),
  );
  return (
    repository: ApiAuthRepository(api: api, storage: storage),
    http: http,
    storage: storage,
    api: api,
  );
}

/// Login e /me/ que funcionam com `access-1`.
Future<ResponseBody> _happy(RequestOptions r) async => switch (r.path) {
  'auth/login/' => jsonResponse(200, {
    'access': 'access-1',
    'refresh': 'refresh-1',
  }),
  'auth/me/' =>
    r.headers['Authorization'] == 'Bearer access-1'
        ? jsonResponse(200, _me)
        : jsonResponse(401, {'detail': 'Token inválido.'}),
  _ => jsonResponse(404),
};

const _signup = SignupRequest(
  tipo: TipoUsuario.responsavel,
  name: 'Ana Lima',
  email: 'ana@example.com',
  phone: '11987654321',
  password: 'Cuidado!Seguro2026',
);

void main() {
  group('Login', () {
    test(
      '5-7 envia e-mail e senha, salva os tokens e devolve a conta',
      () async {
        final s = _setup(_happy);

        final user = await s.repository.login(
          email: '  ana@example.com ',
          password: 'Cuidado!Seguro2026',
        );

        final login = s.http.to('auth/login/').single;
        expect(login.method, 'POST');
        expect(login.data, {
          'email': 'ana@example.com',
          'password': 'Cuidado!Seguro2026',
        });
        expect(login.headers['Authorization'], isNull);
        expect(await s.storage.readAccessToken(), 'access-1');
        expect(await s.storage.readRefreshToken(), 'refresh-1');
        expect(user.id, _me['id']);
        expect(user.name, 'Ana Lima');
        expect(user.email, 'ana@example.com');
        expect(user.phone, '11987654321');
        expect(user.tipo, TipoUsuario.responsavel);
        expect(user.notificationCount, 0);
      },
    );

    test('8 credenciais inválidas: mensagem da API e nada salvo', () async {
      final s = _setup(
        (_) async => jsonResponse(401, {
          'detail': 'E-mail ou senha inválidos.',
          'code': 'no_active_account',
        }),
      );
      await expectLater(
        s.repository.login(email: 'ana@example.com', password: 'errada'),
        throwsA(
          isA<UnauthorizedException>().having(
            (e) => e.message,
            'message',
            'E-mail ou senha inválidos.',
          ),
        ),
      );
      expect(await s.storage.readAccessToken(), isNull);
      expect(s.http.to('auth/refresh/'), isEmpty);
    });

    test('9 erro de validação', () async {
      final s = _setup(
        (_) async => jsonResponse(400, {
          'email': ['Insira um endereço de email válido.'],
        }),
      );
      await expectLater(
        s.repository.login(email: 'x', password: 'y'),
        throwsA(isA<ValidationException>()),
      );
    });

    test('10 sem rede', () async {
      final s = _setup(offline);
      await expectLater(
        s.repository.login(email: 'ana@example.com', password: 'x'),
        throwsA(isA<NetworkException>()),
      );
    });

    test('muitas tentativas (429)', () async {
      final s = _setup((_) async => jsonResponse(429, {}));
      await expectLater(
        s.repository.login(email: 'ana@example.com', password: 'x'),
        throwsA(isA<ThrottledException>()),
      );
    });

    test(
      'se /me/ falhar depois do login, os tokens não ficam salvos',
      () async {
        final s = _setup(
          (r) async => r.path == 'auth/login/'
              ? jsonResponse(200, {'access': 'a', 'refresh': 'r'})
              : jsonResponse(500),
        );
        await expectLater(
          s.repository.login(email: 'ana@example.com', password: 'x'),
          throwsA(isA<ServerException>()),
        );
        expect(await s.storage.readAccessToken(), isNull);
        expect(await s.storage.readRefreshToken(), isNull);
      },
    );
  });

  group('Cadastro', () {
    Future<ResponseBody> withTerms(
      RequestOptions r,
      FutureOr<ResponseBody> Function() register,
    ) async => switch (r.path) {
      'legal/termos/' => jsonResponse(200, {
        'kind': 'termos',
        'version': '2.1',
        'content': 'Termos.',
        'published_at': '2026-11-01T00:00:00Z',
      }),
      'auth/register/' => await register(),
      _ => jsonResponse(404),
    };

    test(
      '12-13 envia o payload do backend com a versão vigente dos termos',
      () async {
        final s = _setup((r) => withTerms(r, () => jsonResponse(201, _me)));

        await s.repository.signUp(_signup);

        final register = s.http.to('auth/register/').single;
        expect(register.data, {
          'full_name': 'Ana Lima',
          'email': 'ana@example.com',
          'phone': '11987654321',
          'user_type': 'responsavel',
          'password': 'Cuidado!Seguro2026',
          'accepted_terms': true,
          'terms_version': '2.1',
        });
        expect(register.headers['Authorization'], isNull);
        // O cadastro não autentica (o app segue para o login).
        expect(await s.storage.readAccessToken(), isNull);
      },
    );

    test('14 e-mail já cadastrado', () async {
      final s = _setup(
        (r) => withTerms(
          r,
          () => jsonResponse(400, {
            'email': ['Este e-mail já está cadastrado.'],
          }),
        ),
      );
      await expectLater(
        s.repository.signUp(_signup),
        throwsA(
          isA<SignupFailure>().having(
            (f) => f.reason,
            'reason',
            SignupFailureReason.emailAlreadyRegistered,
          ),
        ),
      );
    });

    test('15 erros de campo vão para os campos do formulário', () async {
      final s = _setup(
        (r) => withTerms(
          r,
          () => jsonResponse(400, {
            'password': ['Esta senha é muito comum.'],
            'phone': ['Informe o telefone com DDD.'],
            'full_name': ['Este campo não pode ser em branco.'],
            'outro': ['ignorado'],
          }),
        ),
      );
      try {
        await s.repository.signUp(_signup);
        fail('deveria falhar');
      } on SignupFailure catch (failure) {
        expect(failure.reason, SignupFailureReason.validation);
        expect(failure.fieldErrors, {
          'password': 'Esta senha é muito comum.',
          'phone': 'Informe o telefone com DDD.',
          'name': 'Este campo não pode ser em branco.',
        });
      }
    });

    test('16 termos: sem versão publicada ou versão desatualizada', () async {
      final noTerms = _setup((_) async => jsonResponse(404));
      await expectLater(
        noTerms.repository.signUp(_signup),
        throwsA(
          isA<SignupFailure>().having(
            (f) => f.reason,
            'reason',
            SignupFailureReason.termsUnavailable,
          ),
        ),
      );
      expect(noTerms.http.to('auth/register/'), isEmpty);

      final outdated = _setup(
        (r) => withTerms(
          r,
          () => jsonResponse(400, {
            'terms_version': ['Os termos de uso foram atualizados.'],
          }),
        ),
      );
      await expectLater(
        outdated.repository.signUp(_signup),
        throwsA(
          isA<SignupFailure>().having(
            (f) => f.reason,
            'reason',
            SignupFailureReason.termsUnavailable,
          ),
        ),
      );
    });

    test('sem rede', () async {
      final s = _setup(offline);
      await expectLater(
        s.repository.signUp(_signup),
        throwsA(
          isA<SignupFailure>().having(
            (f) => f.reason,
            'reason',
            SignupFailureReason.network,
          ),
        ),
      );
    });
  });

  group('Restaurar sessão', () {
    test('29 sem tokens: nenhuma chamada e sem sessão', () async {
      final s = _setup(_happy);
      expect(await s.repository.restoreSession(), isNull);
      expect(s.http.requests, isEmpty);
    });

    test('30/33 tokens válidos: devolve a conta do /me/', () async {
      final s = _setup(
        _happy,
        tokens: const AuthTokens(access: 'access-1', refresh: 'refresh-1'),
      );
      final user = await s.repository.restoreSession();
      expect(user!.email, 'ana@example.com');
      expect(user.name, 'Ana Lima');
    });

    test('31 access expirado e refresh válido: renova e restaura', () async {
      final s = _setup(
        (r) async => switch (r.path) {
          'auth/refresh/' => jsonResponse(200, {
            'access': 'access-1',
            'refresh': 'refresh-2',
          }),
          _ => _happy(r),
        },
        tokens: const AuthTokens(access: 'expirado', refresh: 'refresh-1'),
      );
      final user = await s.repository.restoreSession();
      expect(user!.name, 'Ana Lima');
      expect(await s.storage.readRefreshToken(), 'refresh-2');
    });

    test('32 refresh inválido: limpa a sessão', () async {
      final s = _setup(
        (r) async => r.path == 'auth/refresh/'
            ? jsonResponse(401, {'detail': 'Token inválido.'})
            : jsonResponse(401, {'detail': 'Token expirado.'}),
        tokens: const AuthTokens(access: 'expirado', refresh: 'na-blacklist'),
      );
      expect(await s.repository.restoreSession(), isNull);
      expect(await s.storage.readAccessToken(), isNull);
      expect(await s.storage.readRefreshToken(), isNull);
    });

    test('sem rede: mantém os tokens e avisa a falha', () async {
      final s = _setup(
        offline,
        tokens: const AuthTokens(access: 'access-1', refresh: 'refresh-1'),
      );
      await expectLater(
        s.repository.restoreSession(),
        throwsA(isA<NetworkException>()),
      );
      expect(await s.storage.readRefreshToken(), 'refresh-1');
    });
  });

  group('Logout', () {
    test('38-39 envia o refresh e apaga os tokens', () async {
      final s = _setup(
        (_) async => jsonResponse(204),
        tokens: const AuthTokens(access: 'access-1', refresh: 'refresh-1'),
      );
      await s.repository.logout();
      final logout = s.http.to('auth/logout/').single;
      expect(logout.method, 'POST');
      expect(logout.data, {'refresh': 'refresh-1'});
      expect(logout.headers['Authorization'], 'Bearer access-1');
      expect(await s.storage.readAccessToken(), isNull);
      expect(await s.storage.readRefreshToken(), isNull);
    });

    test('41 sem rede ainda limpa a sessão local', () async {
      final s = _setup(
        offline,
        tokens: const AuthTokens(access: 'access-1', refresh: 'refresh-1'),
      );
      await s.repository.logout();
      expect(await s.storage.readAccessToken(), isNull);
      expect(await s.storage.readRefreshToken(), isNull);
    });

    test('access expirado: encerra também o refresh rotacionado', () async {
      // O access expirou; o interceptor renova (refresh-1 → refresh-2) e
      // repete o logout ainda com refresh-1, já na blacklist (400). O
      // repositório então encerra o refresh-2.
      final s = _setup((r) async {
        if (r.path == 'auth/refresh/') {
          return jsonResponse(200, {
            'access': 'access-2',
            'refresh': 'refresh-2',
          });
        }
        if (r.headers['Authorization'] != 'Bearer access-2') {
          return jsonResponse(401, {'detail': 'Token expirado.'});
        }
        final refresh = (r.data as Map)['refresh'];
        return refresh == 'refresh-2'
            ? jsonResponse(204)
            : jsonResponse(400, {'detail': 'Token inválido ou já encerrado.'});
      }, tokens: const AuthTokens(access: 'expirado', refresh: 'refresh-1'));
      await s.repository.logout();
      expect(
        [for (final r in s.http.to('auth/logout/')) (r.data as Map)['refresh']],
        ['refresh-1', 'refresh-1', 'refresh-2'],
      );
      expect(await s.storage.readRefreshToken(), isNull);
    });

    test('sem sessão salva: nada é chamado', () async {
      final s = _setup((_) async => jsonResponse(204));
      await s.repository.logout();
      expect(s.http.requests, isEmpty);
    });
  });

  group('Textos legais', () {
    test(
      'busca o texto vigente; sem versão publicada, mostra o aviso',
      () async {
        final ok = _setup(
          (_) async => jsonResponse(200, {
            'kind': 'privacidade',
            'version': '1.0',
            'content': 'Política de privacidade completa.',
            'published_at': '2026-11-01T00:00:00Z',
          }),
        );
        expect(
          await ApiLegalDocumentsRepository(ok.api)
              .fetch(DocumentoLegal.politicaDePrivacidade),
          'Política de privacidade completa.',
        );
        expect(ok.http.requests.single.path, 'legal/privacidade/');

        final missing = _setup((_) async => jsonResponse(404));
        expect(
          await ApiLegalDocumentsRepository(missing.api)
              .fetch(DocumentoLegal.termosDeUso),
          contains('ainda não foi publicado'),
        );
      },
    );
  });
}
