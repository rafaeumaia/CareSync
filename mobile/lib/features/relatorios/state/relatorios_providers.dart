import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/paciente_scoped.dart';
import '../../../core/pdf/generated_pdf.dart';
import '../../../core/session/current_user.dart';
import '../../alimentacao/state/alimentacao_providers.dart';
import '../../consultas/state/consultas_providers.dart';
import '../../indicadores/state/indicadores_providers.dart';
import '../../medicacoes/state/medicacoes_providers.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../data/health_report_data_source.dart';
import '../data/health_report_pdf_builder.dart';
import '../data/health_report_service.dart';
import '../data/relatorio_repository.dart';
import '../domain/health_report.dart';
import '../domain/relatorio.dart';

/// Relatórios gerados na sessão, por pessoa cuidada. Trocar pela
/// implementação HTTP quando a API Django existir.
final relatorioRepositoriesProvider =
    Provider<PacienteScoped<RelatorioRepository>>(
      (ref) => accountScopedStore(ref, (_) => InMemoryRelatorioRepository()),
    );

/// Relatórios da pessoa cuidada ativa.
final relatorioRepositoryProvider = Provider<RelatorioRepository>(
  (ref) => ref
      .watch(relatorioRepositoriesProvider)
      .of(ref.watch(pacienteAtivoIdProvider)),
);

/// De onde vêm os dados dos relatórios: hoje, os repositórios do app — os
/// da pessoa cuidada ativa (todos da mesma pessoa, nunca misturados).
final healthReportDataSourceProvider = Provider<HealthReportDataSource>(
  (ref) => AppHealthReportDataSource(
    indicadores: ref.watch(indicadoresRepositoryProvider),
    consultas: ref.watch(consultaRepositoryProvider),
    medicacoes: ref.watch(medicacaoRepositoryProvider),
    alimentacao: ref.watch(alimentacaoRepositoryProvider),
    clock: ref.watch(clockProvider),
    paciente: ref.watch(pacienteRepositoryProvider),
    pacienteId: ref.watch(pacienteAtivoIdProvider),
    generatedBy: ref.watch(currentUserProvider).name,
  ),
);

/// Monta os PDFs (guarda as fontes carregadas entre gerações).
final healthReportPdfBuilderProvider = Provider<HealthReportPdfBuilder>(
  (ref) => HealthReportPdfBuilder(),
);

final healthReportServiceProvider = Provider<HealthReportService>(
  (ref) => HealthReportService(
    dataSource: ref.watch(healthReportDataSourceProvider),
    builder: ref.watch(healthReportPdfBuilderProvider),
  ),
);

/// Um relatório recém-gerado e o seu PDF.
class GeneratedReport {
  const GeneratedReport({required this.relatorio, required this.pdf});

  final RelatorioGerado relatorio;
  final GeneratedPdf pdf;
}

/// Relatórios gerados na sessão, do mais recente para o mais antigo.
final relatoriosProvider =
    AsyncNotifierProvider<RelatoriosNotifier, List<RelatorioGerado>>(
      RelatoriosNotifier.new,
    );

class RelatoriosNotifier extends AsyncNotifier<List<RelatorioGerado>> {
  @override
  Future<List<RelatorioGerado>> build() =>
      ref.watch(relatorioRepositoryProvider).fetchAll();

  /// Gera o PDF de [request], guarda-o na lista e o devolve. É o único
  /// caminho de geração do app (Relatórios e Indicadores).
  ///
  /// O serviço (dados) e a lista (onde guardar) são lidos juntos, no início:
  /// pertencem à mesma pessoa mesmo que a seleção mude durante a geração.
  Future<GeneratedReport> generate(HealthReportRequest request) async {
    final service = ref.read(healthReportServiceProvider);
    final repository = ref.read(relatorioRepositoryProvider);
    final result = await service.generate(request);
    final relatorio = await repository.add(
      request: request,
      generatedAt: result.generatedAt,
      pdf: result.pdf,
    );
    state = AsyncData([relatorio, ...?state.value]);
    return GeneratedReport(relatorio: relatorio, pdf: result.pdf);
  }

  /// O PDF de um relatório da lista.
  Future<GeneratedPdf> pdfFor(int id) =>
      ref.read(relatorioRepositoryProvider).fetchPdf(id);
}
