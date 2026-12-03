import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_client.dart';
import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/storage/token_storage.dart';
import 'package:caresync/features/consultas/data/consulta_repository.dart';
import 'package:caresync/features/consultas/domain/consulta.dart';

import '../../../helpers/fake_http.dart';

const _mariaId = '3f1c2b8e-1d8a-4a55-9c4e-2b7d9f0a1c23';
const _list = 'care-recipients/$_mariaId/appointments/';
String _detail(int id) => '$_list$id/';

Map<String, dynamic> _appointment({
  int id = 7,
  String doctor = 'Dr. Carlos Silva',
  String specialty = 'Cardiologia',
  String date = '2026-12-10',
  String? time = '14:30',
  String location = 'Clínica Saúde Total',
  String notes = 'Levar exames',
  String status = 'agendada',
}) => {
  'id': id,
  'doctor': doctor,
  'specialty': specialty,
  'date': date,
  'time': time,
  'location': location,
  'notes': notes,
  'status': status,
  'created_by': {
    'id': 'b1f0c6a2-0000-4000-8000-000000000001',
    'full_name': 'Ana',
  },
  'created_at': '2026-11-01T10:00:00-03:00',
  'updated_at': '2026-11-01T10:00:00-03:00',
};

({ApiConsultaRepository repository, FakeHttpAdapter http}) _setup(
  Future<ResponseBody> Function(RequestOptions) handler,
) {
  final http = FakeHttpAdapter(handler);
  final client = ApiClient(
    tokenStorage: InMemoryTokenStorage(
      const AuthTokens(access: 'access-1', refresh: 'refresh-1'),
    ),
    onSessionExpired: () {},
    baseUrl: 'https://api.test/api/v1/',
    adapter: http,
  );
  return (repository: ApiConsultaRepository(client), http: http);
}

Map<String, dynamic> _body(RequestOptions request) =>
    (request.data is String ? jsonDecode(request.data as String) : request.data)
        as Map<String, dynamic>;

final _draft = ConsultaDraft(
  doctor: 'Dra. Ana Lima',
  specialty: 'Neurologia',
  date: DateTime(2026, 12, 20),
  time: '09:05',
  location: 'Clínica Norte',
  notes: 'Em jejum',
);

