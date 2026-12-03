import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_client.dart';
import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/storage/token_storage.dart';
import 'package:caresync/features/consultas/domain/consulta.dart';
import 'package:caresync/features/dashboard/data/dashboard_repository.dart';
import 'package:caresync/features/dashboard/domain/dashboard_summary.dart';
import 'package:caresync/features/indicadores/domain/indicador.dart';
import 'package:caresync/features/medicacoes/domain/medicacao.dart';

import '../../../helpers/fake_dashboard_repository.dart';
import '../../../helpers/fake_http.dart';

const _id = '3f1c2b8e-1d8a-4a55-9c4e-2b7d9f0a1c23';

({ApiDashboardRepository repository, FakeHttpAdapter http}) _setup(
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
  return (repository: ApiDashboardRepository(client), http: http);
}

Future<DashboardSummary> _parse(Map<String, dynamic> json) =>
    _setup((_) async => jsonResponse(200, json)).repository.today(_id);

/// O exemplo da documentação do endpoint (`apps/dashboard/views.py`).
Map<String, dynamic> _exemplo() => dashboardJson(
  id: _id,
  fullName: 'Maria Silva',
  date: '2026-12-01',
  next: appointmentJson(date: '2026-12-03', daysUntil: 2),
  doses: [
    doseJson(intakeId: 31),
    doseJson(schedule: 11, time: '20:00'),
  ],
  meals: [
    {
      'plan_item_id': 2,
      'name': 'Almoço',
      'meal_type': 'almoco',
      'time': '12:00',
      'completed': true,
      'food_record_id': 15,
    },
  ],
  consumedMl: 1250,
  pressure: indicatorJson(
    measuredAt: '2026-12-01T08:30:00-03:00',
    systolic: 126,
    diastolic: 80,
  ),
);

