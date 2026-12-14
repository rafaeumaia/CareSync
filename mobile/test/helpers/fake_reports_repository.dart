import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/pdf/generated_pdf.dart';
import 'package:caresync/features/relatorios/data/reports_repository.dart';
import 'package:caresync/features/relatorios/domain/health_report.dart';
import 'package:caresync/features/relatorios/domain/relatorio.dart';

import 'pacientes_mock.dart';

/// Bytes de um PDF mínimo com [marker] (o "conteúdo" daquele momento).
Uint8List fakePdfBytes(String marker) =>
    Uint8List.fromList(latin1.encode('%PDF-1.4\n% $marker\n%%EOF\n'));

/// SHA-256 (hex minúsculo) de [bytes], como o backend grava em `sha256`.
String sha256Of(List<int> bytes) => crypto.sha256.convert(bytes).toString();

/// Um relatório guardado: os metadados e o arquivo daquele momento.
class FakeReport {
  FakeReport(this.relatorio, this.bytes);

  final RelatorioGerado relatorio;
  final Uint8List bytes;
}

/// JSON de um `Report` da API.
Map<String, dynamic> reportJson({
  int id = 1,
  String periodStart = '2026-09-23',
  String periodEnd = '2026-10-22',
  List<String> sections = const [
    'indicadores',
    'consultas',
    'medicamentos',
    'alimentacao',
    'hidratacao',
  ],
  String generatedAt = '2026-10-22T14:30:00-03:00',
  Map<String, dynamic>? generatedBy = const {
    'id': 'usuario-1',
    'full_name': 'Gustavo Werneck',
  },
  int fileSize = 2048,
  String sha256 =
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
  bool canDelete = true,
}) => {
  'id': id,
  'period_start': periodStart,
  'period_end': periodEnd,
  'sections': sections,
  'generated_at': generatedAt,
  'generated_by': generatedBy,
  'file_size': fileSize,
  'sha256': sha256,
  'download_url':
      'https://api.test/api/v1/care-recipients/x/reports/$id/download/',
  'can_delete': canDelete,
};

/// [ReportsRepository] em memória, como o backend: cada pessoa tem o seu
/// histórico (mais recente primeiro); gerar guarda um PDF que não muda
/// depois ([dadosAtuais] da pessoa no momento da geração).
class FakeReportsRepository implements ReportsRepository {
  FakeReportsRepository({DateTime Function()? clock})
    : _clock = clock ?? (() => DateTime(2026, 10, 22, 14, 30));

  /// Maria com um relatório antigo; José sem relatórios.
  factory FakeReportsRepository.demo() {
    final repo = FakeReportsRepository();
    repo.seed(
      PacientesMock.mariaId,
      RelatorioGerado.fromJson(
        reportJson(
          id: 1,
          periodStart: '2026-09-01',
          periodEnd: '2026-09-30',
          sections: ['indicadores', 'consultas', 'medicamentos'],
          generatedAt: '2026-10-01T09:00:00-03:00',
          fileSize: fakePdfBytes('maria-setembro').length,
          sha256: sha256Of(fakePdfBytes('maria-setembro')),
        ),
      ),
      fakePdfBytes('maria-setembro'),
    );
    return repo;
  }

  final DateTime Function() _clock;
  final _pessoas = <String, List<FakeReport>>{};
  var _nextId = 100;

  /// "Dados atuais" de cada pessoa: entram no PDF quando ele é gerado.
  final dadosAtuais = <String, String>{};

  /// Pedidos feitos, na ordem (`list p`, `create p from to sections`,
  /// `detail p id`, `download p id`).
  final calls = <String>[];

  /// Troca o arquivo guardado de um relatório (sem mudar `file_size` nem
  /// `sha256`), como um download corrompido ou adulterado no caminho.
  void corromper(String pacienteId, int id, Uint8List bytes) {
    final i = of(pacienteId).indexWhere((r) => r.relatorio.id == id);
    of(pacienteId)[i] = FakeReport(of(pacienteId)[i].relatorio, bytes);
  }

  Future<void> Function(String pacienteId)? onList;
  Future<void> Function(String pacienteId)? onCreate;
  Future<void> Function(String pacienteId)? onDownload;
  Future<void> Function(String pacienteId)? onDelete;

  List<FakeReport> of(String pacienteId) =>
      _pessoas.putIfAbsent(pacienteId, () => []);

  void seed(String pacienteId, RelatorioGerado relatorio, Uint8List bytes) =>
      of(pacienteId).insert(0, FakeReport(relatorio, bytes));

  @override
  Future<List<RelatorioGerado>> list(String pacienteId) async {
    calls.add('list $pacienteId');
    await onList?.call(pacienteId);
    return [for (final r in of(pacienteId)) r.relatorio];
  }

  @override
  Future<RelatorioGerado> create(
    String pacienteId,
    HealthReportRequest request,
  ) async {
    final body = request.toJson();
    calls.add(
      'create $pacienteId ${body['from']} ${body['to']} '
      '${(body['sections'] as List).join(',')}',
    );
    await onCreate?.call(pacienteId);
    if (!request.period.isOrdered) {
      throw const ValidationException(
        fieldErrors: {
          'from': ['A data inicial é posterior à final.'],
        },
      );
    }
    if (request.period.days > ReportPeriod.maxDays) {
      throw const ValidationException(
        fieldErrors: {
          'to': ['O período pode ter no máximo 366 dias.'],
        },
      );
    }
    final id = _nextId++;
    final bytes = fakePdfBytes(
      'relatorio-$id ${dadosAtuais[pacienteId] ?? 'sem dados'}',
    );
    final relatorio = RelatorioGerado(
      id: id,
      period: request.period,
      secoes: request.secoes,
      generatedAt: _clock(),
      fileSize: bytes.length,
      sha256: sha256Of(bytes),
      canDelete: true,
    );
    seed(pacienteId, relatorio, bytes);
    return relatorio;
  }

  @override
  Future<RelatorioGerado> detail(String pacienteId, int id) async {
    calls.add('detail $pacienteId $id');
    return _find(pacienteId, id).relatorio;
  }

  @override
  Future<GeneratedPdf> download(
    String pacienteId,
    RelatorioGerado relatorio,
  ) async {
    calls.add('download $pacienteId ${relatorio.id}');
    await onDownload?.call(pacienteId);
    final stored = _find(pacienteId, relatorio.id);
    // A mesma verificação do repository real.
    verificarIntegridade(stored.bytes, relatorio);
    return GeneratedPdf(bytes: stored.bytes, fileName: relatorio.fileName);
  }

  @override
  Future<void> delete(String pacienteId, int id) async {
    calls.add('delete $pacienteId $id');
    await onDelete?.call(pacienteId);
    final report = _find(pacienteId, id);
    if (!report.relatorio.canDelete) {
      throw const ForbiddenException(
        'Somente quem gerencia esta pessoa cuidada ou quem gerou o relatório '
        'pode excluí-lo.',
      );
    }
    of(pacienteId).remove(report);
  }

  FakeReport _find(String pacienteId, int id) => of(pacienteId).firstWhere(
    (r) => r.relatorio.id == id,
    orElse: () => throw const NotFoundException(),
  );
}