void main() {
  group('Listagem', () {
    test('1 Próximas: GET da pessoa com upcoming=true', () async {
      final s = _setup((_) async => jsonResponse(200, [_appointment()]));
      final consultas = await s.repository.list(_mariaId, upcoming: true);

      final request = s.http.requests.single;
      expect(request.method, 'GET');
      expect(request.path, _list);
      expect(request.queryParameters, {'upcoming': 'true'});
      expect(request.uri.toString(), contains('/api/v1/$_list?upcoming=true'));
      expect(consultas, hasLength(1));
    });

    test('2 Passadas: upcoming=false; sem filtro, sem query', () async {
      final s = _setup((_) async => jsonResponse(200, const []));
      await s.repository.list(_mariaId, upcoming: false);
      await s.repository.list(_mariaId);

      expect(s.http.requests[0].queryParameters, {'upcoming': 'false'});
      expect(s.http.requests[1].queryParameters, isEmpty);
    });

    test(
      '3 conversão de consulta com horário (ordem da API mantida)',
      () async {
        final s = _setup(
          (_) async => jsonResponse(200, [
            _appointment(id: 9, date: '2026-12-10', time: '16:00'),
            _appointment(),
          ]),
        );
        final [first, second] = await s.repository.list(_mariaId);

        expect(first.id, 9);
        expect(second.id, 7);
        expect(second.doctor, 'Dr. Carlos Silva');
        expect(second.specialty, 'Cardiologia');
        expect(second.date, DateTime(2026, 12, 10));
        expect(second.time, '14:30');
        expect(second.location, 'Clínica Saúde Total');
        expect(second.notes, 'Levar exames');
      },
    );

    test('4 consulta sem horário e sem observação', () async {
      final s = _setup(
        (_) async => jsonResponse(200, [
          _appointment(time: null, notes: '', doctor: '', location: ''),
        ]),
      );
      final consulta = (await s.repository.list(_mariaId)).single;

      expect(consulta.time, isEmpty);
      expect(consulta.notes, isNull);
      expect(consulta.doctor, isEmpty);
      expect(consulta.location, isEmpty);
    });

    test('5 situações da API', () async {
      final s = _setup(
        (_) async => jsonResponse(200, [
          _appointment(id: 1, status: 'agendada'),
          _appointment(id: 2, status: 'realizada'),
          _appointment(id: 3, status: 'cancelada'),
        ]),
      );
      final consultas = await s.repository.list(_mariaId);
      expect(consultas.map((c) => c.status), [
        ConsultaStatus.agendada,
        ConsultaStatus.realizada,
        ConsultaStatus.cancelada,
      ]);
      expect(
        () => ConsultaStatus.fromApi('pendente'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('Escrita', () {
    test('6 POST só com os campos do formulário', () async {
      final s = _setup((_) async => jsonResponse(201, _appointment(id: 30)));
      final created = await s.repository.create(_mariaId, _draft);

      final request = s.http.requests.single;
      expect(request.method, 'POST');
      expect(request.path, _list);
      expect(_body(request), {
        'doctor': 'Dra. Ana Lima',
        'specialty': 'Neurologia',
        'date': '2026-12-20',
        'time': '09:05',
        'location': 'Clínica Norte',
        'notes': 'Em jejum',
      });
      expect(created.id, 30);
    });

    test('6b POST sem horário não envia time', () async {
      final s = _setup(
        (_) async => jsonResponse(201, _appointment(time: null)),
      );
      await s.repository.create(
        _mariaId,
        ConsultaDraft(
          doctor: '',
          specialty: '',
          date: DateTime(2026, 1, 5),
          time: '',
          location: '',
          notes: '',
        ),
      );
      final body = _body(s.http.requests.single);
      expect(body.containsKey('time'), isFalse);
      expect(body['date'], '2026-01-05');
      expect(body.keys, isNot(contains('status')));
      expect(body.keys, isNot(contains('id')));
    });

    test('7 PATCH de edição envia só o que mudou', () async {
      final s = _setup(
        (_) async => jsonResponse(
          200,
          _appointment(location: 'Hospital Norte', time: null),
        ),
      );
      final original = Consulta.fromJson(_appointment());
      final patch = ConsultaPatch.between(
        original,
        ConsultaDraft(
          doctor: original.doctor,
          specialty: original.specialty,
          date: original.date,
          time: '',
          location: 'Hospital Norte',
          notes: 'Levar exames',
        ),
      );
      final updated = await s.repository.update(_mariaId, 7, patch);

      final request = s.http.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, _detail(7));
      // Horário removido vai como null; situação nunca é enviada.
      expect(_body(request), {'location': 'Hospital Norte', 'time': null});
      expect(updated.location, 'Hospital Norte');
      expect(updated.status, ConsultaStatus.agendada);
    });

    test('7b sem mudança, o patch fica vazio', () {
      final original = Consulta.fromJson(_appointment());
      final patch = ConsultaPatch.between(
        original,
        ConsultaDraft(
          doctor: original.doctor,
          specialty: original.specialty,
          date: DateTime(2026, 12, 10),
          time: '14:30',
          location: original.location,
          notes: original.notes!,
        ),
      );
      expect(patch.isEmpty, isTrue);
    });

    test('8 PATCH de situação envia só status', () async {
      final s = _setup(
        (_) async => jsonResponse(200, _appointment(status: 'realizada')),
      );
      final updated = await s.repository.setStatus(
        _mariaId,
        7,
        ConsultaStatus.realizada,
      );

      final request = s.http.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, _detail(7));
      expect(_body(request), {'status': 'realizada'});
      expect(updated.status, ConsultaStatus.realizada);
    });

    test('9 DELETE no detalhe', () async {
      final s = _setup((_) async => ResponseBody.fromString('', 204));
      await s.repository.delete(_mariaId, 7);

      final request = s.http.requests.single;
      expect(request.method, 'DELETE');
      expect(request.path, _detail(7));
    });
  });

  group('Erros', () {
    test('10 400 com erros por campo', () async {
      final s = _setup(
        (_) async => jsonResponse(400, {
          'date': ['Informe uma data válida.'],
          'time': ['Horário inválido. Use HH:mm.'],
        }),
      );
      await expectLater(
        s.repository.create(_mariaId, _draft),
        throwsA(
          isA<ValidationException>()
              .having(
                (e) => e.firstFor('date'),
                'date',
                'Informe uma data válida.',
              )
              .having(
                (e) => e.firstFor('time'),
                'time',
                'Horário inválido. Use HH:mm.',
              ),
        ),
      );
    });

    test('11 404 (consulta removida ou sem vínculo)', () async {
      final s = _setup(
        (_) async => jsonResponse(404, {'detail': 'Não encontrado.'}),
      );
      await expectLater(
        s.repository.delete(_mariaId, 7),
        throwsA(isA<NotFoundException>()),
      );
      await expectLater(
        s.repository.setStatus(_mariaId, 7, ConsultaStatus.cancelada),
        throwsA(isA<NotFoundException>()),
      );
    });

    test('12 409 de pessoa arquivada vira mensagem legível', () async {
      final s = _setup(
        (_) async => jsonResponse(409, {
          'detail': 'Pessoa cuidada arquivada não pode ser alterada.',
        }),
      );
      await expectLater(
        s.repository.create(_mariaId, _draft),
        throwsA(
          isA<ConflictException>().having(
            (e) => userMessageFor(e),
            'mensagem',
            'Pessoa cuidada arquivada não pode ser alterada.',
          ),
        ),
      );
    });

    test('13 rede, timeout e 5xx', () async {
      final offlineRepo = _setup((r) async => offline(r)).repository;
      await expectLater(
        offlineRepo.list(_mariaId, upcoming: true),
        throwsA(isA<NetworkException>()),
      );

      final timeoutRepo = _setup(
        (r) async => throw DioException(
          requestOptions: r,
          type: DioExceptionType.receiveTimeout,
        ),
      ).repository;
      await expectLater(
        timeoutRepo.list(_mariaId),
        throwsA(isA<TimeoutApiException>()),
      );

      final serverRepo = _setup((_) async => jsonResponse(500)).repository;
      await expectLater(
        serverRepo.list(_mariaId),
        throwsA(isA<ServerException>()),
      );
    });
  });
}
