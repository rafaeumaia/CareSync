import '../../alimentacao/data/alimentacao_repository.dart';
import '../../alimentacao/domain/alimentacao_hoje.dart';
import '../../alimentacao/domain/hidratacao.dart';
import '../../consultas/data/consulta_repository.dart';
import '../../consultas/domain/consulta.dart';
import '../../indicadores/data/indicadores_repository.dart';
import '../../indicadores/domain/indicador.dart';
import '../../../core/utils/date_formatters.dart';
import '../../medicacoes/data/medicacao_repository.dart';
import '../../pacientes/data/paciente_repository.dart';
import '../../pacientes/domain/paciente.dart';
import '../domain/health_report.dart';

/// Reúne os dados de um relatório.
///
/// Hoje os dados vêm dos repositórios do app ([AppHealthReportDataSource]);
/// quando a API Django existir, outra implementação poderá buscá-los
/// prontos de um endpoint, sem mudar o PDF.
abstract interface class HealthReportDataSource {
  Future<HealthReportData> load(HealthReportRequest request);
}

/// Dados atuais do app no período pedido, sem nada inventado:
/// - indicadores: medições do período (filtradas pela API, no fuso da
///   pessoa cuidada);
/// - consultas: as marcadas para dias do período, separadas em agendadas
///   (de hoje em diante) e realizadas;
/// - medicamentos: os ativos (o relatório ainda não lê o histórico de doses), com
///   a situação de hoje quando hoje está no período;
/// - alimentação e hidratação: só o dia atual (`nutrition/today/` da API,
///   uma chamada para as duas seções), e apenas se hoje estiver no período.
///   O histórico virá da futura integração com a API de relatórios.
///
/// Todos os repositórios recebidos são da mesma pessoa cuidada; a
/// identificação dela vem de [paciente] ([pacienteId], a mesma fonte do
/// Perfil), só com os campos preenchidos.
class AppHealthReportDataSource implements HealthReportDataSource {
  AppHealthReportDataSource({
    required this.indicadores,
    required this.consultas,
    required this.medicacoes,
    required this.alimentacao,
    required this.clock,
    this.paciente,
    this.pacienteId,
    this.generatedBy,
  });

  final IndicadoresRepository indicadores;
  final ConsultaRepository consultas;
  final MedicacaoRepository medicacoes;
  final AlimentacaoRepository alimentacao;
  final DateTime Function() clock;
  final PacienteRepository? paciente;
  final String? pacienteId;
  final String? generatedBy;

  @override
  Future<HealthReportData> load(HealthReportRequest request) async {
    final now = clock();
    final today = DateTime(now.year, now.month, now.day);
    final period = request.period;
    final todayInPeriod = period.contains(today);
    bool wants(SecaoRelatorio secao) => request.secoes.contains(secao);

    ConsultasReportSection? consultasSection;
    if (wants(SecaoRelatorio.consultas)) {
      // Sem pessoa ativa não há consultas (e nada é pedido à API).
      final id = pacienteId;
      final inPeriod = [
        if (id != null)
          for (final c in await consultas.list(id))
            if (period.contains(c.date)) c,
      ];
      int byDate(Consulta a, Consulta b) {
        final byDay = a.date.compareTo(b.date);
        return byDay != 0 ? byDay : a.time.compareTo(b.time);
      }

      consultasSection = ConsultasReportSection(
        agendadas: [
          for (final c in inPeriod)
            if (c.isUpcoming(today)) c,
        ]..sort(byDate),
        realizadas: [
          for (final c in inPeriod)
            if (!c.isUpcoming(today)) c,
        ]..sort((a, b) => byDate(b, a)),
      );
    }

    // Uma chamada para as duas seções; sem pessoa ativa, nada é pedido.
    final wantsToday =
        todayInPeriod &&
        (wants(SecaoRelatorio.alimentacao) || wants(SecaoRelatorio.hidratacao));
    final id = pacienteId;
    final AlimentacaoHoje? hoje = wantsToday && id != null
        ? await alimentacao.today(id)
        : null;

    return HealthReportData(
      title: request.title,
      period: period,
      generatedAt: now,
      generatedBy: generatedBy,
      patient: await _patient(today),
      indicadores: wants(SecaoRelatorio.indicadores)
          ? await _indicadores(period)
          : null,
      consultas: consultasSection,
      medicacoes: wants(SecaoRelatorio.medicacoes)
          ? await _medicacoes(todayInPeriod ? today : null)
          : null,
      alimentacao: wants(SecaoRelatorio.alimentacao)
          ? TodayOnlySection(
              date: today,
              value: todayInPeriod ? hoje?.refeicoes ?? const [] : null,
            )
          : null,
      hidratacao: wants(SecaoRelatorio.hidratacao)
          ? TodayOnlySection(
              date: today,
              value: todayInPeriod ? hoje?.hidratacao ?? _semHidratacao : null,
            )
          : null,
    );
  }
}

