import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_client.dart';
import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/storage/token_storage.dart';

import '../../helpers/fake_http.dart';

/// Cliente com tokens em memória e um adaptador falso.
({
  ApiClient client,
  FakeHttpAdapter http,
  InMemoryTokenStorage storage,
  List<int> expirations,
})
_client({
  AuthTokens? tokens = const AuthTokens(
    access: 'access-1',
    refresh: 'refresh-1',
  ),
  required Future<ResponseBody> Function(RequestOptions) handler,
}) {
  final storage = InMemoryTokenStorage(tokens);
  final http = FakeHttpAdapter(handler);
  final expirations = <int>[];
  final client = ApiClient(
    tokenStorage: storage,
    onSessionExpired: () => expirations.add(1),
    baseUrl: 'https://api.test/api/v1/',
    adapter: http,
  );
  return (
    client: client,
    http: http,
    storage: storage,
    expirations: expirations,
  );
}

String? _bearer(RequestOptions r) => r.headers['Authorization'] as String?;

/// Servidor falso: `auth/me/` aceita só [validAccess]; `auth/refresh/`
/// troca `refresh-1` por `access-2`/`refresh-2`.
Future<ResponseBody> Function(RequestOptions) _server({
  String validAccess = 'access-2',
  FutureOr<ResponseBody> Function(RequestOptions)? refresh,
}) => (request) async {
  if (request.path == 'auth/refresh/') {
    if (refresh != null) return refresh(request);
    final data = request.data as Map;
    return data['refresh'] == 'refresh-1'
        ? jsonResponse(200, {'access': 'access-2', 'refresh': 'refresh-2'})
        : jsonResponse(401, {
            'detail': 'Token inválido.',
            'code': 'token_not_valid',
          });
  }
  return _bearer(request) == 'Bearer $validAccess'
      ? jsonResponse(200, {'ok': request.path})
      : jsonResponse(401, {
          'detail': 'Token expirado.',
          'code': 'token_not_valid',
        });
};

