import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_client.dart';
import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/storage/token_storage.dart';
import 'package:caresync/features/medicacoes/data/medicacao_repository.dart';
import 'package:caresync/features/medicacoes/domain/medicacao.dart';

import '../../../helpers/fake_http.dart';

const _mariaId = '3f1c2b8e-1d8a-4a55-9c4e-2b7d9f0a1c23';
const _list = 'care-recipients/$_mariaId/medications/';
String _detail(int id) => '$_list$id/';

Map<String, dynamic> _schedule(int id, String time, [int? weekday]) => {
  'id': id,
  'weekday': weekday,
  'time': time,
  'created_at': '2026-11-01T10:00:00-03:00',
};

Map<String, dynamic> _medication({
  int id = 7,
  String name = 'Metformina',
  String dosage = '850mg',
  String frequency = '2x_dia',
  bool isActive = true,
  List<Map<String, dynamic>>? schedules,
}) => {
  'id': id,
  'name': name,
  'dosage': dosage,
  'frequency': frequency,
  'is_active': isActive,
  'schedules': schedules ?? [_schedule(71, '20:00'), _schedule(70, '08:00')],
  'created_by': {'id': 'u1', 'full_name': 'Ana'},
  'created_at': '2026-11-01T10:00:00-03:00',
  'updated_at': '2026-11-01T10:00:00-03:00',
};

Map<String, dynamic> _intake({
  int id = 900,
  int medication = 7,
  int? schedule = 70,
  String? scheduledTime = '08:00',
}) => {
  'id': id,
  'medication': medication,
  'schedule': schedule,
  'date': '2026-11-10',
  'scheduled_time': scheduledTime,
  'taken_at': '2026-11-10T08:05:00-03:00',
  'recorded_by': {'id': 'u1', 'full_name': 'Ana'},
  'created_at': '2026-11-10T08:05:00-03:00',
};

({ApiMedicacaoRepository repository, FakeHttpAdapter http}) _setup(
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
  return (repository: ApiMedicacaoRepository(client), http: http);
}

Map<String, dynamic> _body(RequestOptions request) =>
    (request.data is String ? jsonDecode(request.data as String) : request.data)
        as Map<String, dynamic>;

