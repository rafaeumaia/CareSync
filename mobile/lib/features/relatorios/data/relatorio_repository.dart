import '../../../core/pdf/generated_pdf.dart';
import '../domain/health_report.dart';
import '../domain/relatorio.dart';

/// Contrato de acesso aos relatórios gerados e aos seus arquivos.
///
/// Hoje implementado em memória por [InMemoryRelatorioRepository] (só
/// durante a sessão); a implementação definitiva enviará o PDF à API Django
/// e o baixará de lá (CLAUDE.md), sem banco local como fonte principal.
abstract interface class RelatorioRepository {
  /// Do mais recente para o mais antigo.
  Future<List<RelatorioGerado>> fetchAll();

  /// Guarda um relatório recém-gerado e o seu PDF.
  Future<RelatorioGerado> add({
    required HealthReportRequest request,
    required DateTime generatedAt,
    required GeneratedPdf pdf,
  });

  /// O PDF de um relatório guardado.
  Future<GeneratedPdf> fetchPdf(int id);
}

/// Relatórios desta sessão, em memória: somem ao fechar o app.
class InMemoryRelatorioRepository implements RelatorioRepository {
  final _items = <RelatorioGerado>[];
  final _files = <int, GeneratedPdf>{};
  var _nextId = 1;

  @override
  Future<List<RelatorioGerado>> fetchAll() async => List.unmodifiable(_items);

  @override
  Future<RelatorioGerado> add({
    required HealthReportRequest request,
    required DateTime generatedAt,
    required GeneratedPdf pdf,
  }) async {
    final relatorio = RelatorioGerado(
      id: _nextId++,
      title: request.title,
      period: request.period,
      secoes: request.secoes,
      generatedAt: generatedAt,
      fileName: pdf.fileName,
      sizeInBytes: pdf.sizeInBytes,
    );
    _items.insert(0, relatorio);
    _files[relatorio.id] = pdf;
    return relatorio;
  }

  @override
  Future<GeneratedPdf> fetchPdf(int id) async {
    final pdf = _files[id];
    if (pdf == null) throw StateError('Relatório $id não encontrado');
    return pdf;
  }
}
