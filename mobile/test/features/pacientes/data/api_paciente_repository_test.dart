import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_client.dart';
import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/storage/token_storage.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/domain/paciente.dart';

import '../../../helpers/fake_http.dart';

const _mariaId = '3f1c2b8e-1d8a-4a55-9c4e-2b7d9f0a1c23';
const _joseId = '9a8b7c6d-5e4f-4a3b-8c2d-1e0f9a8b7c6d';

Map<String, dynamic> _recipient({
  String id = _mariaId,
  String name = 'Maria da Silva Santos',
  String? birthDate = '1947-03-15',
  String? archivedAt,
  bool canManage = true,
}) => {
  'id': id,
  'full_name': name,
  'birth_date': birthDate,
  'address': 'Rua das Flores, 123 - Centro',
  'conditions': ['Hipertensão', 'Diabetes tipo 2'],
  'medical_notes': 'Alergia a dipirona.',
  'daily_water_goal_ml': 2500,
  'timezone': 'America/Sao_Paulo',
  'is_archived': archivedAt != null,
  'archived_at': archivedAt,
  'my_role': 'familiar',
  'can_manage': canManage,
  'created_at': '2026-11-01T10:00:00-03:00',
  'updated_at': '2026-11-01T10:00:00-03:00',
};

Map<String, dynamic> _contact({
  int id = 7,
  String name = 'João Silva',
  String relationship = 'Filho',
  String phone = '11987654321',
  int position = 0,
}) => {
  'id': id,
  'name': name,
  'relationship': relationship,
  'phone': phone,
  'position': position,
  'created_at': '2026-11-01T10:00:00-03:00',
  'updated_at': '2026-11-01T10:00:00-03:00',
};

({ApiPacienteRepository repository, FakeHttpAdapter http, List<int> expired})
_setup(Future<ResponseBody> Function(RequestOptions) handler) {
  final http = FakeHttpAdapter(handler);
  final expired = <int>[];
  final client = ApiClient(
    tokenStorage: InMemoryTokenStorage(
      const AuthTokens(access: 'access-1', refresh: 'refresh-1'),
    ),
    onSessionExpired: () => expired.add(1),
    baseUrl: 'https://api.test/api/v1/',
    adapter: http,
  );
  return (
    repository: ApiPacienteRepository(client),
    http: http,
    expired: expired,
  );
}

