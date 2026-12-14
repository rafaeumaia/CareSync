import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../core/api/api_client.dart';
import '../../../core/pdf/generated_pdf.dart';
import '../domain/health_report.dart';
import '../domain/relatorio.dart';

/// Relatórios de uma pessoa cuidada ([pacienteId] é o UUID dela na API).
/// O PDF é gerado e guardado pelo servidor; o app só lista, pede e baixa.
abstract interface class ReportsRepository {
  /// Histórico, do mais recente para o mais antigo (ordem da API).
  Future<List<RelatorioGerado>> list(String pacienteId);

  /// Gera no servidor (síncrono) e devolve o relatório guardado.
  Future<RelatorioGerado> create(
    String pacienteId,
    HealthReportRequest request,
  );

  Future<RelatorioGerado> detail(String pacienteId, int id);

  /// O PDF guardado na geração, pelo endpoint autenticado.
  Future<GeneratedPdf> download(String pacienteId, RelatorioGerado relatorio);

  /// Exclui o relatório [id] (registro e PDF no servidor). Os dados usados
  /// na geração e os outros relatórios não mudam.
  Future<void> delete(String pacienteId, int id);
}

/// Por que o arquivo baixado foi recusado (só para testes e diagnóstico;
/// nunca exibido).
enum FalhaIntegridade { tamanho, sha256 }

/// O arquivo baixado não é o guardado na geração: tamanho diferente de
/// `file_size` ou SHA-256 diferente de `sha256`. A mensagem não traz hashes,
/// bytes nem conteúdo do PDF.
class RelatorioIntegridadeException implements Exception {
  const RelatorioIntegridadeException(this.falha);

  final FalhaIntegridade falha;

  static const message =
      'O arquivo do relatório não passou na verificação de integridade. '
      'Tente baixar novamente.';

  @override
  String toString() => message;
}

/// Confere os bytes baixados contra os metadados do relatório: primeiro o
/// tamanho (barato), depois o SHA-256 (comparação sem diferenciar
/// maiúsculas). Lança [RelatorioIntegridadeException] se não corresponder.
void verificarIntegridade(Uint8List bytes, RelatorioGerado relatorio) {
  if (bytes.lengthInBytes != relatorio.fileSize) {
    throw const RelatorioIntegridadeException(FalhaIntegridade.tamanho);
  }
  if (sha256.convert(bytes).toString() != relatorio.sha256.toLowerCase()) {
    throw const RelatorioIntegridadeException(FalhaIntegridade.sha256);
  }
}

/// [ReportsRepository] pela API Django:
/// - `GET/POST care-recipients/{uuid}/reports/`;
/// - `GET/DELETE care-recipients/{uuid}/reports/{id}/`;
/// - `GET care-recipients/{uuid}/reports/{id}/download/` (PDF, com o JWT
///   do `ApiClient`; o `download_url` absoluto da resposta não é usado).
class ApiReportsRepository implements ReportsRepository {
  const ApiReportsRepository(this._client);

  final ApiClient _client;

  static String _base(String pacienteId) =>
      'care-recipients/$pacienteId/reports/';

  @override
  Future<List<RelatorioGerado>> list(String pacienteId) async => [
    for (final r in await _client.get(_base(pacienteId)) as List)
      RelatorioGerado.fromJson(r as Map<String, dynamic>),
  ];

  @override
  Future<RelatorioGerado> create(
    String pacienteId,
    HealthReportRequest request,
  ) async => RelatorioGerado.fromJson(
    await _client.post(_base(pacienteId), data: request.toJson())
        as Map<String, dynamic>,
  );

  @override
  Future<RelatorioGerado> detail(String pacienteId, int id) async =>
      RelatorioGerado.fromJson(
        await _client.get('${_base(pacienteId)}$id/') as Map<String, dynamic>,
      );

  @override
  Future<GeneratedPdf> download(
    String pacienteId,
    RelatorioGerado relatorio,
  ) async {
    final bytes = await _client.getBytes(
      '${_base(pacienteId)}${relatorio.id}/download/',
      accept: 'application/pdf',
    );
    // Só entrega (preview, salvar, compartilhar) o arquivo íntegro.
    verificarIntegridade(bytes, relatorio);
    return GeneratedPdf(bytes: bytes, fileName: relatorio.fileName);
  }

  @override
  Future<void> delete(String pacienteId, int id) =>
      _client.delete('${_base(pacienteId)}$id/');
}