/// Sem pessoa ativa: nenhum registro de água e nenhuma meta.
const _semHidratacao = Hidratacao(
  goalMl: 0,
  consumedMl: 0,
  remainingMl: 0,
  progressPercent: 0,
);

extension on AppHealthReportDataSource {
  /// Medições do período (a API filtra por `from`/`to`), em ordem
  /// cronológica. Sem pessoa ativa, nenhuma (e nada é pedido à API).
  Future<List<IndicatorRecord>> _indicadores(ReportPeriod period) async {
    final id = pacienteId;
    if (id == null) return const [];
    final records = await indicadores.list(
      id,
      from: period.start,
      to: period.end,
    );
    return [...records]..sort(compareByMeasuredAt);
  }

  /// Medicamentos ativos da pessoa (API) e, se hoje está no período, as
  /// doses de hoje. Sem pessoa ativa, nenhum (e nada é pedido à API).
  Future<MedicacoesReportSection> _medicacoes(DateTime? statusDate) async {
    final id = pacienteId;
    if (id == null) {
      return MedicacoesReportSection(
        medicacoes: const [],
        statusDate: statusDate,
      );
    }
    return MedicacoesReportSection(
      medicacoes: await medicacoes.list(id),
      statusDate: statusDate,
      doses: statusDate == null
          ? const {}
          : (await medicacoes.today(id)).byMedication,
    );
  }

  Future<ReportPatient?> _patient(DateTime today) async {
    final repository = paciente;
    final id = pacienteId;
    if (repository == null || id == null) return null;
    final (found, contacts) = await (
      repository.fetch(id),
      repository.listContacts(id),
    ).wait;
    return reportPatientFrom(found, today, contacts: contacts);
  }
}

/// Identificação do paciente para o PDF, só com o que foi informado: sem
/// nome, o bloco é omitido; campos vazios (endereço, observações...) não
/// aparecem.
ReportPatient? reportPatientFrom(
  Paciente paciente,
  DateTime today, {
  List<ContatoEmergencia> contacts = const [],
}) {
  final name = paciente.name.trim();
  if (name.isEmpty) return null;
  final birthDate = paciente.birthDate;
  final age = paciente.ageOn(today);
  final conditions = [
    for (final c in paciente.conditions)
      if (c.trim().isNotEmpty) c.trim(),
  ];
  final contactLines = [
    for (final c in contacts)
      if (c.name.trim().isNotEmpty || c.phone.trim().isNotEmpty)
        [
          c.displayName.trim(),
          c.formattedPhone,
        ].where((s) => s.isNotEmpty).join(' — '),
  ];
  return ReportPatient(
    name: name,
    details: {
      if (age != null) 'Idade': '$age anos',
      if (birthDate != null) 'Data de nascimento': formatDdMmYyyy(birthDate),
      if (paciente.address.trim().isNotEmpty)
        'Endereço': paciente.address.trim(),
      if (conditions.isNotEmpty) 'Condições de saúde': conditions.join(', '),
      if (contactLines.isNotEmpty)
        'Contatos de emergência': contactLines.join('\n'),
      if (paciente.observations.trim().isNotEmpty)
        'Observações médicas': paciente.observations.trim(),
    },
  );
}
