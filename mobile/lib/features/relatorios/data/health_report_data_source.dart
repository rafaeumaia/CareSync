import '../../alimentacao/data/alimentacao_repository.dart';
import '../../consultas/data/consulta_repository.dart';
import '../../consultas/domain/consulta.dart';
import '../../indicadores/data/indicadores_repository.dart';
import '../../medicacoes/data/medicacao_repository.dart';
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
/// - indicadores: medições cuja data cai no período;
/// - consultas: as marcadas para dias do período, separadas em agendadas
///   (de hoje em diante) e realizadas;
/// - medicamentos: os cadastrados (o app não guarda histórico de doses), com
///   a situação de hoje quando hoje está no período;
/// - alimentação e hidratação: o app só guarda o dia atual, então entram
///   apenas se hoje estiver no período.
///
/// A identificação do paciente ainda não existe no app (Perfil), então não
/// é preenchida.
class AppHealthReportDataSource implements HealthReportDataSource {
  AppHealthReportDataSource({
    required this.indicadores,
    required this.consultas,
    required this.medicacoes,
    required this.alimentacao,
    required this.clock,
    this.generatedBy,
  });

  final IndicadoresRepository indicadores;
  final ConsultaRepository consultas;
  final MedicacaoRepository medicacoes;
  final AlimentacaoRepository alimentacao;
  final DateTime Function() clock;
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
      final inPeriod = [
        for (final c in await consultas.fetchAll())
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

    return HealthReportData(
      title: request.title,
      period: period,
      generatedAt: now,
      generatedBy: generatedBy,
      indicadores: wants(SecaoRelatorio.indicadores)
          ? ([
              for (final r in await indicadores.fetchRecords())
                if (period.contains(r.recordedAt)) r,
            ]..sort((a, b) => a.recordedAt.compareTo(b.recordedAt)))
          : null,
      consultas: consultasSection,
      medicacoes: wants(SecaoRelatorio.medicacoes)
          ? MedicacoesReportSection(
              medicacoes: await medicacoes.fetchAll(),
              statusDate: todayInPeriod ? today : null,
            )
          : null,
      alimentacao: wants(SecaoRelatorio.alimentacao)
          ? TodayOnlySection(
              date: today,
              value: todayInPeriod ? await alimentacao.fetchRefeicoes() : null,
            )
          : null,
      hidratacao: wants(SecaoRelatorio.hidratacao)
          ? TodayOnlySection(
              date: today,
              value: todayInPeriod ? await alimentacao.fetchHidratacao() : null,
            )
          : null,
    );
  }
}