void main() {
  group('Listagem', () {
    test('1-3 GET care-recipients/ e conversão fiel (UUID em texto)', () async {
      final s = _setup(
        (_) async => jsonResponse(200, [
          _recipient(),
          _recipient(id: _joseId, name: 'José', birthDate: null),
        ]),
      );

      final pacientes = await s.repository.list();

      final request = s.http.requests.single;
      expect(request.method, 'GET');
      expect(
        request.uri.toString(),
        'https://api.test/api/v1/care-recipients/',
      );
      expect(request.headers['Authorization'], 'Bearer access-1');
      expect(pacientes.map((p) => p.id), [_mariaId, _joseId]);
      final maria = pacientes.first;
      expect(maria.name, 'Maria da Silva Santos');
      expect(maria.birthDate, DateTime(1947, 3, 15));
      expect(maria.address, 'Rua das Flores, 123 - Centro');
      expect(maria.conditions, ['Hipertensão', 'Diabetes tipo 2']);
      expect(maria.observations, 'Alergia a dipirona.');
      expect(maria.dailyWaterGoalMl, 2500);
      expect(maria.timezone, 'America/Sao_Paulo');
      expect(maria.isArchived, isFalse);
      expect(maria.myRole, PapelCuidado.familiar);
      expect(maria.canManage, isTrue);
      expect(pacientes.last.birthDate, isNull);
    });

    test('4 lista vazia', () async {
      final s = _setup((_) async => jsonResponse(200, []));
      expect(await s.repository.list(), isEmpty);
    });

    test('5 sem rede e timeout', () async {
      await expectLater(
        _setup(offline).repository.list(),
        throwsA(isA<NetworkException>()),
      );
      await expectLater(
        _setup(
          (r) => throw DioException(
            requestOptions: r,
            type: DioExceptionType.receiveTimeout,
          ),
        ).repository.list(),
        throwsA(isA<TimeoutApiException>()),
      );
    });

    test(
      '6 401 segue a infraestrutura global (refresh e sessão expirada)',
      () async {
        final s = _setup(
          (r) async => r.path == 'auth/refresh/'
              ? jsonResponse(401, {'detail': 'Token inválido.'})
              : jsonResponse(401, {'detail': 'Token expirado.'}),
        );
        await expectLater(
          s.repository.list(),
          throwsA(isA<SessionExpiredException>()),
        );
        expect(s.http.to('auth/refresh/'), hasLength(1));
        expect(s.expired, hasLength(1));
      },
    );

    test('5xx', () async {
      await expectLater(
        _setup((_) async => jsonResponse(500)).repository.list(),
        throwsA(isA<ServerException>()),
      );
    });
  });

  group('Pessoa', () {
    test(
      '8 cadastrar: POST com nome e data (o papel fica com o backend)',
      () async {
        final s = _setup((_) async => jsonResponse(201, _recipient()));
        final created = await s.repository.create(
          PacienteDraft(
            name: 'Maria da Silva Santos',
            birthDate: DateTime(1947, 3, 5),
          ),
        );
        final request = s.http.requests.single;
        expect(request.method, 'POST');
        expect(request.path, 'care-recipients/');
        expect(request.data, {
          'full_name': 'Maria da Silva Santos',
          'birth_date': '1947-03-05',
          // Sem escolha no formulário, a meta padrão da API.
          'daily_water_goal_ml': 2000,
        });
        expect(created.id, _mariaId);
      },
    );

    test('meta de água: PATCH só com daily_water_goal_ml', () async {
      final s = _setup((_) async => jsonResponse(200, _recipient()));
      await s.repository.updateWaterGoal(_mariaId, 1500);
      final request = s.http.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, 'care-recipients/$_mariaId/');
      expect(request.data, {'daily_water_goal_ml': 1500});
    });

    test('editar perfil envia condições e meta quando informadas', () async {
      final s = _setup((_) async => jsonResponse(200, _recipient()));
      await s.repository.update(
        _mariaId,
        PacienteUpdate(
          name: 'Maria',
          birthDate: DateTime(1947, 3, 5),
          address: '',
          observations: '',
          conditions: const ['Artrose'],
          dailyWaterGoalMl: 1800,
        ),
      );
      final data = s.http.requests.single.data as Map;
      expect(data['conditions'], ['Artrose']);
      expect(data['daily_water_goal_ml'], 1800);
    });

    test('10 erro de campo chega como ValidationException', () async {
      final s = _setup(
        (_) async => jsonResponse(400, {
          'full_name': ['Informe o nome.'],
        }),
      );
      try {
        await s.repository.create(
          PacienteDraft(name: ' ', birthDate: DateTime(1950)),
        );
        fail('deveria falhar');
      } on ValidationException catch (e) {
        expect(e.firstFor('full_name'), 'Informe o nome.');
        expect(formErrorsFor(e, const {'full_name': 'name'}).fields, {
          'name': 'Informe o nome.',
        });
      }
    });

    test('detalhe: GET care-recipients/{id}/', () async {
      final s = _setup((_) async => jsonResponse(200, _recipient()));
      final paciente = await s.repository.fetch(_mariaId);
      expect(s.http.requests.single.path, 'care-recipients/$_mariaId/');
      expect(paciente.name, 'Maria da Silva Santos');
    });

    test('12 editar: PATCH com os campos do formulário', () async {
      final s = _setup(
        (_) async => jsonResponse(200, _recipient(name: 'Maria S. Santos')),
      );
      final updated = await s.repository.update(
        _mariaId,
        PacienteUpdate(
          name: 'Maria S. Santos',
          birthDate: DateTime(1947, 3, 15),
          address: 'Rua Nova, 1',
          observations: 'Sem glúten.',
        ),
      );
      final request = s.http.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, 'care-recipients/$_mariaId/');
      expect(request.data, {
        'full_name': 'Maria S. Santos',
        'birth_date': '1947-03-15',
        'address': 'Rua Nova, 1',
        'medical_notes': 'Sem glúten.',
      });
      expect(updated.name, 'Maria S. Santos');
    });

    test('editar sem data de nascimento envia null', () async {
      final s = _setup((_) async => jsonResponse(200, _recipient()));
      await s.repository.update(
        _mariaId,
        const PacienteUpdate(
          name: 'Maria',
          birthDate: null,
          address: '',
          observations: '',
        ),
      );
      expect((s.http.requests.single.data as Map)['birth_date'], isNull);
    });

    test('15 arquivar: POST care-recipients/{id}/archive/', () async {
      final s = _setup(
        (_) async => jsonResponse(
          200,
          _recipient(archivedAt: '2026-12-01T10:00:00-03:00'),
        ),
      );
      final archived = await s.repository.archive(_mariaId);
      final request = s.http.requests.single;
      expect(request.method, 'POST');
      expect(request.path, 'care-recipients/$_mariaId/archive/');
      expect(archived.isArchived, isTrue);
    });

    test('404, 403 e 409 chegam com as mensagens da API', () async {
      await expectLater(
        _setup((_) async => jsonResponse(404)).repository.fetch(_mariaId),
        throwsA(isA<NotFoundException>()),
      );
      await expectLater(
        _setup(
          (_) async => jsonResponse(403, {
            'detail': 'Somente quem gerencia pode alterar.',
          }),
        ).repository.archive(_mariaId),
        throwsA(
          isA<ForbiddenException>().having(
            (e) => e.message,
            'message',
            'Somente quem gerencia pode alterar.',
          ),
        ),
      );
      await expectLater(
        _setup(
          (_) async => jsonResponse(409, {
            'detail': 'Pessoa cuidada arquivada não pode ser alterada.',
          }),
        ).repository.update(
          _mariaId,
          const PacienteUpdate(
            name: 'x',
            birthDate: null,
            address: '',
            observations: '',
          ),
        ),
        throwsA(isA<ConflictException>()),
      );
    });
  });

  group('Contatos de emergência', () {
    test('26 listar: GET da pessoa certa, na ordem da API', () async {
      final s = _setup(
        (_) async => jsonResponse(200, [
          _contact(),
          _contact(
            id: 8,
            name: 'Ana',
            relationship: '',
            phone: '1133334444',
            position: 1,
          ),
        ]),
      );
      final contatos = await s.repository.listContacts(_mariaId);
      expect(
        s.http.requests.single.path,
        'care-recipients/$_mariaId/emergency-contacts/',
      );
      expect(contatos.map((c) => c.id), [7, 8]);
      expect(contatos.first.displayName, 'João Silva (Filho)');
      expect(contatos.first.formattedPhone, '(11) 98765-4321');
      expect(contatos.last.displayName, 'Ana');
      expect(contatos.last.formattedPhone, '(11) 3333-4444');
    });

    test(
      '27 criar: POST com nome, parentesco e telefone só com dígitos',
      () async {
        final s = _setup((_) async => jsonResponse(201, _contact(id: 9)));
        final created = await s.repository.addContact(
          _mariaId,
          const ContatoEmergenciaDraft(
            name: 'João Silva',
            relationship: 'Filho',
            phone: '11987654321',
          ),
        );
        final request = s.http.requests.single;
        expect(request.method, 'POST');
        expect(request.path, 'care-recipients/$_mariaId/emergency-contacts/');
        expect(request.data, {
          'name': 'João Silva',
          'relationship': 'Filho',
          'phone': '11987654321',
        });
        expect(created.id, 9);
      },
    );

    test('28 editar: PATCH no contato', () async {
      final s = _setup(
        (_) async => jsonResponse(200, _contact(name: 'João S.')),
      );
      final updated = await s.repository.updateContact(
        _mariaId,
        7,
        const ContatoEmergenciaDraft(
          name: 'João S.',
          relationship: 'Filho',
          phone: '11987654321',
        ),
      );
      final request = s.http.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, 'care-recipients/$_mariaId/emergency-contacts/7/');
      expect(updated.name, 'João S.');
    });

    test('29 excluir: DELETE no contato', () async {
      final s = _setup((_) async => ResponseBody.fromString('', 204));
      await s.repository.deleteContact(_mariaId, 7);
      final request = s.http.requests.single;
      expect(request.method, 'DELETE');
      expect(request.path, 'care-recipients/$_mariaId/emergency-contacts/7/');
    });

    test('30 contatos de outra pessoa usam a rota dela', () async {
      final s = _setup(
        (r) async => jsonResponse(200, [
          if (r.path.contains(_joseId)) _contact(id: 20, name: 'Carla'),
          if (r.path.contains(_mariaId)) _contact(id: 7),
        ]),
      );
      final maria = await s.repository.listContacts(_mariaId);
      final jose = await s.repository.listContacts(_joseId);
      expect(maria.map((c) => c.id), [7]);
      expect(jose.map((c) => c.id), [20]);
    });

    test('31 404 (contato ou pessoa sem acesso)', () async {
      final s = _setup(
        (_) async => jsonResponse(404, {'detail': 'Not found.'}),
      );
      await expectLater(
        s.repository.deleteContact(_mariaId, 99),
        throwsA(isA<NotFoundException>()),
      );
      expect(
        userMessageFor(
          const NotFoundException(),
          notFound: 'Este contato não está mais disponível.',
        ),
        'Este contato não está mais disponível.',
      );
    });

    test('telefone inválido volta como erro do campo', () async {
      final s = _setup(
        (_) async => jsonResponse(400, {
          'phone': [
            'Informe o telefone com DDD, só números (10 ou 11 dígitos).',
          ],
        }),
      );
      try {
        await s.repository.addContact(
          _mariaId,
          const ContatoEmergenciaDraft(name: 'X', relationship: '', phone: '1'),
        );
        fail('deveria falhar');
      } on ValidationException catch (e) {
        final errors = formErrorsFor(e, const {'phone': 'phone'});
        expect(errors.fields['phone'], startsWith('Informe o telefone'));
        expect(errors.general, isNull);
      }
    });
  });

  test('mensagens: geral sem campo e falha desconhecida', () {
    final general = formErrorsFor(
      const ValidationException(nonFieldErrors: ['Pessoa arquivada.']),
      const {},
    );
    expect(general.general, 'Pessoa arquivada.');
    expect(
      formErrorsFor(StateError('x'), const {}).general,
      'Algo deu errado. Tente novamente.',
    );
    expect(
      formErrorsFor(const NetworkException(), const {}).general,
      const NetworkException().message,
    );
  });
}
