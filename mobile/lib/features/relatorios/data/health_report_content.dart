import '../../../core/utils/date_formatters.dart';
import '../../alimentacao/domain/hidratacao.dart';
import '../../alimentacao/domain/refeicao.dart';
import '../../consultas/domain/consulta.dart';
import '../../indicadores/domain/indicador.dart';
import '../../medicacoes/domain/medicacao.dart';
import '../domain/health_report.dart';

/// Textos e tabelas do relatório de saúde, independentes de como o PDF é
/// desenhado. Só formata e resume os dados recebidos: nada é estimado,
/// inventado ou classificado como normal/alterado.
abstract final class HealthReportContent {
  static const empty = '—';

  static String dateTime(DateTime value) =>
      '${formatDdMmYyyy(value)} às ${formatHhMm(value.hour, value.minute)}';

  static String period(ReportPeriod period) =>
      '${formatDdMmYyyy(period.start)} a ${formatDdMmYyyy(period.end)}';

  /// Seções presentes em [data], na ordem do relatório.
  static List<SecaoRelatorio> sections(HealthReportData data) => [
    if (data.indicadores != null) SecaoRelatorio.indicadores,
    if (data.consultas != null) SecaoRelatorio.consultas,
    if (data.medicacoes != null) SecaoRelatorio.medicacoes,
    if (data.alimentacao != null) SecaoRelatorio.alimentacao,
    if (data.hidratacao != null) SecaoRelatorio.hidratacao,
  ];

  /// Linhas do bloco de identificação ("rótulo" → "valor"). O paciente só
  /// aparece se existir.
  static List<(String, String)> identification(HealthReportData data) => [
    if (data.patient case final patient?) ...[
      ('Paciente', patient.name),
      for (final e in patient.details.entries) (e.key, e.value),
    ],
    ('Período', period(data.period)),
    if (data.generatedBy case final by?) ('Gerado por', by),
    ('Gerado em', dateTime(data.generatedAt)),
    ('Conteúdo', sections(data).map((s) => s.label).join(', ')),
  ];

  /// Texto para dados que o app só guarda no dia atual, quando hoje está
  /// fora do período.
  static String todayOnlyOutOfPeriod(DateTime today) =>
      'O CareSync guarda, por enquanto, apenas os registros do dia atual '
      '(${formatDdMmYyyy(today)}), que está fora do período deste relatório.';

  static String todayOnlyScope(TodayOnlySection<Object> section) =>
      section.inPeriod
      ? 'Registros de hoje (${formatDdMmYyyy(section.date)})'
      : 'Sem registros no período';

  // Indicadores ------------------------------------------------------------

  static String indicadoresScope(ReportPeriod p) => 'Medições de ${period(p)}';

  static const indicatorSummaryHeaders = [
    'Indicador',
    'Última medição',
    'Data',
    'Mínima',
    'Máxima',
    'Média',
    'Medições',
  ];

  static String _withUnit(String value, IndicatorType type) =>
      '$value ${type.unit}';

  static String _round1(double value) =>
      formatMeasurement((value * 10).roundToDouble() / 10);

  /// Uma linha por indicador com medições no período. Na pressão arterial,
  /// mínima, máxima e média são calculadas separadamente para a sistólica e
  /// a diastólica.
  static List<List<String>> indicatorSummaryRows(
    List<IndicatorRecord> records,
  ) {
    final rows = <List<String>>[];
    for (final type in IndicatorType.values) {
      final ofType = [
        for (final r in records)
          if (r.type == type) r,
      ];
      if (ofType.isEmpty) continue;
      final latest = latestRecord(ofType, type)!;
      String stat(double Function(Iterable<double>) f, {bool round = false}) {
        String one(Iterable<double> values) {
          final v = f(values);
          return round ? _round1(v) : formatMeasurement(v);
        }

        final main = one(ofType.map((r) => r.mainValue));
        if (type != IndicatorType.pressure) return _withUnit(main, type);
        final diastolic = one(ofType.map((r) => r.diastolic!));
        return _withUnit('$main/$diastolic', type);
      }

      double min(Iterable<double> v) => v.reduce((a, b) => a < b ? a : b);
      double max(Iterable<double> v) => v.reduce((a, b) => a > b ? a : b);
      double avg(Iterable<double> v) => v.reduce((a, b) => a + b) / v.length;

      rows.add([
        type.label,
        _withUnit(latest.formattedValue, type),
        dateTime(latest.measuredAt),
        stat(min),
        stat(max),
        stat(avg, round: true),
        '${ofType.length}',
      ]);
    }
    return rows;
  }

