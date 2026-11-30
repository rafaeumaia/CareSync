import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import 'generated_pdf.dart';

/// Entrega um PDF ao usuário: salvar no aparelho ou compartilhar.
///
/// Separado da geração, para que qualquer tela (Relatórios, Indicadores...)
/// use o mesmo fluxo, e substituível nos testes.
abstract interface class PdfFileExporter {
  /// Abre o "Salvar como" do sistema. Retorna `true` se o arquivo foi salvo
  /// e `false` se o usuário cancelou.
  Future<bool> save(GeneratedPdf pdf);

  /// Abre a folha de compartilhamento do sistema (e-mail, WhatsApp, Drive,
  /// Arquivos...).
  Future<void> share(GeneratedPdf pdf);
}

/// Implementação para Android e iOS:
/// - salvar usa o seletor de documentos do sistema (Storage Access
///   Framework no Android, `UIDocumentPicker` no iOS), sem permissão de
///   armazenamento;
/// - compartilhar usa a folha nativa via `printing`.
class DevicePdfFileExporter implements PdfFileExporter {
  const DevicePdfFileExporter();

  @override
  Future<bool> save(GeneratedPdf pdf) async {
    final uri = await FilePicker.saveFile(
      fileName: pdf.fileName,
      bytes: pdf.bytes,
      mimeType: 'application/pdf',
      dialogTitle: 'Salvar relatório',
    );
    return uri != null;
  }

  @override
  Future<void> share(GeneratedPdf pdf) =>
      Printing.sharePdf(bytes: pdf.bytes, filename: pdf.fileName);
}

final pdfFileExporterProvider = Provider<PdfFileExporter>(
  (ref) => const DevicePdfFileExporter(),
);
