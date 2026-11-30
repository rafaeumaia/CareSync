import '../../../core/pdf/generated_pdf.dart';
import '../domain/health_report.dart';
import 'health_report_data_source.dart';
import 'health_report_pdf_builder.dart';

/// Resultado de uma geração: o PDF e quando ele foi gerado.
class HealthReportResult {
  const HealthReportResult({required this.generatedAt, required this.pdf});

  final DateTime generatedAt;
  final GeneratedPdf pdf;
}

/// Gera relatórios de saúde em PDF: recebe o pedido (período e seções),
/// reúne os dados atuais ([HealthReportDataSource]) e monta o documento
/// ([HealthReportPdfBuilder]).
///
/// Único ponto de geração do app: Relatórios e Indicadores usam este
/// serviço (pelo `RelatoriosNotifier`). Entregar o arquivo (salvar ou
/// compartilhar) fica com o `PdfFileExporter`.
class HealthReportService {
  const HealthReportService({required this.dataSource, required this.builder});

  final HealthReportDataSource dataSource;
  final HealthReportPdfBuilder builder;

  Future<HealthReportResult> generate(HealthReportRequest request) async {
    if (!request.isValid) {
      throw ArgumentError.value(
        request,
        'request',
        'Período inválido ou nenhuma seção',
      );
    }
    final data = await dataSource.load(request);
    final bytes = await builder.build(data);
    return HealthReportResult(
      generatedAt: data.generatedAt,
      pdf: GeneratedPdf(
        bytes: bytes,
        fileName: pdfFileName(request.title, data.generatedAt),
      ),
    );
  }
}