void main() {
  test('1 GET care-recipients/{uuid}/today/, uma chamada', () async {
    final s = _setup((_) async => jsonResponse(200, _exemplo()));
    await s.repository.today(_id);
    final request = s.http.requests.single;
    expect(request.method, 'GET');
    expect(request.path, 'care-recipients/$_id/today/');
  });

  test('2 date (fuso da pessoa) e 3 care_recipient', () async {
    final r = await _parse(_exemplo());
    expect(r.date, DateTime(2026, 12, 1));
    expect(r.pessoa.id, _id);
    expect(r.pessoa.fullName, 'Maria Silva');
    expect(r.pessoa.timezone, 'America/Sao_Paulo');
    expect(r.pessoa.isArchived, isFalse);
  });

  test('4 próxima consulta com days_until da API', () async {
    final next = (await _parse(_exemplo())).proximaConsulta!;
    expect(next.id, 7);
    expect(next.date, DateTime(2026, 12, 3));
    expect(next.time, '15:30');
    expect(next.doctor, 'Dr. Carlos Silva');
    expect(next.specialty, 'Cardiologia');
    expect(next.location, 'Clínica Saúde Total');
    expect(next.status, ConsultaStatus.agendada);
    expect(next.daysUntil, 2);
  });

  test('5 consultas de hoje, em qualquer situação', () async {
    final r = await _parse(
      dashboardJson(
        appointmentsToday: [
          appointmentJson(id: 1, time: null, status: 'cancelada'),
          appointmentJson(id: 2, time: '09:00', status: 'realizada'),
        ],
      ),
    );
    expect(r.consultasHoje.map((c) => (c.id, c.time, c.status)), [
      (1, null, ConsultaStatus.cancelada),
      (2, '09:00', ConsultaStatus.realizada),
    ]);
    // Cancelada não vira tarefa; realizada é tarefa concluída.
    expect(r.tarefas.map((t) => (t.key, t.done)), [('consulta-2', true)]);
  });

  test('6 sem consulta: next null e lista vazia', () async {
    final r = await _parse(dashboardJson());
    expect(r.proximaConsulta, isNull);
    expect(r.consultasHoje, isEmpty);
  });

  test('7 8 9 medicamentos: count, doses e tomadas da API', () async {
    final m = (await _parse(_exemplo())).medicacoes;
    expect((m.count, m.dosesTotal, m.dosesTaken), (1, 2, 1));
    final [tomada, pendente] = m.doses;
    expect(tomada.medicationId, 4);
    expect(tomada.name, 'Losartana');
    expect(tomada.dosage, '50mg');
    expect(tomada.frequency, FrequenciaMedicacao.duasVezesAoDia);
    expect((tomada.scheduleId, tomada.time), (10, '08:00'));
    expect(tomada.taken, isTrue);
    expect(tomada.intakeId, 31);
    expect(
      tomada.takenAt!.toUtc(),
      DateTime.parse('2026-10-22T08:05:00-03:00'),
    );
    expect(
      (pendente.taken, pendente.intakeId, pendente.takenAt),
      (false, null, null),
    );
  });

  test('dose sem horário: tarefa "sem horário" primeiro', () async {
    final r = await _parse(
      dashboardJson(
        doses: [
          doseJson(frequency: 'quando_necessario', schedule: null, time: null),
          doseJson(medicationId: 5, schedule: 2, time: '07:00'),
        ],
      ),
    );
    expect(r.medicacoes.doses.first.scheduleId, isNull);
    expect(r.tarefas.map((t) => t.time), [null, '07:00']);
  });

  test('10 nutrição: contadores, refeições e fora do plano', () async {
    final r = await _parse(
      dashboardJson(
        meals: [
          {
            'plan_item_id': 2,
            'name': 'Almoço',
            'meal_type': 'almoco',
            'time': null,
            'completed': false,
            'food_record_id': null,
          },
        ],
        otherFoodRecords: [
          {'id': 9, 'name': 'Lanche', 'meal_type': '', 'time': null},
        ],
      ),
    );
    final n = r.nutricao;
    expect((n.mealsTotal, n.mealsCompleted), (1, 0));
    expect(n.meals.single.planItemId, 2);
    expect(n.meals.single.time, isNull);
    expect(n.meals.single.completed, isFalse);
    expect(n.outros.single.tipo, isNull);
  });

  test('11 hidratação: meta, consumo, restante e percentual', () async {
    final h = (await _parse(dashboardJson(goalMl: 2000, consumedMl: 2500)))
        .hidratacao;
    expect(
      (h.goalMl, h.consumedMl, h.remainingMl, h.progressPercent),
      (2000, 2500, 0, 100),
    );
  });

  test('12 13 14 15 indicadores mais recentes por tipo', () async {
    final r = await _parse(
      dashboardJson(
        pressure: indicatorJson(systolic: 126, diastolic: 80),
        glucose: indicatorJson(id: 2, value: 98, unit: 'mg/dL'),
        temperature: indicatorJson(id: 3, value: 36.5, unit: '°C'),
        weight: indicatorJson(id: 4, value: 68.4, unit: 'kg'),
      ),
    );
    final i = r.indicadores;
    final pressure = i[IndicatorType.pressure]!;
    expect(
      (pressure.systolic, pressure.diastolic, pressure.value),
      (126, 80, null),
    );
    expect(i[IndicatorType.glucose]!.value, 98);
    expect(i[IndicatorType.temperature]!.value, 36.5);
    expect(i[IndicatorType.weight]!.value, 68.4);
    expect(
      pressure.measuredAt.toUtc(),
      DateTime.parse('2026-10-22T08:30:00-03:00'),
    );
  });

  test('16 opcionais/null: pessoa sem dados', () async {
    final r = await _parse(dashboardJson());
    expect(r.medicacoes.doses, isEmpty);
    expect(r.medicacoes.count, 0);
    expect(r.nutricao.meals, isEmpty);
    expect(r.hidratacao.consumedMl, 0);
    expect(r.indicadores.values, everyElement(isNull));
    expect(r.indicadores.keys, IndicatorType.values);
    expect(r.tarefas, isEmpty);
  });

  group('17 contrato inválido', () {
    for (final (nome, json) in [
      ('sem date', {...dashboardJson()}..remove('date')),
      (
        'status desconhecido',
        dashboardJson(next: appointmentJson(status: 'x', daysUntil: 0)),
      ),
      (
        'taken sem intake',
        dashboardJson(doses: [doseJson()..['taken'] = true]),
      ),
      ('pressão com value', dashboardJson(pressure: indicatorJson(value: 1))),
      (
        'frequência desconhecida',
        dashboardJson(doses: [doseJson(frequency: 'sempre')]),
      ),
    ]) {
      test(nome, () {
        expect(
          _parse(json),
          throwsA(anyOf(isA<FormatException>(), isA<TypeError>())),
        );
      });
    }
  });

  for (final (status, tipo) in [
    (404, isA<NotFoundException>()),
    (409, isA<ConflictException>()),
    (500, isA<ServerException>()),
  ]) {
    test('18 19 HTTP $status vira ApiException', () {
      final s = _setup((_) async => jsonResponse(status, {'detail': 'x'}));
      expect(s.repository.today(_id), throwsA(tipo));
    });
  }

  test('20 sem rede: NetworkException', () {
    final s = _setup(offline);
    expect(s.repository.today(_id), throwsA(isA<NetworkException>()));
  });
}
