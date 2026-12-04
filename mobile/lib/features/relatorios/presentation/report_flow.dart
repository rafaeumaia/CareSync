import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/pdf/pdf_file_exporter.dart';
import '../../../core/pdf/pdf_preview_screen.dart';
import '../../../core/widgets/app_toast.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../data/reports_repository.dart';
import '../domain/relatorio.dart';
import '../state/relatorios_providers.dart';

/// O que fazer com o PDF de um relatório do histórico.
enum AcaoRelatorio { visualizar, baixar, compartilhar }

/// Baixa o PDF guardado no servidor para [relatorio] (de [pacienteId]) e o
/// entrega conforme [acao]: pré-visualização, "Salvar como" do sistema ou
/// folha de compartilhamento. É sempre o arquivo da geração (snapshot):
/// nada é remontado com os dados atuais.
///
/// Se a pessoa ativa mudar durante o download, nada é mostrado (a tela já
/// é de outra pessoa). Falhas viram um toast humanizado. Retorna `true` se
/// deu certo.
Future<bool> runReportAction({
  required BuildContext context,
  required WidgetRef ref,
  required String pacienteId,
  required RelatorioGerado relatorio,
  required AcaoRelatorio acao,
}) async {
  bool samePessoa() => ref.read(pacienteAtivoIdProvider) == pacienteId;
  final notifier = ref.read(relatoriosProvider.notifier);
  final exporter = ref.read(pdfFileExporterProvider);
  try {
    final pdf = await notifier.baixar(pacienteId, relatorio);
    if (!context.mounted || !samePessoa()) return false;
    switch (acao) {
      case AcaoRelatorio.visualizar:
        await showPdfPreview(context, pdf: pdf, title: relatorio.title);
      case AcaoRelatorio.baixar:
        final saved = await exporter.save(pdf);
        if (saved && context.mounted) {
          showAppSuccessToast(
            context,
            'Download concluído: ${relatorio.title}',
          );
        }
        return saved;
      case AcaoRelatorio.compartilhar:
        showAppSuccessToast(context, 'Compartilhando: ${relatorio.title}');
        await exporter.share(pdf);
    }
    return true;
  } catch (error) {
    if (context.mounted && samePessoa()) {
      showAppErrorToast(context, _messageFor(error, acao));
    }
    return false;
  }
}

String _messageFor(Object error, AcaoRelatorio acao) => switch (error) {
  NotFoundException() => relatorioIndisponivelMessage,
  RelatorioIntegridadeException() => RelatorioIntegridadeException.message,
  ApiException() => userMessageFor(error),
  _ => switch (acao) {
    AcaoRelatorio.visualizar =>
      'Não foi possível abrir o relatório. Tente novamente.',
    AcaoRelatorio.baixar =>
      'Não foi possível baixar o relatório. Tente novamente.',
    AcaoRelatorio.compartilhar =>
      'Não foi possível compartilhar o relatório. Tente novamente.',
  },
};