void main() {
  group('Authorization', () {
    test('17 requisição autenticada recebe o Bearer token', () async {
      final c = _client(handler: (_) async => jsonResponse(200, {}));
      await c.client.get('auth/me/');
      expect(_bearer(c.http.requests.single), 'Bearer access-1');
      expect(
        c.http.requests.single.uri.toString(),
        'https://api.test/api/v1/auth/me/',
      );
      expect(c.http.requests.single.headers['Accept'], 'application/json');
    });

    test(
      '18 requisições públicas não levam token nem disparam refresh',
      () async {
        final c = _client(
          handler: (_) async =>
              jsonResponse(401, {'detail': 'E-mail ou senha inválidos.'}),
        );
        await expectLater(
          c.client.post(
            'auth/login/',
            data: {'email': 'a@b.com'},
            public: true,
          ),
          throwsA(
            isA<UnauthorizedException>().having(
              (e) => e.message,
              'message',
              'E-mail ou senha inválidos.',
            ),
          ),
        );
        expect(_bearer(c.http.requests.single), isNull);
        expect(c.http.to('auth/refresh/'), isEmpty);
        expect(c.expirations, isEmpty);
        expect(await c.storage.readAccessToken(), 'access-1'); // sessão intacta
      },
    );

    test('sem token salvo, a requisição sai sem Authorization', () async {
      final c = _client(
        tokens: null,
        handler: (_) async => jsonResponse(200, {}),
      );
      await c.client.get('care-recipients/');
      expect(_bearer(c.http.requests.single), isNull);
    });
  });

  group('Refresh automático', () {
    test(
      '19-22 401 → refresh → salva tokens (rotação) → repete a original',
      () async {
        final c = _client(handler: _server());

        final body = await c.client.get('auth/me/');

        expect(body, {'ok': 'auth/me/'});
        final refreshes = c.http.to('auth/refresh/');
        expect(refreshes, hasLength(1));
        expect(refreshes.single.data, {'refresh': 'refresh-1'});
        expect(_bearer(refreshes.single), isNull);
        expect(await c.storage.readAccessToken(), 'access-2');
        expect(await c.storage.readRefreshToken(), 'refresh-2'); // rotacionado
        expect(c.http.authorizationsTo('auth/me/'), [
          'Bearer access-1',
          'Bearer access-2',
        ]);
        expect(c.expirations, isEmpty);
      },
    );

    test('sem refresh novo na resposta, mantém o refresh atual', () async {
      final c = _client(
        handler: _server(
          refresh: (_) => jsonResponse(200, {'access': 'access-2'}),
        ),
      );
      await c.client.get('auth/me/');
      expect(await c.storage.readRefreshToken(), 'refresh-1');
    });

    test('23 repete no máximo uma vez (401 de novo após o refresh)', () async {
      final c = _client(handler: _server(validAccess: 'nunca'));
      await expectLater(
        c.client.get('auth/me/'),
        throwsA(isA<UnauthorizedException>()),
      );
      expect(c.http.to('auth/me/'), hasLength(2));
      expect(c.http.to('auth/refresh/'), hasLength(1));
    });

    test('24 refresh recusado encerra a sessão', () async {
      final c = _client(
        handler: _server(
          refresh: (_) => jsonResponse(401, {'detail': 'Token na blacklist.'}),
        ),
      );
      await expectLater(
        c.client.get('auth/me/'),
        throwsA(isA<SessionExpiredException>()),
      );
      expect(await c.storage.readAccessToken(), isNull);
      expect(await c.storage.readRefreshToken(), isNull);
      expect(c.expirations, hasLength(1));
    });

    test(
      '25 sem refresh token encerra a sessão sem chamar o servidor',
      () async {
        final onlyAccess = _OnlyAccessStorage('access-1');
        final expirations = <int>[];
        final http = FakeHttpAdapter(_server());
        final client = ApiClient(
          tokenStorage: onlyAccess,
          onSessionExpired: () => expirations.add(1),
          baseUrl: 'https://api.test/api/v1/',
          adapter: http,
        );
        await expectLater(
          client.get('auth/me/'),
          throwsA(isA<SessionExpiredException>()),
        );
        expect(http.to('auth/refresh/'), isEmpty);
        expect(expirations, hasLength(1));
        expect(onlyAccess.cleared, isTrue);
      },
    );

    test('sem conexão no refresh: mantém a sessão e falha como rede', () async {
      final c = _client(handler: _server(refresh: offline));
      await expectLater(
        c.client.get('auth/me/'),
        throwsA(isA<NetworkException>()),
      );
      expect(await c.storage.readRefreshToken(), 'refresh-1');
      expect(c.expirations, isEmpty);
    });
  });

  group('Concorrência', () {
    test('26-27 vários 401 simultâneos: um único refresh, todos repetem com o token novo', () async {
      final gate = Completer<void>();
      final c = _client(
        handler: _server(
          refresh: (r) async {
            await gate.future; // segura o refresh até todos receberem 401
            return jsonResponse(200, {
              'access': 'access-2',
              'refresh': 'refresh-2',
            });
          },
        ),
      );

      final calls = [
        for (final path in [
          'dashboard/',
          'consultas/',
          'medicamentos/',
          'indicadores/',
          'alimentacao/',
        ])
          c.client.get(path),
      ];
      await Future<void>.delayed(const Duration(milliseconds: 20));
      gate.complete();
      final results = await Future.wait(calls);

      expect(c.http.to('auth/refresh/'), hasLength(1));
      expect(results, hasLength(5));
      final retried = [
        for (final sent in c.http.sentAuthorizations)
          if (sent.path != 'auth/refresh/' &&
              sent.authorization == 'Bearer access-2')
            sent.path,
      ];
      expect(retried.toSet(), {
        'dashboard/',
        'consultas/',
        'medicamentos/',
        'indicadores/',
        'alimentacao/',
      });
    });

    test(
      '401 que chega depois do refresh concluído só repete, sem novo refresh',
      () async {
        // A requisição "lenta" sai com access-1, mas o 401 dela só chega
        // depois que a "rápida" já renovou a sessão.
        final refreshed = Completer<void>();
        final base = _server();
        final c = _client(
          handler: (request) async {
            if (request.path == 'lenta/' &&
                _bearer(request) == 'Bearer access-1') {
              await refreshed.future;
              return jsonResponse(401, {'detail': 'Token expirado.'});
            }
            final response = await base(request);
            if (request.path == 'auth/refresh/') {
              scheduleMicrotask(refreshed.complete);
            }
            return response;
          },
        );

        final slow = c.client.get('lenta/');
        await c.client.get('rapida/');
        expect(await slow, {'ok': 'lenta/'});
        expect(c.http.to('auth/refresh/'), hasLength(1));
        expect(c.http.authorizationsTo('lenta/'), [
          'Bearer access-1',
          'Bearer access-2',
        ]);
      },
    );

    test('28 falha do único refresh encerra todas as requisições', () async {
      final gate = Completer<void>();
      final c = _client(
        handler: _server(
          refresh: (r) async {
            await gate.future;
            return jsonResponse(401, {'detail': 'Token inválido.'});
          },
        ),
      );
      final calls = [for (var i = 0; i < 4; i++) c.client.get('item/$i/')];
      final outcomes = [
        for (final call in calls)
          call.then<Object?>((v) => v, onError: (Object e) => e),
      ];
      await Future<void>.delayed(const Duration(milliseconds: 20));
      gate.complete();

      final results = await Future.wait(outcomes);
      expect(results, everyElement(isA<SessionExpiredException>()));
      expect(c.http.to('auth/refresh/'), hasLength(1));
      expect(c.expirations, hasLength(1));
      expect(await c.storage.readAccessToken(), isNull);
    });

    test('logout durante o refresh: os tokens novos não são gravados '
        '(a sessão encerrada não volta)', () async {
      final gate = Completer<void>();
      final c = _client(
        handler: _server(
          refresh: (r) async {
            await gate.future;
            return jsonResponse(200, {
              'access': 'access-2',
              'refresh': 'refresh-2',
            });
          },
        ),
      );
      final call = c.client
          .get('dashboard/')
          .then<Object?>((v) => v, onError: (Object e) => e);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await c.storage.clear(); // logout local enquanto o refresh voava
      gate.complete();

      expect(await call, isA<SessionExpiredException>());
      expect(await c.storage.readAccessToken(), isNull);
      expect(await c.storage.readRefreshToken(), isNull);
      expect(c.expirations, isEmpty); // nada a avisar: a sessão já acabou
      expect(c.http.to('dashboard/'), hasLength(1)); // sem repetir
    });

    test('outra conta entrou durante um refresh recusado: a sessão nova '
        'não é apagada nem encerrada', () async {
      final gate = Completer<void>();
      final c = _client(
        handler: _server(
          refresh: (r) async {
            await gate.future;
            return jsonResponse(401, {'detail': 'Token inválido.'});
          },
        ),
      );
      final call = c.client
          .get('dashboard/')
          .then<Object?>((v) => v, onError: (Object e) => e);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      // Logout de A e login de B enquanto o refresh de A voava.
      await c.storage.saveTokens(
        const AuthTokens(access: 'access-b', refresh: 'refresh-b'),
      );
      gate.complete();

      expect(await call, isA<SessionExpiredException>());
      expect(await c.storage.readAccessToken(), 'access-b');
      expect(await c.storage.readRefreshToken(), 'refresh-b');
      expect(c.expirations, isEmpty);
    });
  });

  group('Tradução de erros', () {
    Future<Object> errorFor(
      Future<ResponseBody> Function(RequestOptions) handler,
    ) async {
      final c = _client(handler: handler);
      try {
        await c.client.get('qualquer/');
      } on ApiException catch (e) {
        return e;
      }
      fail('deveria falhar');
    }

    test('sem conexão e timeout', () async {
      expect(await errorFor(offline), isA<NetworkException>());
      expect(
        await errorFor(
          (r) => throw DioException(
            requestOptions: r,
            type: DioExceptionType.receiveTimeout,
          ),
        ),
        isA<TimeoutApiException>(),
      );
    });

    test('400 preserva os erros por campo', () async {
      final error = await errorFor(
        (_) async => jsonResponse(400, {
          'email': ['Este e-mail já está cadastrado.'],
          'password': [
            'Esta senha é muito comum.',
            'Esta senha é inteiramente numérica.',
          ],
          'non_field_errors': ['Erro geral.'],
        }),
      ) as ValidationException;
      expect(error.firstFor('email'), 'Este e-mail já está cadastrado.');
      expect(error.fieldErrors['password'], hasLength(2));
      expect(error.nonFieldErrors, ['Erro geral.']);
      expect(error.message, 'Verifique os dados informados.');
    });

    test('400 com erro aninhado num campo', () async {
      final error = await errorFor(
        (_) async =>
            jsonResponse(400, {'from': 'A data inicial é posterior à final.'}),
      ) as ValidationException;
      expect(error.firstFor('from'), 'A data inicial é posterior à final.');
    });

    test('401, 403, 404, 409, 429, 5xx e desconhecido', () async {
      // 401 sem refresh possível (o refresh também é recusado).
      final c = _client(
        tokens: null,
        handler: (_) async => jsonResponse(401, {'detail': 'x'}),
      );
      await expectLater(
        c.client.get('a/'),
        throwsA(isA<SessionExpiredException>()),
      );

      expect(
        await errorFor(
          (_) async =>
              jsonResponse(403, {'detail': 'Somente quem gerencia pode.'}),
        ),
        isA<ForbiddenException>().having(
          (e) => e.message,
          'm',
          'Somente quem gerencia pode.',
        ),
      );
      expect(
        await errorFor(
          (_) async => jsonResponse(404, {'detail': 'Not found.'}),
        ),
        isA<NotFoundException>(),
      );
      expect(
        await errorFor(
          (_) async => jsonResponse(409, {
            'detail': 'Pessoa cuidada arquivada não pode ser alterada.',
          }),
        ),
        isA<ConflictException>().having(
          (e) => e.message,
          'm',
          'Pessoa cuidada arquivada não pode ser alterada.',
        ),
      );
      expect(
        await errorFor((_) async => jsonResponse(429, {})),
        isA<ThrottledException>(),
      );
      expect(
        await errorFor((_) async => jsonResponse(500, 'Traceback...')),
        isA<ServerException>(),
      );
      expect(
        await errorFor((_) async => jsonResponse(418, {})),
        isA<UnknownApiException>(),
      );
    });

    test('mensagens para o usuário não têm texto técnico', () {
      for (final e in <ApiException>[
        const NetworkException(),
        const TimeoutApiException(),
        const ServerException(),
        const UnknownApiException(),
        const SessionExpiredException(),
      ]) {
        expect(
          e.message,
          isNot(
            matches(
              RegExp('Dio|Exception|Traceback|stack', caseSensitive: false),
            ),
          ),
        );
      }
    });
  });

  test('logs de debug não expõem tokens, senha nem Authorization', () async {
    final logs = <String>[];
    final original = debugPrint;
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
    addTearDown(() => debugPrint = original);

    final base = _server();
    final c = _client(
      handler: (r) async => r.path == 'auth/login/'
          ? jsonResponse(200, {'access': 'access-1', 'refresh': 'refresh-1'})
          : base(r),
    );
    await c.client.post(
      'auth/login/',
      data: {'email': 'ana@x.com', 'password': 'Senha#Secreta1'},
      public: true,
    );
    await c.client.get('auth/me/'); // com refresh no meio

    final text = logs.join('\n');
    expect(text, contains('[api]'));
    for (final secret in [
      'access-1',
      'access-2',
      'refresh-1',
      'refresh-2',
      'Senha#Secreta1',
      'Bearer',
      'Authorization',
      'ana@x.com',
    ]) {
      expect(text, isNot(contains(secret)), reason: secret);
    }
  });

  group('getBytes (download de arquivos)', () {
    final pdf = Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2d, 1, 2, 3]);
    ResponseBody pdfResponse() => ResponseBody.fromBytes(
      pdf,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/pdf'],
      },
    );

    test('devolve os bytes, com Bearer e Accept do tipo pedido', () async {
      final c = _client(handler: (_) async => pdfResponse());
      final bytes = await c.client.getBytes(
        'files/1/download/',
        accept: 'application/pdf',
      );
      expect(bytes, pdf);
      final request = c.http.requests.single;
      expect(request.method, 'GET');
      expect(_bearer(request), 'Bearer access-1');
      expect(request.headers['Accept'], 'application/pdf, application/json');
      expect(request.responseType, ResponseType.bytes);
    });

    test('401: refresh automático e repete com o token novo', () async {
      final c = _client(
        handler: (r) async {
          if (r.path == 'auth/refresh/') {
            return jsonResponse(200, {
              'access': 'access-2',
              'refresh': 'refresh-2',
            });
          }
          return _bearer(r) == 'Bearer access-2'
              ? pdfResponse()
              : jsonResponse(401, {'code': 'token_not_valid'});
        },
      );
      expect(await c.client.getBytes('files/1/download/'), pdf);
      expect(c.http.authorizationsTo('files/1/download/'), [
        'Bearer access-1',
        'Bearer access-2',
      ]);
    });

    test('erros em JSON viram ApiException (404, 409, 400, 5xx)', () async {
      for (final (status, body, matcher) in [
        (404, {'detail': 'Não encontrado.'}, isA<NotFoundException>()),
        (
          409,
          {'detail': 'Pessoa cuidada arquivada.'},
          isA<ConflictException>().having(
            (e) => e.message,
            'message',
            'Pessoa cuidada arquivada.',
          ),
        ),
        (
          400,
          {
            'to': ['Inválido.'],
          },
          isA<ValidationException>().having((e) => e.fieldErrors['to'], 'to', [
            'Inválido.',
          ]),
        ),
        (500, {'detail': 'x'}, isA<ServerException>()),
      ]) {
        final c = _client(handler: (_) async => jsonResponse(status, body));
        await expectLater(
          c.client.getBytes('files/1/download/'),
          throwsA(matcher),
          reason: '$status',
        );
      }
    });

    test('sem conexão e timeout', () async {
      final offlineClient = _client(handler: offline);
      await expectLater(
        offlineClient.client.getBytes('x/'),
        throwsA(isA<NetworkException>()),
      );
      final slow = _client(
        handler: (r) => throw DioException(
          requestOptions: r,
          type: DioExceptionType.receiveTimeout,
        ),
      );
      await expectLater(
        slow.client.getBytes('x/'),
        throwsA(isA<TimeoutApiException>()),
      );
    });
  });
}

/// Armazenamento com access e sem refresh.
class _OnlyAccessStorage implements TokenStorage {
  _OnlyAccessStorage(this._access);

  String? _access;
  var cleared = false;

  @override
  Future<String?> readAccessToken() async => _access;

  @override
  Future<String?> readRefreshToken() async => null;

  @override
  Future<void> saveTokens(AuthTokens tokens) async => _access = tokens.access;

  @override
  Future<void> clear() async {
    _access = null;
    cleared = true;
  }
}
