import '../../alimentacao/domain/hidratacao.dart';
import '../../alimentacao/domain/refeicao.dart';
import '../../consultas/domain/consulta.dart';
import '../../indicadores/domain/indicador.dart';
import '../../medicacoes/domain/medicacao.dart';

/// Seções possíveis de um relatório de saúde, na ordem do documento.
enum SecaoRelatorio {
  indicadores('Indicadores de saúde', 'Indicadores de Saúde'),
  consultas('Consultas', 'Consultas'),
  medicacoes('Medicamentos', 'Medicamentos'),
  alimentacao('Alimentação', 'Alimentação'),
  hidratacao('Hidratação', 'Hidratação');

  const SecaoRelatorio(this.label, this.titleLabel);

  /// Nome da seção (formulário, badges e PDF).
  final String label;

  /// Nome usado no título do relatório ("Relatório de Indicadores de
  /// Saúde").
  final String titleLabel;
}

/// Período do relatório: de [start] a [end], dias inteiros (inclusive).
class ReportPeriod {
  ReportPeriod({required DateTime start, required DateTime end})
    : start = DateTime(start.year, start.month, start.day),
      end = DateTime(end.year, end.month, end.day);

  /// Os [days] dias que terminam em [today] (inclui hoje).
  factory ReportPeriod.lastDays(int days, DateTime today) => ReportPeriod(
    start: DateTime(today.year, today.month, today.day - (days - 1)),
    end: today,
  );

  final DateTime start;
  final DateTime end;

  /// A data final não pode ser anterior à inicial.
  bool get isValid => !end.isBefore(start);

  /// Se [moment] cai num dos dias do período.
  bool contains(DateTime moment) =>
      !moment.isBefore(start) &&
      moment.isBefore(DateTime(end.year, end.month, end.day + 1));

  @override
  bool operator ==(Object other) =>
      other is ReportPeriod && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// Título automático a partir das seções: "Relatório Completo de Saúde"
/// com todas, "Relatório de Consultas" com uma só e "Relatório de Saúde"
/// nos demais casos.
String reportTitleFor(Set<SecaoRelatorio> secoes) {
  if (secoes.length == SecaoRelatorio.values.length) {
    return 'Relatório Completo de Saúde';
  }
  if (secoes.length == 1) return 'Relatório de ${secoes.single.titleLabel}';
  return 'Relatório de Saúde';
}

/// O que gerar: período e seções. Qualquer tela pode montar um pedido
/// (Relatórios, "Gerar Relatório Completo" em Indicadores).
class HealthReportRequest {
  HealthReportRequest({
    required this.period,
    required Set<SecaoRelatorio> secoes,
    String? title,
  }) : secoes = {
         for (final s in SecaoRelatorio.values)
           if (secoes.contains(s)) s,
       },
       title = title ?? reportTitleFor(secoes);

  final ReportPeriod period;

  /// Seções pedidas, sempre na ordem de [SecaoRelatorio].
  final Set<SecaoRelatorio> secoes;
  final String title;

  bool get isValid => period.isValid && secoes.isNotEmpty;
}

/// Identificação do paciente/idoso. Ainda não existe no app (Perfil não foi
/// implementado); quando ausente, o PDF omite esse bloco.
class ReportPatient {
  const ReportPatient({required this.name, this.details = const {}});

  final String name;

  /// Outros dados na ordem de exibição (ex.: "Idade" → "78 anos").
  final Map<String, String> details;
}

/// Consultas do período, separadas como nas abas de Consultas.
class ConsultasReportSection {
  const ConsultasReportSection({
    required this.agendadas,
    required this.realizadas,
  });

  /// A partir de hoje, da mais próxima para a mais distante.
  final List<Consulta> agendadas;

  /// Antes de hoje, da mais recente para a mais antiga.
  final List<Consulta> realizadas;
}

/// Medicamentos ativos. O relatório local ainda não lê o histórico de
/// doses por data: a lista é a atual e a situação é a das doses de hoje
/// ([doses], da API), mostrada só quando hoje está no período
/// ([statusDate]).
class MedicacoesReportSection {
  const MedicacoesReportSection({
    required this.medicacoes,
    this.statusDate,
    this.doses = const {},
  });

  final List<Medicacao> medicacoes;
  final DateTime? statusDate;

  /// Doses de hoje por medicamento.
  final Map<int, List<DoseMedicacao>> doses;
}

/// Dados que o app guarda só para o dia atual (refeições, hidratação).
/// [value] é nulo quando hoje ([date]) está fora do período.
class TodayOnlySection<T> {
  const TodayOnlySection({required this.date, this.value});

  final DateTime date;
  final T? value;

  bool get inPeriod => value != null;
}

/// Todos os dados de um relatório, já reunidos. O PDF é montado só a partir
/// daqui; quem reúne os dados (hoje, os repositórios do app; no futuro, a
/// API Django) fica separado. Seções nulas não foram pedidas.
class HealthReportData {
  const HealthReportData({
    required this.title,
    required this.period,
    required this.generatedAt,
    this.generatedBy,
    this.patient,
    this.indicadores,
    this.consultas,
    this.medicacoes,
    this.alimentacao,
    this.hidratacao,
  });

  final String title;
  final ReportPeriod period;
  final DateTime generatedAt;

  /// Nome de quem gerou (o usuário logado).
  final String? generatedBy;
  final ReportPatient? patient;

  /// Medições do período, da mais antiga para a mais recente.
  final List<IndicatorRecord>? indicadores;
  final ConsultasReportSection? consultas;
  final MedicacoesReportSection? medicacoes;
  final TodayOnlySection<List<Refeicao>>? alimentacao;
  final TodayOnlySection<Hidratacao>? hidratacao;
}
