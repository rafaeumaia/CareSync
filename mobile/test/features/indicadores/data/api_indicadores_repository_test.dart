import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_client.dart';
import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/storage/token_storage.dart';
import 'package:caresync/features/indicadores/data/indicadores_repository.dart';
import 'package:caresync/features/indicadores/domain/indicador.dart';

import '../../../helpers/fake_http.dart';

const _mariaId = '3f1c2b8e-1d8a-4a55-9c4e-2b7d9f0a1c23';
const _list = 'care-recipients/$_mariaId/indicators/';
String _detail(int id) => '$_list$id/';

Map<String, dynamic> _indicator({
  int id = 7,
  String type = 'glucose',
  String measuredAt = '2026-12-01T08:30:00-03:00',
  Object? value = 109.5,
  Object? systolic,
  Object? diastolic,
}) => {
  'id': id,
  'type': type,
  'unit': 'mg/dL',
  'measured_at': measuredAt,
  'value': value,
  'systolic': systolic,
  'diastolic': diastolic,
  'recorded_by': {'id': 'u1', 'full_name': 'Ana'},
  'created_at': '2026-12-01T09:00:00-03:00',
  'updated_at': '2026-12-01T09:00:00-03:00',
};

Map<String, dynamic> _pressure({int id = 8}) => _indicator(
  id: id,
  type: 'pressure',
  value: null,
  systolic: 126,
  diastolic: 80.5,
);

({ApiIndicadoresRepository repository, FakeHttpAdapter http}) _setup(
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
  return (repository: ApiIndicadoresRepository(client), http: http);
}

Map<String, dynamic> _body(RequestOptions request) =>
    (request.data is String ? jsonDecode(request.data as String) : request.data)
        as Map<String, dynamic>;