void main() {
  group('Modelo', () {
    test('2 parse do medicamento, com horários ordenados', () {
      final m = Medicacao.fromJson(_medication());
      expect(m.id, 7);
      expect(m.name, 'Metformina');
      expect(m.dosage, '850mg');
      expect(m.frequency, FrequenciaMedicacao.duasVezesAoDia);
      expect(m.isActive, isTrue);
      expect(m.schedules.map((s) => (s.id, s.time)), [
        (70, '08:00'),
        (71, '20:00'),
      ]);
    });

    test('3 frequências: mapeamento explícito API ↔ app', () {
      const expected = {
        'diariamente': (FrequenciaMedicacao.diariamente, 'Diariamente'),
        '2x_dia': (FrequenciaMedicacao.duasVezesAoDia, '2x ao dia'),
        '3x_dia': (FrequenciaMedicacao.tresVezesAoDia, '3x ao dia'),
        'semanalmente': (FrequenciaMedicacao.semanalmente, 'Semanalmente'),
        'quando_necessario': (
          FrequenciaMedicacao.quandoNecessario,
          'Quando necessário',
        ),
      };
      for (final MapEntry(key: api, value: (f, label)) in expected.entries) {
        expect(FrequenciaMedicacao.fromApi(api), f);
        expect(f.apiValue, api);
        expect(f.label, label);
      }
      expect(FrequenciaMedicacao.values, hasLength(expected.length));
    });

    test('4 frequência desconhecida é erro de contrato', () {
      expect(
        () => FrequenciaMedicacao.fromApi('mensal'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => Medicacao.fromJson(_medication(frequency: 'Diariamente')),
        throwsA(isA<FormatException>()),
      );
    });

    test('5-7 zero, um e vários horários', () {
      expect(Medicacao.fromJson(_medication(schedules: [])).schedules, isEmpty);
      expect(
        Medicacao.fromJson(_medication(schedules: [_schedule(1, '09:00')]))
            .schedules
            .single
            .time,
        '09:00',
      );
      expect(
        Medicacao.fromJson(
          _medication(
            frequency: '3x_dia',
            schedules: [
              _schedule(3, '20:00'),
              _schedule(1, '08:00'),
              _schedule(2, '14:00'),
            ],
          ),
        ).schedules.map((s) => s.time),
        ['08:00', '14:00', '20:00'],
      );
    });

    test('8-9 weekday nulo (todo dia) e 1..7 (seg..dom); fora disso, erro', () {
      final daily = HorarioMedicacao.fromJson(_schedule(1, '08:00'));
      expect(daily.weekday, isNull);
      expect(daily.label, '08:00');
      expect(daily.toJson(), {'time': '08:00'});

      for (var d = 1; d <= 7; d++) {
        final s = HorarioMedicacao.fromJson(_schedule(d, '08:00', d));
        expect(s.weekday, d);
      }
      expect(
        HorarioMedicacao.fromJson(_schedule(1, '08:00', 1)).label,
        'Seg 08:00',
      );
      expect(
        HorarioMedicacao.fromJson(_schedule(1, '08:00', 7)).label,
        'Dom 08:00',
      );
      expect(const HorarioMedicacao(weekday: 3, time: '07:30').toJson(), {
        'weekday': 3,
        'time': '07:30',
      });
      for (final bad in [0, 8]) {
        expect(
          () => HorarioMedicacao.fromJson(_schedule(1, '08:00', bad)),
          throwsA(isA<FormatException>()),
        );
      }
      // Semanais ordenados por dia e depois horário.
      final weekly = Medicacao.fromJson(
        _medication(
          frequency: 'semanalmente',
          schedules: [
            _schedule(3, '08:00', 5),
            _schedule(1, '09:00', 1),
            _schedule(2, '07:00', 1),
          ],
        ),
      );
      expect(weekly.schedules.map((s) => s.label), [
        'Seg 07:00',
        'Seg 09:00',
        'Sex 08:00',
      ]);
    });

    test('11 parse da tomada', () {
      final t = TomadaMedicacao.fromJson(_intake());
      expect(t.id, 900);
      expect(t.medicationId, 7);
      expect(t.scheduleId, 70);
      expect(t.date, DateTime(2026, 11, 10));
      expect(t.scheduledTime, '08:00');
      expect(t.takenAt, isNotNull);

      final sem = TomadaMedicacao.fromJson(
        _intake(schedule: null, scheduledTime: null),
      );
      expect(sem.scheduleId, isNull);
      expect(sem.scheduledTime, isNull);
    });

    test('Rascunho: criação com horários aninhados', () {
      const draft = MedicacaoDraft(
        name: 'Alendronato',
        dosage: '70mg',
        frequency: FrequenciaMedicacao.semanalmente,
        schedules: [HorarioMedicacao(weekday: 1, time: '07:00')],
      );
      expect(draft.toJson(), {
        'name': 'Alendronato',
        'dosage': '70mg',
        'frequency': 'semanalmente',
        'schedules': [
          {'weekday': 1, 'time': '07:00'},
        ],
      });
    });
  });

  group('Endpoints', () {
    test('1 lista: GET dos medicamentos ativos da pessoa', () async {
      final s = _setup((_) async => jsonResponse(200, [_medication()]));
      final list = await s.repository.list(_mariaId);
      final request = s.http.requests.single;
      expect(request.method, 'GET');
      expect(request.path, _list);
      expect(request.queryParameters, isEmpty);
      expect(list.single.name, 'Metformina');
    });

    test('10 today: doses por medicamento, com e sem tomada', () async {
      final s = _setup(
        (_) async => jsonResponse(200, {
          'date': '2026-11-10',
          'medications': [
            {
              'id': 7,
              'name': 'Metformina',
              'dosage': '850mg',
              'frequency': '2x_dia',
              'doses': [
                {
                  'schedule': 70,
                  'time': '08:00',
                  'taken': true,
                  'intake': _intake(),
                },
                {
                  'schedule': 71,
                  'time': '20:00',
                  'taken': false,
                  'intake': null,
                },
              ],
            },
            {
              'id': 8,
              'name': 'Paracetamol',
              'dosage': '750mg',
              'frequency': 'quando_necessario',
              'doses': [
                {
                  'schedule': null,
                  'time': null,
                  'taken': false,
                  'intake': null,
                },
              ],
            },
            {
              'id': 9,
              'name': 'Alendronato',
              'dosage': '70mg',
              'frequency': 'semanalmente',
              'doses': <Object>[],
            },
          ],
        }),
      );
      final today = await s.repository.today(_mariaId);
      expect(s.http.requests.single.path, '${_list}today/');
      expect(today.date, DateTime(2026, 11, 10));

      final [morning, evening] = today.byMedication[7]!;
      expect(
        (morning.scheduleId, morning.time, morning.taken),
        (70, '08:00', true),
      );
      expect(morning.intake!.id, 900);
      expect(
        (evening.scheduleId, evening.time, evening.taken),
        (71, '20:00', false),
      );

      final asNeeded = today.byMedication[8]!.single;
      expect(asNeeded.time, isNull);
      expect(asNeeded.key, 'sem-horario');
      expect(asNeeded.taken, isFalse);

      // Semanal fora do dia: sem doses hoje.
      expect(today.byMedication[9], isEmpty);
    });

    test('12 criação: POST único com os horários (atômico na API)', () async {
      final s = _setup((r) async => jsonResponse(201, _medication()));
      const draft = MedicacaoDraft(
        name: 'Metformina',
        dosage: '850mg',
        frequency: FrequenciaMedicacao.duasVezesAoDia,
        schedules: [
          HorarioMedicacao(time: '08:00'),
          HorarioMedicacao(time: '20:00'),
        ],
      );
      final created = await s.repository.create(_mariaId, draft);
      final request = s.http.requests.single;
      expect(request.method, 'POST');
      expect(request.path, _list);
      expect(_body(request), {
        'name': 'Metformina',
        'dosage': '850mg',
        'frequency': '2x_dia',
        'schedules': [
          {'time': '08:00'},
          {'time': '20:00'},
        ],
      });
      expect(created.schedules, hasLength(2));
    });

    test('13 edição: PATCH só com os campos enviados', () async {
      final s = _setup(
        (r) async => jsonResponse(200, _medication(dosage: '1000mg')),
      );
      final updated = await s.repository.update(_mariaId, 7, {
        'dosage': '1000mg',
      });
      final request = s.http.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, _detail(7));
      expect(_body(request), {'dosage': '1000mg'});
      expect(updated.dosage, '1000mg');
    });

    test('14 desativação: DELETE no medicamento', () async {
      final s = _setup((_) async => ResponseBody.fromString('', 204));
      await s.repository.deactivate(_mariaId, 7);
      final request = s.http.requests.single;
      expect(request.method, 'DELETE');
      expect(request.path, _detail(7));
    });

    test('15 horários: POST e DELETE nos endpoints de schedules', () async {
      final s = _setup(
        (r) async => r.method == 'POST'
            ? jsonResponse(201, _schedule(80, '07:00', 2))
            : ResponseBody.fromString('', 204),
      );
      final created = await s.repository.addSchedule(
        _mariaId,
        7,
        const HorarioMedicacao(weekday: 2, time: '07:00'),
      );
      await s.repository.removeSchedule(_mariaId, 7, 71);

      final [post, delete] = s.http.requests;
      expect(post.path, '${_detail(7)}schedules/');
      expect(_body(post), {'weekday': 2, 'time': '07:00'});
      expect((created.id, created.weekday, created.time), (80, 2, '07:00'));
      expect(delete.method, 'DELETE');
      expect(delete.path, '${_detail(7)}schedules/71/');
    });

    test('16 marcar tomada: POST com o horário da dose', () async {
      final s = _setup((_) async => jsonResponse(201, _intake()));
      final t = await s.repository.markTaken(_mariaId, 7, scheduleId: 70);
      final request = s.http.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '${_detail(7)}intakes/');
      expect(_body(request), {'schedule': 70});
      expect(t.id, 900);

      // Sem horário (quando necessário): corpo vazio; 200 (idempotente).
      s.http.handler = (_) async =>
          jsonResponse(200, _intake(schedule: null, scheduledTime: null));
      await s.repository.markTaken(_mariaId, 7);
      expect(_body(s.http.requests.last), isEmpty);
    });

    test('17 desfazer tomada: DELETE da tomada', () async {
      final s = _setup((_) async => ResponseBody.fromString('', 204));
      await s.repository.undoTaken(_mariaId, 7, 900);
      final request = s.http.requests.single;
      expect(request.method, 'DELETE');
      expect(request.path, '${_detail(7)}intakes/900/');
    });

    test('me/medications: medicamentos da conta com a pessoa', () async {
      final s = _setup(
        (_) async => jsonResponse(200, [
          {
            ..._medication(),
            'care_recipient': {
              'id': _mariaId,
              'full_name': 'Maria da Silva Santos',
              'timezone': 'America/Sao_Paulo',
            },
          },
        ]),
      );
      final [item] = await s.repository.listForAccount();
      expect(s.http.requests.single.path, 'me/medications/');
      expect(item.pacienteId, _mariaId);
      expect(item.pacienteName, 'Maria da Silva Santos');
      expect(item.medicacao.schedules, hasLength(2));
    });
  });

  group('Erros', () {
    test('18 400 vira ValidationException com os campos', () async {
      final s = _setup(
        (_) async => jsonResponse(400, {
          'time': ['Este horário já existe para o medicamento.'],
        }),
      );
      await expectLater(
        s.repository.addSchedule(
          _mariaId,
          7,
          const HorarioMedicacao(time: '08:00'),
        ),
        throwsA(
          isA<ValidationException>().having(
            (e) => e.firstFor('time'),
            'time',
            'Este horário já existe para o medicamento.',
          ),
        ),
      );
    });

    test('19 404 vira NotFoundException', () async {
      final s = _setup(
        (_) async => jsonResponse(404, {'detail': 'Não encontrado.'}),
      );
      await expectLater(
        s.repository.undoTaken(_mariaId, 7, 900),
        throwsA(isA<NotFoundException>()),
      );
    });

    test('20 409 vira ConflictException com a mensagem do servidor', () async {
      final s = _setup(
        (_) async => jsonResponse(409, {
          'detail': 'Pessoa cuidada arquivada não pode ser alterada.',
        }),
      );
      await expectLater(
        s.repository.markTaken(_mariaId, 7, scheduleId: 70),
        throwsA(
          isA<ConflictException>().having(
            (e) => userMessageFor(e),
            'mensagem',
            'Pessoa cuidada arquivada não pode ser alterada.',
          ),
        ),
      );
    });

    test(
      'Resposta com frequência desconhecida não vira lista parcial',
      () async {
        final s = _setup(
          (_) async => jsonResponse(200, [
            _medication(),
            _medication(id: 8, frequency: 'mensal'),
          ]),
        );
        await expectLater(
          s.repository.list(_mariaId),
          throwsA(isA<FormatException>()),
        );
      },
    );
  });
}
