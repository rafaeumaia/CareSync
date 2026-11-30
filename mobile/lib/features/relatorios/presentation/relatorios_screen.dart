import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/pdf/pdf_delivery.dart';
import '../../../core/pdf/pdf_file_exporter.dart';
import '../../../core/pdf/pdf_preview_screen.dart';
import '../../../core/router/route_paths.dart';
import '../../../core/session/current_user.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_header.dart';
import '../../../core/widgets/app_segmented_tabs.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/bottom_nav_shell.dart';
import '../../../core/widgets/header_screen_layout.dart';
import '../domain/relatorio.dart';
import '../state/relatorios_providers.dart';
import 'report_flow.dart';
import 'widgets/gerar_relatorio_dialog.dart';
import 'widgets/relatorio_card.dart';

/// Relatórios (PROJECT_SPEC.md, seção 2), no visual de
/// `RelatoriosScreen.tsx` do protótipo Figma Make (header padrão, abas
/// "Todos"/"Saúde"/"Alimentação", cards com "Baixar" e "Compartilhar",
/// BottomNav com "Relatórios" ativa), mas com relatórios de verdade:
/// - a lista mostra só os relatórios gerados nesta sessão (os do protótipo
///   eram exemplos visuais), do mais recente para o mais antigo;
/// - "Gerar relatório" abre o diálogo de período e seções; ao gerar, abre a
///   pré-visualização, de onde se salva ou compartilha;
/// - em cada card: visualizar (olho ou toque no card), baixar e
///   compartilhar usam o PDF daquele relatório;
/// - sem relatórios, estado vazio com "Gerar primeiro relatório".
///
/// Os relatórios ficam só em memória até a API Django existir.
class RelatoriosScreen extends ConsumerStatefulWidget {
  const RelatoriosScreen({super.key});

  @override
  ConsumerState<RelatoriosScreen> createState() => _RelatoriosScreenState();
}

class _RelatoriosScreenState extends ConsumerState<RelatoriosScreen> {
  var _filtro = FiltroRelatorio.todos;

  /// Entrega em andamento por relatório.
  final _busy = <int, PdfDelivery>{};

  void _openGerar() {
    showGerarRelatorioDialog(
      context: context,
      today: ref.read(currentDateProvider),
      onGenerate: (request) async {
        final report = await generateReport(
          context: context,
          ref: ref,
          request: request,
        );
        if (report == null) return false;
        // A pré-visualização abre depois que o diálogo fecha.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            showPdfPreview(
              context,
              pdf: report.pdf,
              title: report.relatorio.title,
            );
          }
        });
        return true;
      },
    );
  }

  Future<void> _view(RelatorioGerado relatorio) async {
    try {
      final pdf = await ref
          .read(relatoriosProvider.notifier)
          .pdfFor(relatorio.id);
      if (mounted) {
        await showPdfPreview(context, pdf: pdf, title: relatorio.title);
      }
    } catch (error) {
      debugPrint('Falha ao abrir o relatório ${relatorio.id}: $error');
      if (mounted) {
        showAppErrorToast(
          context,
          'Não foi possível abrir o relatório. Tente novamente.',
        );
      }
    }
  }

  Future<void> _deliver(RelatorioGerado relatorio, PdfDelivery delivery) async {
    if (_busy.containsKey(relatorio.id)) return;
    setState(() => _busy[relatorio.id] = delivery);
    await deliverReportPdf(
      context: context,
      exporter: ref.read(pdfFileExporterProvider),
      title: relatorio.title,
      delivery: delivery,
      load: () => ref.read(relatoriosProvider.notifier).pdfFor(relatorio.id),
    );
    if (mounted) setState(() => _busy.remove(relatorio.id));
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final relatorios = ref.watch(relatoriosProvider).value;
    final isTablet =
        MediaQuery.sizeOf(context).width >= AppSpacing.tabletBreakpoint;
    final horizontalPadding = isTablet
        ? AppSpacing.screenPaddingTablet
        : AppSpacing.screenPaddingMobile;

    final Widget content;
    if (relatorios == null) {
      content = const SizedBox.shrink();
    } else if (relatorios.isEmpty) {
      content = Column(
        children: [
          const AppEmptyState(
            icon: 'file-text',
            message: 'Nenhum relatório gerado ainda',
          ),
          AppButton(
            label: 'Gerar primeiro relatório',
            icon: 'plus',
            iconSize: 20,
            iconSpacing: 16,
            expand: false,
            onPressed: _openGerar,
          ),
        ],
      );
    } else {
      final visible = [
        for (final r in relatorios)
          if (_filtro.inclui(r)) r,
      ];
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppButton(
            label: 'Gerar relatório',
            icon: 'plus',
            iconSize: 20,
            // `gap-2` do botão + `mr-2` do ícone.
            iconSpacing: 16,
            onPressed: _openGerar,
          ),
          const SizedBox(height: 16),
          AppSegmentedTabs(
            labels: [for (final f in FiltroRelatorio.values) f.label],
            selectedIndex: _filtro.index,
            onChanged: (index) =>
                setState(() => _filtro = FiltroRelatorio.values[index]),
          ),
          const SizedBox(height: 24),
          if (visible.isEmpty)
            const AppEmptyState(message: 'Nenhum relatório nesta categoria')
          else
            for (var i = 0; i < visible.length; i++) ...[
              if (i > 0) const SizedBox(height: 16),
              RelatorioCard(
                key: ValueKey('relatorio-${visible[i].id}'),
                relatorio: visible[i],
                busy: _busy[visible[i].id],
                onView: () => _view(visible[i]),
                onDownload: () => _deliver(visible[i], PdfDelivery.save),
                onShare: () => _deliver(visible[i], PdfDelivery.share),
              ),
            ],
        ],
      );
    }

    return HeaderScreenLayout(
      header: AppHeader(
        userName: user.name,
        notificationCount: user.notificationCount,
        onAvatarTap: () => context.push(RoutePaths.perfil),
      ),
      body: Padding(
        // `px-4 md:px-6 py-6` + `pb-20` da tela menos os 68px do BottomNav.
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          24,
          horizontalPadding,
          24 + 80 - AppBottomNav.height,
        ),
        child: content,
      ),
    );
  }
}
