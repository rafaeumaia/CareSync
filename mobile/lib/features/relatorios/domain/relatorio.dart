import '../../../core/utils/date_formatters.dart';
import '../../alimentacao/domain/refeicao.dart' show parseApiDay;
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

/// Quem gerou o relatório (`generated_by`: só id e nome).
class RelatorioAutor {
  const RelatorioAutor({required this.id, required this.fullName});

  final String id;
  final String fullName;
}

/// Relatório do histórico (`Report` da API): o PDF guardado no servidor no
/// momento da geração. É um documento imutável: abrir sempre baixa esse
/// arquivo, nunca o remonta com os dados atuais.
class RelatorioGerado {
  const RelatorioGerado({
    required this.id,
    required this.period,
    required this.secoes,
    required this.generatedAt,
    required this.fileSize,
    required this.sha256,
    this.generatedBy,
    this.canDelete = false,
  });

  factory RelatorioGerado.fromJson(Map<String, dynamic> json) {
    final author = json['generated_by'] as Map<String, dynamic>?;
    final sha256 = json['sha256'] as String;
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(sha256)) {
      throw const FormatException('sha256 inválido');
    }
    final period = ReportPeriod(
      start: parseApiDay(json['period_start'] as String),
      end: parseApiDay(json['period_end'] as String),
    );
    final secoes = {
      for (final s in json['sections'] as List)
        SecaoRelatorio.fromApi(s as String),
    };
    if (!period.isOrdered || secoes.isEmpty) {
      throw const FormatException('Período ou seções inválidos');
    }
    return RelatorioGerado(
      id: json['id'] as int,
      period: period,
      secoes: {
        for (final s in SecaoRelatorio.values)
          if (secoes.contains(s)) s,
      },
      generatedAt: DateTime.parse(json['generated_at'] as String).toLocal(),
      fileSize: json['file_size'] as int,
      sha256: sha256,
      generatedBy: author == null
          ? null
          : RelatorioAutor(
              id: author['id'] as String,
              fullName: author['full_name'] as String,
            ),
      canDelete: json['can_delete'] as bool? ?? false,
    );
  }

  final int id;
  final ReportPeriod period;

  /// Na ordem de [SecaoRelatorio].
  final Set<SecaoRelatorio> secoes;

  /// Momento da geração, no horário local.
  final DateTime generatedAt;

  /// Tamanho do PDF guardado (bytes).
  final int fileSize;

  /// SHA-256 (hex) do PDF guardado.
  final String sha256;

  /// Nulo se a conta de quem gerou foi removida.
  final RelatorioAutor? generatedBy;

  /// Se a conta pode excluir o relatório (quem gerencia a pessoa, ou quem
  /// o gerou), como informado pela API.
  final bool canDelete;

  String get title => reportTitleFor(secoes);

  /// Nome do arquivo local: seguro e previsível (nunca o do servidor).
  String get fileName => 'caresync_relatorio_$id.pdf';
}

/// "01/10/2026 a 22/10/2026".
String formatReportPeriod(ReportPeriod period) =>
    '${formatDdMmYyyy(period.start)} a ${formatDdMmYyyy(period.end)}';

/// "22/10/2026 às 14:30".
String formatReportDateTime(DateTime value) =>
    '${formatDdMmYyyy(value)} às ${formatHhMm(value.hour, value.minute)}';

/// Tamanho no formato do protótipo: "2.3 MB", "856 KB" (e "512 B" para
/// arquivos menores que 1 KB).
String formatFileSize(int bytes) {
  const kb = 1024;
  const mb = 1024 * 1024;
  if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
  if (bytes >= kb) return '${(bytes / kb).round()} KB';
  return '$bytes B';
}
