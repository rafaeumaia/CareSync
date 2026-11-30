import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/app_toast.dart';
import '../domain/health_report.dart';
import '../state/relatorios_providers.dart';

/// Gera um relatório pelo caminho único do app ([RelatoriosNotifier]),
/// guardando-o na lista da sessão. Em caso de falha, mostra um toast de
/// erro e retorna `null`.
///
/// Usado pela tela Relatórios (diálogo "Gerar relatório") e por
/// Indicadores ("Gerar Relatório Completo (PDF)"), que em seguida abrem a
/// pré-visualização (`showPdfPreview`).
Future<GeneratedReport?> generateReport({
  required BuildContext context,
  required WidgetRef ref,
  required HealthReportRequest request,
}) async {
  try {
    return await ref.read(relatoriosProvider.notifier).generate(request);
  } catch (error, stackTrace) {
    debugPrint('Falha ao gerar "${request.title}": $error\n$stackTrace');
    if (context.mounted) {
      showAppErrorToast(
        context,
        'Não foi possível gerar o relatório. Tente novamente.',
      );
    }
    return null;
  }
}
