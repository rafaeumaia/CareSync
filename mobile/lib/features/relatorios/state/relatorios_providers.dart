import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/api/api_providers.dart';
import '../../../core/pdf/generated_pdf.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../data/reports_repository.dart';
import '../domain/health_report.dart';
import '../domain/relatorio.dart';

/// Relatórios pela API (`care-recipients/{uuid}/reports/`).
final reportsRepositoryProvider = Provider<ReportsRepository>(
  (ref) => ApiReportsRepository(ref.watch(apiClientProvider)),
);

/// Histórico de relatórios da pessoa cuidada ativa, do servidor (a única
/// fonte: nada é gerado nem guardado localmente).
///
/// `null`: sem pessoa ativa (nada é pedido à API). Trocar a pessoa recria o
/// notifier: respostas pendentes da anterior são descartadas. Liberado ao
/// sair da tela (a próxima abertura busca de novo).
final relatoriosProvider =
    AsyncNotifierProvider.autoDispose<
      RelatoriosNotifier,
      List<RelatorioGerado>?
    >(RelatoriosNotifier.new, retry: _semRepeticao);

Duration? _semRepeticao(int retryCount, Object error) => null;

/// Geração pedida sem pessoa cuidada ativa (as telas impedem antes).
class SemPacienteRelatorioException implements Exception {
  const SemPacienteRelatorioException();

  static const message =
      'Cadastre ou selecione uma pessoa cuidada para gerar relatórios.';

  @override
  String toString() => message;
}

/// O relatório não existe mais no servidor (404 no detalhe/download).
const relatorioIndisponivelMessage =
    'Este relatório não está mais disponível. A lista foi atualizada.';

class RelatoriosNotifier extends AsyncNotifier<List<RelatorioGerado>?> {
  /// Pessoa destes dados (fixa: trocar a pessoa recria o notifier).
  String? _pacienteId;

  @override
  Future<List<RelatorioGerado>?> build() {
    final pacienteId = ref.watch(pacienteAtivoIdProvider);
    _pacienteId = pacienteId;
    if (pacienteId == null) return Future.value(null);
    return ref.watch(reportsRepositoryProvider).list(pacienteId);
  }

  /// Busca de novo (ex.: "Tentar novamente").
  void reload() => ref.invalidateSelf();

  bool _isCurrent(String pacienteId) =>
      ref.mounted &&
      _pacienteId == pacienteId &&
      ref.read(pacienteAtivoIdProvider) == pacienteId;

  /// Gera no servidor um relatório de [pacienteId] (a pessoa em que o
  /// pedido foi feito, mesmo que a ativa mude antes da resposta) e o põe no
  /// topo do histórico, se a lista ainda for dessa pessoa. Lança
  /// `ApiException`; a lista não muda com erro.
  Future<RelatorioGerado> gerar(
    String pacienteId,
    HealthReportRequest request,
  ) async {
    final repository = ref.read(reportsRepositoryProvider);
    final relatorio = await repository.create(pacienteId, request);
    final current = _isCurrent(pacienteId) ? state.value : null;
    if (current != null) {
      state = AsyncData([
        relatorio,
        for (final r in current)
          if (r.id != relatorio.id) r,
      ]);
    }
    return relatorio;
  }

  /// Relatórios com exclusão em andamento: toques repetidos não geram
  /// pedidos duplicados.
  final _deleting = <int>{};

  /// Exclui [relatorio] (de [pacienteId]) no servidor e o tira da lista.
  /// Devolve `false` se a exclusão dele já está em andamento. 404 (já
  /// excluído, por exemplo por outro cuidador): sai da lista do mesmo jeito
  /// e o erro é repassado. Outros erros: a lista não muda.
  Future<bool> excluir(String pacienteId, RelatorioGerado relatorio) async {
    if (!_deleting.add(relatorio.id)) return false;
    try {
      await ref
          .read(reportsRepositoryProvider)
          .delete(pacienteId, relatorio.id);
      _remove(pacienteId, relatorio.id);
      return true;
    } on NotFoundException {
      _remove(pacienteId, relatorio.id);
      rethrow;
    } finally {
      _deleting.remove(relatorio.id);
    }
  }

  void _remove(String pacienteId, int id) {
    final current = _isCurrent(pacienteId) ? state.value : null;
    if (current != null) {
      state = AsyncData([
        for (final r in current)
          if (r.id != id) r,
      ]);
    }
  }

  /// Baixa o PDF guardado de [relatorio] (de [pacienteId]). Nada é
  /// remontado com os dados atuais. 404: o relatório sai da lista e o erro
  /// é repassado.
  Future<GeneratedPdf> baixar(
    String pacienteId,
    RelatorioGerado relatorio,
  ) async {
    final repository = ref.read(reportsRepositoryProvider);
    try {
      return await repository.download(pacienteId, relatorio);
    } on NotFoundException {
      _remove(pacienteId, relatorio.id);
      rethrow;
    }
  }
}
