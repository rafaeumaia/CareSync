import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/pdf/generated_pdf.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/utils/date_formatters.dart';
import 'package:caresync/features/alimentacao/domain/hidratacao.dart';
import 'package:caresync/features/alimentacao/domain/refeicao.dart';
import 'package:caresync/features/consultas/domain/consulta.dart';
import 'package:caresync/features/indicadores/domain/indicador.dart';
import 'package:caresync/features/medicacoes/domain/medicacao.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';
import 'package:caresync/features/relatorios/data/health_report_content.dart';
import 'package:caresync/features/relatorios/data/health_report_data_source.dart';
import 'package:caresync/features/relatorios/data/health_report_pdf_builder.dart';
import 'package:caresync/features/relatorios/data/health_report_service.dart';
import 'package:caresync/features/relatorios/data/relatorio_repository.dart';
import 'package:caresync/features/relatorios/domain/health_report.dart';
import 'package:caresync/features/relatorios/domain/relatorio.dart';
import 'package:caresync/features/relatorios/state/relatorios_providers.dart';

import '../../../helpers/fake_alimentacao_repository.dart';
import '../../../helpers/fake_consulta_repository.dart';
import '../../../helpers/fake_indicadores_repository.dart';
import '../../../helpers/fake_medicacao_repository.dart';
import '../../../helpers/fake_pdf.dart';
import '../../../helpers/fake_session.dart';

final _now = DateTime(2026, 11, 10, 14, 5);
final _today = DateTime(2026, 11, 10);

IndicatorRecord _pressure(int id, DateTime at, double sys, double dia) =>
    IndicatorRecord(
      id: id,
      type: IndicatorType.pressure,
      measuredAt: at,
      systolic: sys,
      diastolic: dia,
    );

IndicatorRecord _glucose(int id, DateTime at, double value) => IndicatorRecord(
  id: id,
  type: IndicatorType.glucose,
  measuredAt: at,
  value: value,
);

Consulta _consulta(int id, DateTime date, [String time = '10:00']) => Consulta(
  id: id,
  doctor: 'Dr. $id',
  specialty: 'Clínica',
  date: date,
  time: time,
  location: 'Local',
);

AppHealthReportDataSource _dataSource({
  List<IndicatorRecord>? indicadores,
  List<Consulta>? consultas,
}) => AppHealthReportDataSource(
  indicadores: FakeIndicadoresRepository(
    records: {'pessoa-1': indicadores ?? demoIndicadoresMaria(_today)},
  ),
  consultas: FakeConsultaRepository(
    consultas: {'pessoa-1': consultas ?? demoConsultasMaria},
  ),
  pacienteId: 'pessoa-1',
  medicacoes: _medicacoesRepo(),
  alimentacao: FakeAlimentacaoRepository(
    today: _today,
    pessoas: {'pessoa-1': demoNutricaoMaria(_today)},
  ),
  clock: () => _now,
  generatedBy: 'Gustavo Werneck',
);

/// Medicamentos de demonstração na pessoa do relatório, com a Losartana
/// já tomada hoje.
FakeMedicacaoRepository _medicacoesRepo() {
  final repo = FakeMedicacaoRepository(
    today: () => _today,
    medicacoes: const {'pessoa-1': demoMedicacoesMaria},
  );
  repo.seedIntake('pessoa-1', 1, scheduleId: 11);
  return repo;
}

final _all = SecaoRelatorio.values.toSet();

DoseMedicacao _dose(int scheduleId, String time, {bool taken = false}) =>
    DoseMedicacao(
      scheduleId: scheduleId,
      time: time,
      intake: taken
          ? TomadaMedicacao(
              id: scheduleId * 10,
              medicationId: 0,
              scheduleId: scheduleId,
              date: _today,
              scheduledTime: time,
              takenAt: _now,
            )
          : null,
    );

