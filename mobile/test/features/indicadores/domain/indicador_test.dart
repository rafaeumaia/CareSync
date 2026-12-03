import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/features/indicadores/domain/indicador.dart';
import 'package:caresync/features/indicadores/domain/indicator_validation.dart';
import 'package:caresync/features/relatorios/data/health_report_content.dart';

IndicatorRecord _rec(
  int id,
  IndicatorType type,
  DateTime at,
  double value, [
  double? diastolic,
]) => type == IndicatorType.pressure
    ? IndicatorRecord(
        id: id,
        type: type,
        measuredAt: at,
        systolic: value,
        diastolic: diastolic,
      )
    : IndicatorRecord(id: id, type: type, measuredAt: at, value: value);

void main() {
  final today = DateTime(2026, 10, 22);
  final now = DateTime(2026, 10, 22, 10);

  group('Formatação', () {
    test('Valores como no protótipo, sem arredondar além das 2 casas', () {
      expect(formatMeasurement(109), '109');
      expect(formatMeasurement(36.5), '36.5');
      expect(formatMeasurement(72.50), '72.5');
      expect(formatMeasurement(37.25), '37.25');
      expect(formatMeasurement(9999.99), '9999.99');
      expect(
        _rec(1, IndicatorType.pressure, now, 126, 80).formattedValue,
        '126/80',
      );
      expect(
        _rec(1, IndicatorType.pressure, now, 120.5, 80.25).formattedValue,
        '120.5/80.25',
      );
    });
  });

  group('Histórico, gráficos e resumo', () {
    final records = [
      _rec(1, IndicatorType.glucose, DateTime(2026, 10, 22, 8), 109),
      _rec(2, IndicatorType.glucose, DateTime(2026, 10, 1, 8), 100),
      _rec(3, IndicatorType.glucose, DateTime(2026, 8, 1, 8), 95),
      _rec(4, IndicatorType.glucose, DateTime(2026, 10, 16, 0, 0), 120),
      _rec(5, IndicatorType.weight, DateTime(2026, 10, 22, 9), 70),
    ];

    test('36 a última é a de measured_at mais recente (não a de maior id)', () {
      expect(latestRecord(records, IndicatorType.glucose)!.id, 1);
      expect(latestRecord(records, IndicatorType.weight)!.value, 70);
      expect(latestRecord(records, IndicatorType.temperature), isNull);
      final later = [
        ...records,
        // Registrada depois, mas medida antes.
        _rec(99, IndicatorType.glucose, DateTime(2026, 10, 20, 8), 130),
      ];
      expect(latestRecord(later, IndicatorType.glucose)!.id, 1);
      // Mesmo instante: o de maior id (a ordem da API).
      final tie = [
        _rec(7, IndicatorType.weight, DateTime(2026, 10, 22, 9), 71),
        ...records,
      ];
      expect(latestRecord(tie, IndicatorType.weight)!.id, 7);
    });

    test('42 ordem cronológica por measured_at para os gráficos', () {
      expect(recordsOfType(records, IndicatorType.glucose).map((r) => r.id), [
        3,
        2,
        4,
        1,
      ]);
    });

    test('43-44 um registro e lista vazia', () {
      final one = [records.first];
      expect(latestRecord(one, IndicatorType.glucose)!.id, 1);
      expect(recordsOfType(one, IndicatorType.glucose), hasLength(1));
      expect(latestRecord(const [], IndicatorType.glucose), isNull);
      expect(recordsOfType(const [], IndicatorType.glucose), isEmpty);
    });

    test('Períodos de 7, 30 e 90 dias contando hoje', () {
      expect(ChartPeriod.week.start(today), DateTime(2026, 10, 16));
      expect(ChartPeriod.month.start(today), DateTime(2026, 9, 23));
      expect(ChartPeriod.quarter.start(today), DateTime(2026, 7, 25));
    });

    test('37-40 mínima, máxima e média; pressão com sistólica e diastólica '
        'separadas', () {
      final rows = HealthReportContent.indicatorSummaryRows([
        _rec(1, IndicatorType.pressure, DateTime(2026, 10, 20, 8), 130, 85),
        _rec(2, IndicatorType.pressure, DateTime(2026, 10, 21, 8), 120, 80),
        _rec(3, IndicatorType.pressure, DateTime(2026, 10, 22, 8), 125, 86),
        _rec(4, IndicatorType.glucose, DateTime(2026, 10, 21, 8), 100),
        _rec(5, IndicatorType.glucose, DateTime(2026, 10, 22, 7), 105.5),
      ]);
      expect(rows[0], [
        'Pressão Arterial',
        '125/86 mmHg',
        '22/10/2026 às 08:00',
        '120/80 mmHg',
        '130/86 mmHg',
        '125/83.7 mmHg',
        '3',
      ]);
      expect(rows[1], [
        'Glicemia',
        '105.5 mg/dL',
        '22/10/2026 às 07:00',
        '100 mg/dL',
        '105.5 mg/dL',
        '102.8 mg/dL',
        '2',
      ]);
    });
  });

  group('Validação', () {
    IndicatorFormErrors validate(
      IndicatorType type, {
      String value = '',
      String diastolic = '',
      DateTime? at,
    }) => validateIndicatorForm(
      type: type,
      valueText: value,
      diastolicText: diastolic,
      dateTime: at,
      now: now,
    );

    test('Formulário vazio', () {
      final e = validate(IndicatorType.glucose);
      expect(e.isValid, isFalse);
      expect(e.value, 'Informe o valor.');
      expect(e.dateTime, 'Informe a data e hora.');
      expect(e.diastolic, isNull);
    });

    test('Pressão vazia: sistólica e diastólica separadamente', () {
      final e = validate(IndicatorType.pressure);
      expect(e.value, 'Informe a sistólica.');
      expect(e.diastolic, 'Informe a diastólica.');
    });

    test('Valores inválidos', () {
      for (final text in ['abc', '12a', '-5', '1e3', '3.', ',5', '1.2.3']) {
        expect(
          validate(IndicatorType.weight, value: text, at: now).value,
          'Digite um número válido.',
          reason: text,
        );
      }
      expect(
        validate(IndicatorType.weight, value: '0', at: now).value,
        'O valor deve ser maior que zero.',
      );
    });

    test('Aceita ponto ou vírgula decimal', () {
      expect(parseMeasurement('36,5'), 36.5);
      expect(parseMeasurement(' 72.5 '), 72.5);
      expect(
        validate(IndicatorType.temperature, value: '36,5', at: now).isValid,
        isTrue,
      );
    });

    test('Pressão: só estrutura, sem relação entre sistólica e diastólica', () {
      // Os valores são registrados como informados (sem regra clínica).
      for (final (systolic, diastolic) in [('80', '120'), ('120', '120')]) {
        expect(
          validate(
            IndicatorType.pressure,
            value: systolic,
            diastolic: diastolic,
            at: now,
          ).isValid,
          isTrue,
          reason: '$systolic/$diastolic',
        );
      }
      expect(
        validate(
          IndicatorType.pressure,
          value: '120',
          diastolic: 'x',
          at: now,
        ).diastolic,
        'Digite um número válido.',
      );
      expect(
        validate(
          IndicatorType.pressure,
          value: '120',
          diastolic: '80',
          at: now,
        ).isValid,
        isTrue,
      );
    });

    test('Data e hora no futuro', () {
      expect(
        validate(
          IndicatorType.glucose,
          value: '100',
          at: now.add(const Duration(minutes: 1)),
        ).dateTime,
        'A data e hora não pode estar no futuro.',
      );
    });
  });
}
