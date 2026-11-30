import 'health_report.dart';

/// Abas de filtro da tela (`Tabs` do protótipo).
enum FiltroRelatorio {
  todos('Todos'),
  saude('Saúde'),
  alimentacao('Alimentação');

  const FiltroRelatorio(this.label);

  final String label;

  static const _saude = {
    SecaoRelatorio.indicadores,
    SecaoRelatorio.consultas,
    SecaoRelatorio.medicacoes,
  };
  static const _alimentacao = {
    SecaoRelatorio.alimentacao,
    SecaoRelatorio.hidratacao,
  };

  /// "Saúde" mostra relatórios com indicadores, consultas ou medicamentos;
  /// "Alimentação", com alimentação ou hidratação. Um relatório com as duas
  /// coisas aparece nas duas abas.
  bool inclui(RelatorioGerado relatorio) => switch (this) {
    FiltroRelatorio.todos => true,
    FiltroRelatorio.saude => relatorio.secoes.any(_saude.contains),
    FiltroRelatorio.alimentacao => relatorio.secoes.any(_alimentacao.contains),
  };
}

/// Relatório gerado no app (PROJECT_SPEC.md, seção 12 — entidade
/// `Relatorio`). Por enquanto só existe durante a sessão; com a API Django,
/// virá do servidor.
class RelatorioGerado {
  const RelatorioGerado({
    required this.id,
    required this.title,
    required this.period,
    required this.secoes,
    required this.generatedAt,
    required this.fileName,
    required this.sizeInBytes,
  });

  final int id;
  final String title;
  final ReportPeriod period;

  /// Na ordem de [SecaoRelatorio].
  final Set<SecaoRelatorio> secoes;
  final DateTime generatedAt;
  final String fileName;
  final int sizeInBytes;
}

/// Tamanho no formato do protótipo: "2.3 MB", "856 KB" (e "512 B" para
/// arquivos menores que 1 KB).
String formatFileSize(int bytes) {
  const kb = 1024;
  const mb = 1024 * 1024;
  if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
  if (bytes >= kb) return '${(bytes / kb).round()} KB';
  return '$bytes B';
}