ReportPeriod _period(DateTime start, DateTime end) =>
    ReportPeriod(start: start, end: end);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Pedido e período', () {
    test('Período válido, inválido e dias incluídos', () {
      final p = _period(DateTime(2026, 11, 1), DateTime(2026, 11, 10));
      expect(p.isValid, isTrue);
      expect(p.contains(DateTime(2026, 11, 1)), isTrue);
      expect(p.contains(DateTime(2026, 11, 10, 23, 59)), isTrue);
      expect(p.contains(DateTime(2026, 11, 11)), isFalse);
      expect(p.contains(DateTime(2026, 10, 31, 23, 59)), isFalse);

      // O mesmo dia é válido; a final antes da inicial, não.
      expect(_period(_today, _today).isValid, isTrue);
      expect(
        _period(DateTime(2026, 11, 10), DateTime(2026, 11, 9)).isValid,
        isFalse,
      );

      // O horário é ignorado.
      expect(
        _period(DateTime(2026, 11, 1, 18), DateTime(2026, 11, 1, 8)).isValid,
        isTrue,
      );
      expect(
        ReportPeriod.lastDays(7, _today),
        _period(DateTime(2026, 11, 4), _today),
      );
    });

    test('Pedido sem seção ou com período inválido não é válido', () {
      expect(
        HealthReportRequest(
          period: ReportPeriod.lastDays(7, _today),
          secoes: const {},
        ).isValid,
        isFalse,
      );
      expect(
        HealthReportRequest(
          period: _period(_today, DateTime(2026, 11, 1)),
          secoes: _all,
        ).isValid,
        isFalse,
      );
    });

    test('Título automático e seções sempre na ordem do relatório', () {
      final p = ReportPeriod.lastDays(7, _today);
      expect(
        HealthReportRequest(period: p, secoes: _all).title,
        'Relatório Completo de Saúde',
      );
      expect(
        HealthReportRequest(
          period: p,
          secoes: {SecaoRelatorio.indicadores},
        ).title,
        'Relatório de Indicadores de Saúde',
      );
      final multiple = HealthReportRequest(
        period: p,
        secoes: {SecaoRelatorio.hidratacao, SecaoRelatorio.consultas},
      );
      expect(multiple.title, 'Relatório de Saúde');
      expect(multiple.secoes.toList(), [
        SecaoRelatorio.consultas,
        SecaoRelatorio.hidratacao,
      ]);
    });
  });

  group('AppHealthReportDataSource', () {
    test('Só as seções pedidas, com o período e sem paciente', () async {
      final period = ReportPeriod.lastDays(30, _today);
      final data = await _dataSource().load(
        HealthReportRequest(
          period: period,
          secoes: {SecaoRelatorio.indicadores},
        ),
      );
      expect(data.title, 'Relatório de Indicadores de Saúde');
      expect(data.period, period);
      expect(data.generatedAt, _now);
      expect(data.generatedBy, 'Gustavo Werneck');
      expect(data.patient, isNull);
      expect(data.indicadores, isNotNull);
      expect(data.consultas, isNull);
      expect(data.medicacoes, isNull);
      expect(data.alimentacao, isNull);
      expect(data.hidratacao, isNull);
    });

    test('Indicadores: só as medições do período, em ordem', () async {
      final data =
          await _dataSource(
            indicadores: [
              _glucose(1, DateTime(2026, 11, 10, 8), 109),
              _glucose(2, DateTime(2026, 11, 1, 0, 0), 100), // 1º dia
              _glucose(3, DateTime(2026, 10, 31, 23), 90), // antes
              _glucose(4, DateTime(2026, 11, 11, 8), 95), // depois
              _pressure(5, DateTime(2026, 11, 5, 9), 120, 80),
            ],
          ).load(
            HealthReportRequest(
              period: _period(DateTime(2026, 11, 1), _today),
              secoes: {SecaoRelatorio.indicadores},
            ),
          );
      expect(data.indicadores!.map((r) => r.id), [2, 5, 1]);
    });

    test('Indicadores: o período é pedido à API (from/to)', () async {
      final repo = FakeIndicadoresRepository(
        records: {'pessoa-1': demoIndicadoresMaria(_today)},
      );
      await AppHealthReportDataSource(
        indicadores: repo,
        consultas: FakeConsultaRepository(),
        pacienteId: 'pessoa-1',
        medicacoes: _medicacoesRepo(),
        alimentacao: FakeAlimentacaoRepository(today: _today),
        clock: () => _now,
      ).load(
        HealthReportRequest(
          period: _period(DateTime(2026, 11, 1), _today),
          secoes: {SecaoRelatorio.indicadores},
        ),
      );
      expect(repo.calls, ['list pessoa-1 from=2026-11-01 to=2026-11-10']);
    });

    test('Consultas: só do período, agendadas e realizadas', () async {
      final data =
          await _dataSource(
            consultas: [
              _consulta(1, DateTime(2026, 12, 1)), // fora
              _consulta(2, DateTime(2026, 11, 10)), // hoje: agendada
              _consulta(3, DateTime(2026, 10, 1)), // fora
              _consulta(4, DateTime(2026, 11, 9)),
              _consulta(5, DateTime(2026, 11, 10), '08:00'),
              _consulta(6, DateTime(2026, 11, 20)),
              _consulta(7, DateTime(2026, 11, 2)),
            ],
          ).load(
            HealthReportRequest(
              period: _period(DateTime(2026, 11, 1), DateTime(2026, 11, 30)),
              secoes: {SecaoRelatorio.consultas},
            ),
          );
      expect(data.consultas!.agendadas.map((c) => c.id), [5, 2, 6]);
      expect(data.consultas!.realizadas.map((c) => c.id), [4, 7]);
    });

    test('Período com hoje: medicamentos, refeições e hidratação', () async {
      final data = await _dataSource().load(
        HealthReportRequest(
          period: ReportPeriod.lastDays(7, _today),
          secoes: _all,
        ),
      );
      expect(data.medicacoes!.medicacoes.map((m) => m.name), [
        'Losartana',
        'Metformina',
        'Sinvastatina',
      ]);
      expect(data.medicacoes!.statusDate, _today);
      // Situação por dose, vinda de `today`.
      expect(data.medicacoes!.doses[1]!.single.taken, isTrue);
      expect(data.medicacoes!.doses[2]!.map((d) => d.taken), [false, false]);
      expect(data.alimentacao!.inPeriod, isTrue);
      expect(data.alimentacao!.value, hasLength(4));
      expect(data.hidratacao!.value!.consumedMl, 1200);
    });

    test('Alimentação e hidratação: uma chamada a today/ da pessoa', () async {
      final repo = FakeAlimentacaoRepository(
        today: _today,
        pessoas: {'pessoa-1': demoNutricaoMaria(_today)},
      );
      AppHealthReportDataSource source(String? pacienteId) =>
          AppHealthReportDataSource(
            indicadores: FakeIndicadoresRepository(),
            consultas: FakeConsultaRepository(),
            pacienteId: pacienteId,
            medicacoes: _medicacoesRepo(),
            alimentacao: repo,
            clock: () => _now,
          );
      final request = HealthReportRequest(
        period: ReportPeriod.lastDays(7, _today),
        secoes: {SecaoRelatorio.alimentacao, SecaoRelatorio.hidratacao},
      );
      final data = await source('pessoa-1').load(request);
      expect(repo.calls, ['today pessoa-1']);
      expect(data.alimentacao!.value!.map((r) => r.completed), [
        true,
        true,
        false,
        false,
      ]);

      // Sem pessoa ativa: nada é pedido e nada é inventado.
      final vazio = await source(null).load(request);
      expect(repo.calls, hasLength(1));
      expect(vazio.alimentacao!.value, isEmpty);
      expect(vazio.hidratacao!.value!.consumedMl, 0);
    });

    test('Período sem hoje: nada de refeições/hidratação inventadas', () async {
      final data = await _dataSource().load(
        HealthReportRequest(
          period: _period(DateTime(2026, 10, 1), DateTime(2026, 10, 31)),
          secoes: _all,
        ),
      );
      expect(data.medicacoes!.medicacoes, hasLength(3));
      expect(data.medicacoes!.statusDate, isNull);
      expect(data.medicacoes!.doses, isEmpty);
      expect(data.alimentacao!.inPeriod, isFalse);
      expect(data.alimentacao!.date, _today);
      expect(data.hidratacao!.inPeriod, isFalse);
    });
  });

  group('HealthReportContent', () {
    test('Identificação com período; paciente só quando existe', () {
      final period = _period(DateTime(2026, 11, 1), _today);
      final data = HealthReportData(
        title: 'X',
        period: period,
        generatedAt: _now,
        generatedBy: 'Gustavo Werneck',
        indicadores: const [],
        hidratacao: TodayOnlySection(date: _today),
      );
      expect(HealthReportContent.identification(data), [
        ('Período', '01/11/2026 a 10/11/2026'),
        ('Gerado por', 'Gustavo Werneck'),
        ('Gerado em', '10/11/2026 às 14:05'),
        ('Conteúdo', 'Indicadores de saúde, Hidratação'),
      ]);

      final withPatient = HealthReportData(
        title: 'X',
        period: period,
        generatedAt: _now,
        patient: const ReportPatient(
          name: 'Maria',
          details: {'Idade': '78 anos'},
        ),
        consultas: const ConsultasReportSection(agendadas: [], realizadas: []),
      );
      expect(HealthReportContent.identification(withPatient).take(2), [
        ('Paciente', 'Maria'),
        ('Idade', '78 anos'),
      ]);
    });

    test('Resumo dos indicadores: última, mínima, máxima, média e total', () {
      final rows = HealthReportContent.indicatorSummaryRows([
        _pressure(1, DateTime(2026, 11, 8, 8), 130, 85),
        _pressure(2, DateTime(2026, 11, 9, 8), 120, 80),
        _pressure(3, DateTime(2026, 11, 10, 8), 125, 86),
        _glucose(4, DateTime(2026, 11, 9, 8), 100),
        _glucose(5, DateTime(2026, 11, 10, 7, 30), 105),
      ]);
      expect(rows, [
        [
          'Pressão Arterial',
          '125/86 mmHg',
          '10/11/2026 às 08:00',
          '120/80 mmHg',
          '130/86 mmHg',
          '125/83.7 mmHg',
          '3',
        ],
        [
          'Glicemia',
          '105 mg/dL',
          '10/11/2026 às 07:30',
          '100 mg/dL',
          '105 mg/dL',
          '102.5 mg/dL',
          '2',
        ],
      ]);
    });

    test('Medições detalhadas: da mais recente para a mais antiga', () {
      final rows = HealthReportContent.indicatorDetailRows([
        _glucose(1, DateTime(2026, 11, 9, 8), 100),
        _pressure(2, DateTime(2026, 11, 10, 8), 126, 80),
      ]);
      expect(rows, [
        ['10/11/2026 às 08:00', 'Pressão Arterial', '126/80 mmHg'],
        ['09/11/2026 às 08:00', 'Glicemia', '100 mg/dL'],
      ]);
    });

    test('Consultas, medicamentos (com e sem "Hoje"), refeições, água', () {
      expect(
        HealthReportContent.consultaRows([
          Consulta(
            id: 1,
            doctor: 'Dr. Carlos Silva',
            specialty: 'Cardiologia',
            date: DateTime(2025, 10, 25),
            time: '',
            location: '',
            notes: '  ',
          ),
        ]),
        [
          ['25/10/2025', '—', 'Dr. Carlos Silva', 'Cardiologia', '—', '—'],
        ],
      );

      final withToday = MedicacoesReportSection(
        medicacoes: demoMedicacoesMaria,
        statusDate: _today,
        doses: {
          1: [_dose(11, '08:00', taken: true)],
          2: [_dose(21, '08:00', taken: true), _dose(22, '20:00')],
          3: [_dose(31, '21:00')],
        },
      );
      expect(HealthReportContent.medicacaoHeaders(withToday).last, 'Hoje');
      expect(HealthReportContent.medicacaoRows(withToday), [
        ['Losartana', '50mg', 'Diariamente', '08:00', 'Tomado'],
        ['Metformina', '850mg', '2x ao dia', '08:00, 20:00', '1 de 2 doses'],
        ['Sinvastatina', '20mg', 'Diariamente', '21:00', 'Pendente'],
      ]);
      final withoutToday = MedicacoesReportSection(
        medicacoes: demoMedicacoesMaria,
      );
      expect(
        HealthReportContent.medicacaoHeaders(withoutToday),
        isNot(contains('Hoje')),
      );
      expect(HealthReportContent.medicacaoRows(withoutToday).first, [
        'Losartana',
        '50mg',
        'Diariamente',
        '08:00',
      ]);
      expect(
        HealthReportContent.medicacoesScope(withoutToday),
        contains('não inclui o histórico'),
      );

      expect(
        HealthReportContent.refeicaoRows([
          Refeicao(
            item: const ItemPlanoAlimentar(
              id: 1,
              tipo: TipoRefeicao.cafeDaManha,
              name: 'Café da manhã',
              time: '07:00',
              description: 'Leite + pão integral + fruta',
            ),
            registro: RegistroRefeicao(
              id: 9,
              mealPlanItemId: 1,
              date: _today,
              name: 'Café da manhã',
            ),
          ),
        ]),
        [
          [
            'Café da manhã',
            '07:00',
            'Leite + pão integral + fruta',
            'Confirmada',
          ],
        ],
      );
      expect(
        HealthReportContent.hydration(
          const Hidratacao(
            goalMl: 2000,
            consumedMl: 1200,
            remainingMl: 800,
            progressPercent: 60,
          ),
        ),
        '1200 ml de 2000 ml (60% da meta diária)',
      );
      // Acima da meta: total real, percentual da API (até 100).
      expect(
        HealthReportContent.hydration(
          const Hidratacao(
            goalMl: 2000,
            consumedMl: 2600,
            remainingMl: 0,
            progressPercent: 100,
          ),
        ),
        '2600 ml de 2000 ml (100% da meta diária)',
      );
      expect(
        HealthReportContent.todayOnlyOutOfPeriod(_today),
        contains('(10/11/2026), que está fora do período'),
      );
    });
  });

  group('HealthReportPdfBuilder', () {
    final builder = HealthReportPdfBuilder();

    test('PDF válido com todas as seções', () async {
      final data = await _dataSource().load(
        HealthReportRequest(
          period: ReportPeriod.lastDays(30, _today),
          secoes: _all,
        ),
      );
      expect(isPdf(await builder.build(data)), isTrue);
    });

    test('PDF válido sem dados e com hoje fora do período', () async {
      final data = await _dataSource(indicadores: const [], consultas: const [])
          .load(
            HealthReportRequest(
              period: _period(DateTime(2026, 1, 1), DateTime(2026, 1, 31)),
              secoes: _all,
            ),
          );
      expect(isPdf(await builder.build(data)), isTrue);
    });

    test('Muitas medições quebram em várias páginas', () async {
      final records = [
        for (var i = 0; i < 300; i++)
          _glucose(
            i,
            DateTime(2026, 11, 10, 8).subtract(Duration(hours: i)),
            100 + (i % 20).toDouble(),
          ),
      ];
      HealthReportData data(List<IndicatorRecord> r) => HealthReportData(
        title: 'X',
        period: ReportPeriod.lastDays(30, _today),
        generatedAt: _now,
        indicadores: r,
      );
      final small = await builder.build(data(records.take(3).toList()));
      final large = await builder.build(data(records));
      expect(isPdf(large), isTrue);
      expect(large.length, greaterThan(small.length));
    });
  });

  group('HealthReportService', () {
    final service = HealthReportService(
      dataSource: _dataSource(),
      builder: HealthReportPdfBuilder(),
    );

    test('Gera o PDF com o nome do título e a data', () async {
      final result = await service.generate(
        HealthReportRequest(
          period: ReportPeriod.lastDays(7, _today),
          secoes: {SecaoRelatorio.alimentacao, SecaoRelatorio.hidratacao},
        ),
      );
      expect(result.generatedAt, _now);
      expect(result.pdf.fileName, 'relatorio-de-saude-2026-11-10.pdf');
      expect(isPdf(result.pdf.bytes), isTrue);
    });

    test('Recusa pedido sem seção ou com período inválido', () async {
      await expectLater(
        service.generate(
          HealthReportRequest(
            period: ReportPeriod.lastDays(7, _today),
            secoes: const {},
          ),
        ),
        throwsArgumentError,
      );
      await expectLater(
        service.generate(
          HealthReportRequest(
            period: _period(_today, DateTime(2026, 11, 1)),
            secoes: _all,
          ),
        ),
        throwsArgumentError,
      );
    });
  });

  group('Relatórios da sessão', () {
    test('Repositório: mais recente primeiro e PDF de cada um', () async {
      final repository = InMemoryRelatorioRepository();
      expect(await repository.fetchAll(), isEmpty);
      final pdfA = GeneratedPdf(bytes: _bytes(10), fileName: 'a.pdf');
      final pdfB = GeneratedPdf(bytes: _bytes(20), fileName: 'b.pdf');
      final a = await repository.add(
        request: HealthReportRequest(
          period: ReportPeriod.lastDays(7, _today),
          secoes: {SecaoRelatorio.consultas},
        ),
        generatedAt: _now,
        pdf: pdfA,
      );
      final b = await repository.add(
        request: HealthReportRequest(
          period: ReportPeriod.lastDays(30, _today),
          secoes: _all,
        ),
        generatedAt: _now,
        pdf: pdfB,
      );
      expect((await repository.fetchAll()).map((r) => r.id), [b.id, a.id]);
      expect(a.title, 'Relatório de Consultas');
      expect(a.sizeInBytes, 10);
      expect(a.fileName, 'a.pdf');
      expect(await repository.fetchPdf(b.id), same(pdfB));
      expect(repository.fetchPdf(99), throwsStateError);
    });

    test('Notifier: gerar adiciona à lista com os dados reais', () async {
      final container = ProviderContainer(
        overrides: [
          ...signedIn(),
          clockProvider.overrideWithValue(() => _now),
          healthReportDataSourceProvider.overrideWithValue(_dataSource()),
        ],
      );
      addTearDown(container.dispose);
      // A pessoa ativa vem da lista de pessoas da conta.
      await container.read(pacientesProvider.future);
      expect(await container.read(relatoriosProvider.future), isEmpty);

      final report = await container
          .read(relatoriosProvider.notifier)
          .generate(
            HealthReportRequest(
              period: ReportPeriod.lastDays(7, _today),
              secoes: {SecaoRelatorio.indicadores, SecaoRelatorio.consultas},
            ),
          );
      final list = container.read(relatoriosProvider).value!;
      expect(list.single.id, report.relatorio.id);
      expect(list.single.title, 'Relatório de Saúde');
      expect(list.single.period, ReportPeriod.lastDays(7, _today));
      expect(list.single.generatedAt, _now);
      expect(list.single.sizeInBytes, report.pdf.sizeInBytes);
      expect(
        await container
            .read(relatoriosProvider.notifier)
            .pdfFor(report.relatorio.id),
        same(report.pdf),
      );
    });
  });

  test('Utilitários: nome de arquivo, tamanho, data por extenso, filtros', () {
    expect(
      pdfFileName('Relatório de Medicamentos', DateTime(2025, 1, 5)),
      'relatorio-de-medicamentos-2025-01-05.pdf',
    );
    expect(
      pdfFileName('***', DateTime(2025, 1, 5)),
      'relatorio-2025-01-05.pdf',
    );
    expect(formatFileSize((2.3 * 1024 * 1024).round()), '2.3 MB');
    expect(formatFileSize(856 * 1024), '856 KB');
    expect(formatFileSize(512), '512 B');
    expect(formatLongDate(DateTime(2025, 3, 5)), '05 de março de 2025');

    RelatorioGerado relatorio(Set<SecaoRelatorio> secoes) => RelatorioGerado(
      id: 1,
      title: 'X',
      period: ReportPeriod.lastDays(7, _today),
      secoes: secoes,
      generatedAt: _now,
      fileName: 'x.pdf',
      sizeInBytes: 1,
    );
    final saude = relatorio({SecaoRelatorio.medicacoes});
    final comida = relatorio({SecaoRelatorio.hidratacao});
    final ambos = relatorio(_all);
    expect(FiltroRelatorio.saude.inclui(saude), isTrue);
    expect(FiltroRelatorio.saude.inclui(comida), isFalse);
    expect(FiltroRelatorio.alimentacao.inclui(comida), isTrue);
    expect(FiltroRelatorio.alimentacao.inclui(saude), isFalse);
    expect(FiltroRelatorio.saude.inclui(ambos), isTrue);
    expect(FiltroRelatorio.alimentacao.inclui(ambos), isTrue);
    expect(FiltroRelatorio.todos.inclui(saude), isTrue);
  });
}

Uint8List _bytes(int n) => Uint8List(n);
