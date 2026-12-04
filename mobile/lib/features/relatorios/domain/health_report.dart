import '../../pacientes/domain/paciente.dart' show formatApiDate;

/// Seções de um relatório, na ordem do documento, com os valores da API
/// (`ReportSection` no backend).
enum SecaoRelatorio {
  indicadores('indicadores', 'Indicadores de saúde', 'Indicadores de Saúde'),
  consultas('consultas', 'Consultas', 'Consultas'),
  medicacoes('medicamentos', 'Medicamentos', 'Medicamentos'),
  alimentacao('alimentacao', 'Alimentação', 'Alimentação'),
  hidratacao('hidratacao', 'Hidratação', 'Hidratação');

  const SecaoRelatorio(this.apiValue, this.label, this.titleLabel);

  /// Valor enviado e recebido da API.
  final String apiValue;

  /// Nome da seção (formulário e badges).
  final String label;

  /// Nome usado no título do relatório ("Relatório de Indicadores de
  /// Saúde").
  final String titleLabel;

  /// Seção vinda da API. Valor fora do contrato é erro.
  static SecaoRelatorio fromApi(String value) => values.firstWhere(
    (s) => s.apiValue == value,
    orElse: () => throw FormatException('Seção de relatório inválida', value),
  );
}

/// Período do relatório: de [start] a [end], dias inteiros (inclusive),
/// no fuso da pessoa cuidada.
class ReportPeriod {
  ReportPeriod({required DateTime start, required DateTime end})
    : start = DateTime(start.year, start.month, start.day),
      end = DateTime(end.year, end.month, end.day);

  /// Os [days] dias que terminam em [today] (inclui hoje).
  factory ReportPeriod.lastDays(int days, DateTime today) => ReportPeriod(
    start: DateTime(today.year, today.month, today.day - (days - 1)),
    end: today,
  );

  /// Limite da API (`REPORT_MAX_DAYS`, padrão 366): a geração é síncrona.
  static const maxDays = 366;

  final DateTime start;
  final DateTime end;

  /// Dias do período, contando o primeiro e o último.
  int get days =>
      DateTime.utc(
        end.year,
        end.month,
        end.day,
      ).difference(DateTime.utc(start.year, start.month, start.day)).inDays +
      1;

  /// A data final não pode ser anterior à inicial.
  bool get isOrdered => !end.isBefore(start);

  /// Ordenado e dentro do limite da API.
  bool get isValid => isOrdered && days <= maxDays;

  @override
  bool operator ==(Object other) =>
      other is ReportPeriod && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// Título automático a partir das seções: "Relatório Completo de Saúde"
/// com todas, "Relatório de Consultas" com uma só e "Relatório de Saúde"
/// nos demais casos.
String reportTitleFor(Iterable<SecaoRelatorio> secoes) {
  final set = secoes.toSet();
  if (set.length == SecaoRelatorio.values.length) {
    return 'Relatório Completo de Saúde';
  }
  if (set.length == 1) return 'Relatório de ${set.single.titleLabel}';
  return 'Relatório de Saúde';
}

/// O que gerar: período e seções (Relatórios e "Gerar Relatório Completo"
/// em Indicadores).
class HealthReportRequest {
  HealthReportRequest({
    required this.period,
    required Set<SecaoRelatorio> secoes,
  }) : secoes = {
         for (final s in SecaoRelatorio.values)
           if (secoes.contains(s)) s,
       };

  final ReportPeriod period;

  /// Seções pedidas, sempre na ordem de [SecaoRelatorio].
  final Set<SecaoRelatorio> secoes;

  bool get isValid => period.isValid && secoes.isNotEmpty;

  /// Corpo do `POST reports/`: só os campos aceitos pela API (`from`/`to`
  /// inclusivos e os valores das seções).
  Map<String, dynamic> toJson() => {
    'from': formatApiDate(period.start),
    'to': formatApiDate(period.end),
    'sections': [for (final s in secoes) s.apiValue],
  };
}
