import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../theme/app_colors.dart';
import '../theme/app_shadows.dart';
import '../theme/app_typography.dart';
import '../widgets/app_button.dart';
import '../widgets/lucide_icon.dart';
import 'generated_pdf.dart';
import 'pdf_delivery.dart';
import 'pdf_file_exporter.dart';

/// Desenha as páginas de um PDF. Por padrão, o `PdfPreview` do `printing`
/// (renderização nativa no Android/iOS); substituível nos testes.
final pdfPageViewBuilderProvider =
    Provider<Widget Function(BuildContext, GeneratedPdf)>(
      (ref) => _printingPreview,
    );

Widget _printingPreview(BuildContext context, GeneratedPdf pdf) {
  final colors = context.careSyncColors;
  return PdfPreview(
    build: (_) async => pdf.bytes,
    pdfFileName: pdf.fileName,
    initialPageFormat: PdfPageFormat.a4,
    useActions: false,
    allowPrinting: false,
    allowSharing: false,
    canChangePageFormat: false,
    canChangeOrientation: false,
    canDebug: false,
    scrollViewDecoration: BoxDecoration(color: colors.background),
    pdfPreviewPageDecoration: const BoxDecoration(
      color: Colors.white,
      boxShadow: AppShadows.card,
    ),
    loadingWidget: CircularProgressIndicator(color: colors.primary),
    onError: (context, _) => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'Não foi possível exibir a pré-visualização. Você ainda pode '
          'salvar ou compartilhar o relatório.',
          textAlign: TextAlign.center,
          style: AppTypography.inter(
            size: 14,
            lineHeight: 20,
            color: colors.mutedForeground,
          ),
        ),
      ),
    ),
  );
}

/// Abre a pré-visualização de [pdf] em tela cheia (acima do BottomNav).
Future<void> showPdfPreview(
  BuildContext context, {
  required GeneratedPdf pdf,
  required String title,
}) {
  return Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => PdfPreviewScreen(pdf: pdf, title: title),
    ),
  );
}

/// Pré-visualização de um relatório em PDF, com o design system do app:
/// - barra superior `card` com a sombra padrão: voltar, título (18px/600) e
///   nome do arquivo (12px, `muted-foreground`);
/// - as páginas sobre o fundo `background`;
/// - barra inferior com "Salvar" (`outline`) e "Compartilhar" (primário),
///   que usam [deliverReportPdf].
class PdfPreviewScreen extends ConsumerStatefulWidget {
  const PdfPreviewScreen({super.key, required this.pdf, required this.title});

  final GeneratedPdf pdf;
  final String title;

  @override
  ConsumerState<PdfPreviewScreen> createState() => _PdfPreviewScreenState();
}

class _PdfPreviewScreenState extends ConsumerState<PdfPreviewScreen> {
  PdfDelivery? _busy;

  Future<void> _deliver(PdfDelivery delivery) async {
    if (_busy != null) return;
    setState(() => _busy = delivery);
    await deliverReportPdf(
      context: context,
      exporter: ref.read(pdfFileExporterProvider),
      title: widget.title,
      delivery: delivery,
      load: () async => widget.pdf,
    );
    if (mounted) setState(() => _busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pageView = ref.watch(pdfPageViewBuilderProvider);

    VoidCallback? action(PdfDelivery delivery) => _busy == null
        ? () => _deliver(delivery)
        : (_busy == delivery ? () {} : null);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: colors.background,
        body: Column(
          children: [
            Container(
              decoration: BoxDecoration(
                color: colors.card,
                boxShadow: AppShadows.card,
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
                  child: Row(
                    children: [
                      Semantics(
                        button: true,
                        label: 'Voltar',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => Navigator.of(context).maybePop(),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: LucideIcon(
                              'arrow-left',
                              size: 24,
                              color: colors.foreground,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.inter(
                                size: 18,
                                lineHeight: 28,
                                weight: FontWeight.w600,
                                color: colors.foreground,
                              ),
                            ),
                            Text(
                              widget.pdf.fileName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.inter(
                                size: 12,
                                lineHeight: 16,
                                color: colors.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(child: pageView(context, widget.pdf)),
            Container(
              decoration: BoxDecoration(
                color: colors.card,
                boxShadow: AppShadows.bottomNav,
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Expanded(
                        child: AppButton(
                          key: const ValueKey('pdf-preview-save'),
                          label: 'Salvar',
                          icon: 'download',
                          variant: AppButtonVariant.outline,
                          loading: _busy == PdfDelivery.save,
                          onPressed: action(PdfDelivery.save),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AppButton(
                          key: const ValueKey('pdf-preview-share'),
                          label: 'Compartilhar',
                          icon: 'share-2',
                          loading: _busy == PdfDelivery.share,
                          onPressed: action(PdfDelivery.share),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