  static const indicatorDetailHeaders = ['Data e hora', 'Indicador', 'Valor'];

  /// Todas as medições do período, da mais recente para a mais antiga.
  static List<List<String>> indicatorDetailRows(List<IndicatorRecord> records) {
    final sorted = [...records]
      ..sort((a, b) => b.measuredAt.compareTo(a.measuredAt));
    return [
      for (final r in sorted)
        [
          dateTime(r.measuredAt),
          r.type.label,
          _withUnit(r.formattedValue, r.type),
        ],
    ];
  }

  // Consultas --------------------------------------------------------------

  static const consultasScope = 'Consultas marcadas para dias do período';

  static const consultaHeaders = [
    'Data',
    'Horário',
    'Médico',
    'Especialidade',
    'Local',
    'Observações',
  ];

  static List<List<String>> consultaRows(List<Consulta> consultas) => [
    for (final c in consultas)
      [
        formatDdMmYyyy(c.date),
        c.time.isEmpty ? empty : c.time,
        c.doctor,
        c.specialty,
        c.location.isEmpty ? empty : c.location,
        (c.notes == null || c.notes!.trim().isEmpty) ? empty : c.notes!.trim(),
      ],
  ];

  // Medicamentos -----------------------------------------------------------

  static String medicacoesScope(MedicacoesReportSection section) =>
      switch (section.statusDate) {
        final date? =>
          'Medicamentos cadastrados e situação de hoje '
              '(${formatDdMmYyyy(date)})',
        null =>
          'Medicamentos cadastrados atualmente (o relatório ainda não '
              'inclui o histórico de doses por data)',
      };

  static List<String> medicacaoHeaders(MedicacoesReportSection section) => [
    'Medicamento',
    'Dosagem',
    'Frequência',
    'Horário',
    if (section.statusDate != null) 'Hoje',
  ];

  static List<List<String>> medicacaoRows(MedicacoesReportSection section) => [
    for (final m in section.medicacoes)
      [
        m.name,
        m.dosage,
        m.frequency.label,
        m.schedules.isEmpty
            ? '—'
            : [for (final s in m.schedules) s.label].join(', '),
        if (section.statusDate != null) _todayStatus(section.doses[m.id]),
      ],
  ];

  /// Situação das doses de hoje: cada dose tem o próprio estado.
  static String _todayStatus(List<DoseMedicacao>? doses) {
    if (doses == null || doses.isEmpty) return '—';
    final taken = doses.where((d) => d.taken).length;
    if (taken == doses.length) return 'Tomado';
    if (taken == 0) return 'Pendente';
    return '$taken de ${doses.length} doses';
  }

  // Alimentação e hidratação -----------------------------------------------

  /// Total real (pode passar da meta) e o percentual da API (até 100%).
  static String hydration(Hidratacao h) => h.goalMl <= 0
      ? '${h.consumedMl} ml'
      : '${h.consumedMl} ml de ${h.goalMl} ml '
            '(${h.progressPercent}% da meta diária)';

  static const refeicaoHeaders = [
    'Refeição',
    'Horário',
    'Descrição',
    'Situação',
  ];

  static List<List<String>> refeicaoRows(List<Refeicao> refeicoes) => [
    for (final r in refeicoes)
      [r.name, r.time, r.description, r.completed ? 'Confirmada' : 'Pendente'],
  ];
}
