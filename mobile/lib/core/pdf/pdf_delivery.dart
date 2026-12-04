import 'package:flutter/material.dart';

import '../widgets/app_toast.dart';
import 'generated_pdf.dart';
import 'pdf_file_exporter.dart';

/// Como entregar um PDF ao usuário.
enum PdfDelivery { save, share }

/// Salva ou compartilha um relatório em PDF com o feedback padrão do app,
/// usado pela lista de Relatórios e pela pré-visualização:
/// - salvar: "Download concluído: …" quando salvo (nada se cancelado);
/// - compartilhar: "Compartilhando: …" (texto do protótipo) e a folha do
///   sistema;
/// - falhas (ao obter o arquivo ou ao entregá-lo): toast de erro.
///
/// [load] obtém o PDF (baixado da API de relatórios).
/// Retorna `true` se deu certo.
Future<bool> deliverReportPdf({
  required BuildContext context,
  required PdfFileExporter exporter,
  required String title,
  required PdfDelivery delivery,
  required Future<GeneratedPdf> Function() load,
}) async {
  try {
    final pdf = await load();
    switch (delivery) {
      case PdfDelivery.save:
        final saved = await exporter.save(pdf);
        if (saved && context.mounted) {
          showAppSuccessToast(context, 'Download concluído: $title');
        }
        return saved;
      case PdfDelivery.share:
        if (context.mounted) {
          showAppSuccessToast(context, 'Compartilhando: $title');
        }
        await exporter.share(pdf);
        return true;
    }
  } catch (error) {
    // Só o tipo do erro: o título e a mensagem podem identificar a pessoa.
    debugPrint('Relatório: falha ao entregar o PDF (${error.runtimeType}).');
    if (context.mounted) {
      showAppErrorToast(
        context,
        delivery == PdfDelivery.save
            ? 'Não foi possível baixar o relatório. Tente novamente.'
            : 'Não foi possível compartilhar o relatório. Tente novamente.',
      );
    }
    return false;
  }
}