void main() {
  group('Listagem e filtros', () {
    test('1 lista: GET da pessoa, sem filtros', () async {
      final s = _setup((_) async => jsonResponse(200, [_indicator()]));
      final list = await s.repository.list(_mariaId);
      final request = s.http.requests.single;
      expect(request.method, 'GET');
      expect(request.path, _list);
      expect(request.queryParameters, isEmpty);
      expect(list.single.id, 7);
    });

    test('2 filtro type', () async {
      final s = _setup((_) async => jsonResponse(200, const []));
      await s.repository.list(_mariaId, type: IndicatorType.pressure);
      expect(s.http.requests.single.queryParameters, {'type': 'pressure'});
    });

    test('3-4 filtros from e to (dias, sem horário)', () async {
      final s = _setup((_) async => jsonResponse(200, const []));
      await s.repository.list(_mariaId, from: DateTime(2026, 11, 25, 15));
      await s.repository.list(_mariaId, to: DateTime(2026, 12, 1, 23, 59));
      expect(s.http.requests[0].queryParameters, {'from': '2026-11-25'});
      expect(s.http.requests[1].queryParameters, {'to': '2026-12-01'});
    });

    test('5 tipo + período juntos', () async {
      final s = _setup((_) async => jsonResponse(200, const []));
      await s.repository.list(
        _mariaId,
        type: IndicatorType.weight,
        from: DateTime(2026, 9, 3),
        to: DateTime(2026, 12, 1),
      );
      expect(s.http.requests.single.queryParameters, {
        'type': 'weight',
        'from': '2026-09-03',
        'to': '2026-12-01',
      });
    });
  });

  group('Modelo', () {
    test('6 pressão: sistólica e diastólica separadas, sem value', () {
      final r = IndicatorRecord.fromJson(_pressure());
      expect(r.type, IndicatorType.pressure);
      expect(r.systolic, 126);
      expect(r.diastolic, 80.5);
      expect(r.value, isNull);
      expect(r.mainValue, 126);
      expect(r.formattedValue, '126/80.5');
    });

    test('7-9 glicemia, temperatura e peso: value', () {
      for (final (type, value, text) in [
        ('glucose', 109, '109'),
        ('temperature', 36.5, '36.5'),
        ('weight', 72.25, '72.25'),
      ]) {
        final r = IndicatorRecord.fromJson(
          _indicator(type: type, value: value),
        );
        expect(r.type.apiValue, type);
        expect(r.value, value);
        expect(r.systolic, isNull);
        expect(r.diastolic, isNull);
        expect(r.formattedValue, text);
      }
      // Decimal como texto também é aceito, sem perder casas.
      expect(IndicatorRecord.fromJson(_indicator(value: '68.40')).value, 68.4);
    });

    test('measured_at é o instante da medição (não o created_at)', () {
      final r = IndicatorRecord.fromJson(
        _indicator(measuredAt: '2026-12-01T08:30:00-03:00'),
      );
      expect(r.measuredAt.isUtc, isFalse);
      expect(r.measuredAt.toUtc(), DateTime.utc(2026, 12, 1, 11, 30));
    });

    test('10 tipo desconhecido é erro de contrato', () {
      expect(
        () => IndicatorRecord.fromJson(_indicator(type: 'oxygen')),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => IndicatorType.fromApi('Pressão Arterial'),
        throwsA(isA<FormatException>()),
      );
    });

    test('11 valores que não combinam com o tipo são erro', () {
      for (final json in [
        // Pressão sem diastólica.
        _indicator(type: 'pressure', value: null, systolic: 120),
        // Pressão com value.
        _indicator(type: 'pressure', value: 1, systolic: 120, diastolic: 80),
        // Glicemia sem value.
        _indicator(value: null),
        // Glicemia com sistólica.
        _indicator(systolic: 120),
        // Número inválido.
        _indicator(value: 'abc'),
      ]) {
        expect(
          () => IndicatorRecord.fromJson(json),
          throwsA(isA<FormatException>()),
          reason: '$json',
        );
      }
    });

    test('Data e hora enviada com o deslocamento do fuso', () {
      final text = formatApiDateTime(DateTime(2026, 12, 1, 8, 5));
      expect(text, matches(RegExp(r'^2026-12-01T08:05:00[+-]\d\d:\d\d$')));
      expect(DateTime.parse(text).toLocal(), DateTime(2026, 12, 1, 8, 5));
    });
  });

  group('Escrita', () {
    test('12 criar pressão: type, measured_at, systolic e diastolic', () async {
      final s = _setup((_) async => jsonResponse(201, _pressure()));
      final created = await s.repository.create(
        _mariaId,
        IndicatorRecordDraft(
          type: IndicatorType.pressure,
          measuredAt: DateTime(2026, 12, 1, 8, 30),
          systolic: 126,
          diastolic: 80.5,
        ),
      );
      final request = s.http.requests.single;
      expect(request.method, 'POST');
      expect(request.path, _list);
      final body = _body(request);
      expect(body.keys, ['type', 'measured_at', 'systolic', 'diastolic']);
      expect(body['type'], 'pressure');
      expect(body['systolic'], 126);
      expect(body['diastolic'], 80.5);
      expect(
        DateTime.parse(body['measured_at'] as String).toLocal(),
        DateTime(2026, 12, 1, 8, 30),
      );
      expect(created.systolic, 126);
    });

    test('13 criar valor simples: só value', () async {
      final s = _setup(
        (_) async => jsonResponse(201, _indicator(type: 'temperature')),
      );
      await s.repository.create(
        _mariaId,
        IndicatorRecordDraft(
          type: IndicatorType.temperature,
          measuredAt: DateTime(2026, 12, 1, 14),
          value: 36.5,
        ),
      );
      final body = _body(s.http.requests.single);
      expect(body.keys, ['type', 'measured_at', 'value']);
      expect(body['value'], 36.5);
    });

    test('14 editar: PATCH só com o que mudou (nunca o tipo)', () async {
      final s = _setup((_) async => jsonResponse(200, _pressure()));
      final original = IndicatorRecord(
        id: 8,
        type: IndicatorType.pressure,
        measuredAt: DateTime(2026, 12, 1, 8, 30),
        systolic: 126,
        diastolic: 80,
      );
      final fields = IndicatorRecordDraft(
        type: IndicatorType.pressure,
        measuredAt: original.measuredAt,
        systolic: 126,
        diastolic: 80.5,
      ).patchFrom(original);
      expect(fields, {'diastolic': 80.5});

      await s.repository.update(_mariaId, 8, fields);
      final request = s.http.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, _detail(8));
      expect(_body(request), {'diastolic': 80.5});

      // Só a data/hora mudou.
      expect(
        IndicatorRecordDraft(
          type: IndicatorType.pressure,
          measuredAt: DateTime(2026, 12, 1, 9),
          systolic: 126,
          diastolic: 80,
        ).patchFrom(original).keys,
        ['measured_at'],
      );
      // Nada mudou.
      expect(
        IndicatorRecordDraft(
          type: IndicatorType.pressure,
          measuredAt: original.measuredAt,
          systolic: 126,
          diastolic: 80,
        ).patchFrom(original),
        isEmpty,
      );
    });

    test('15 excluir: DELETE na medição', () async {
      final s = _setup((_) async => ResponseBody.fromString('', 204));
      await s.repository.delete(_mariaId, 8);
      final request = s.http.requests.single;
      expect(request.method, 'DELETE');
      expect(request.path, _detail(8));
    });
  });

  group('Erros', () {
    test('16 400 vira ValidationException por campo', () async {
      final s = _setup(
        (_) async => jsonResponse(400, {
          'measured_at': ['A data e hora não pode estar no futuro.'],
        }),
      );
      await expectLater(
        s.repository.create(
          _mariaId,
          IndicatorRecordDraft(
            type: IndicatorType.weight,
            measuredAt: DateTime(2026, 12, 1),
            value: 70,
          ),
        ),
        throwsA(
          isA<ValidationException>().having(
            (e) => e.firstFor('measured_at'),
            'measured_at',
            'A data e hora não pode estar no futuro.',
          ),
        ),
      );
    });

    test('17 404 vira NotFoundException', () async {
      final s = _setup(
        (_) async => jsonResponse(404, {'detail': 'Não encontrado.'}),
      );
      await expectLater(
        s.repository.delete(_mariaId, 8),
        throwsA(isA<NotFoundException>()),
      );
    });

    test('18 409 (pessoa arquivada) com a mensagem do servidor', () async {
      final s = _setup(
        (_) async => jsonResponse(409, {
          'detail': 'Pessoa cuidada arquivada não pode ser alterada.',
        }),
      );
      await expectLater(
        s.repository.update(_mariaId, 8, {'value': 1}),
        throwsA(
          isA<ConflictException>().having(
            userMessageFor,
            'mensagem',
            'Pessoa cuidada arquivada não pode ser alterada.',
          ),
        ),
      );
    });

    test('19 sem rede vira NetworkException', () async {
      final s = _setup((r) async => offline(r));
      await expectLater(
        s.repository.list(_mariaId),
        throwsA(isA<NetworkException>()),
      );
    });

    test('Resposta com tipo desconhecido não vira lista parcial', () async {
      final s = _setup(
        (_) async => jsonResponse(200, [_indicator(), _indicator(type: 'x')]),
      );
      await expectLater(
        s.repository.list(_mariaId),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
