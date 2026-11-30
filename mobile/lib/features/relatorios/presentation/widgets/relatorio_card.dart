import 'package:flutter/material.dart';

import '../../../../core/pdf/pdf_delivery.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_action_button.dart';
import '../../../../core/widgets/lucide_icon.dart';
import '../../data/health_report_content.dart';
import '../../domain/health_report.dart';
import '../../domain/relatorio.dart';

/// Card de um relatório gerado, no visual do card do protótipo
/// (`RelatoriosScreen.tsx`), com padding de 16px:
/// - documento `file-text` de 24px `destructive` num quadrado de 48px
///   `rounded-xl` a 10%, a 16px (`gap-4`) do conteúdo; à direita, o olho
///   para visualizar (tocar no card também abre a pré-visualização);
/// - título (16px/600); 4px abaixo, um badge por seção (cor da seção no
///   app) e o tamanho real (12px, `muted-foreground`); 8px abaixo, o
///   período e a data de geração (12px, `muted-foreground`);
/// - 16px abaixo (`mt-4`), "Baixar" e "Compartilhar": botões `outline`
///   `size="sm"` (32px) divididos igualmente, a 8px um do outro.
///
/// Enquanto uma entrega está em andamento ([busy]), o botão dela mostra o
/// carregamento e o outro fica desabilitado.
class RelatorioCard extends StatelessWidget {
  const RelatorioCard({
    super.key,
    required this.relatorio,
    required this.onView,
    required this.onDownload,
    required this.onShare,
    this.busy,
  });

  final RelatorioGerado relatorio;
  final VoidCallback onView;
  final VoidCallback onDownload;
  final VoidCallback onShare;
  final PdfDelivery? busy;

  /// Cor do badge de cada seção (as cores de domínio do app).
  static Color sectionColor(CareSyncColors colors, SecaoRelatorio secao) =>
      switch (secao) {
        SecaoRelatorio.indicadores => colors.destructive,
        SecaoRelatorio.consultas => colors.primary,
        SecaoRelatorio.medicacoes => colors.success,
        SecaoRelatorio.alimentacao => colors.warning,
        SecaoRelatorio.hidratacao => colors.accent,
      };

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final xs = AppTypography.inter(
      size: 12,
      lineHeight: 16,
      color: colors.mutedForeground,
    );

    Widget action({
      required PdfDelivery kind,
      required String label,
      required String icon,
      required VoidCallback onPressed,
    }) => Expanded(
      child: AppButton(
        key: ValueKey('${kind.name}-relatorio-${relatorio.id}'),
        label: label,
        icon: icon,
        // `gap-1.5` do botão `sm` + `mr-2` do ícone.
        iconSpacing: 14,
        height: 32,
        // `has-[>svg]:px-2.5`.
        horizontalPadding: 10,
        variant: AppButtonVariant.outline,
        loading: busy == kind,
        onPressed: busy == null ? onPressed : (busy == kind ? () {} : null),
      ),
    );

    return AppCard(
      padding: const EdgeInsets.all(16),
      onTap: onView,
      semanticLabel: 'Visualizar ${relatorio.title}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.destructive.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(AppRadius.card),
                ),
                child: LucideIcon(
                  'file-text',
                  size: 24,
                  color: colors.destructive,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      relatorio.title,
                      style: AppTypography.inter(
                        size: 16,
                        lineHeight: 24,
                        weight: FontWeight.w600,
                        color: colors.cardForeground,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final secao in relatorio.secoes)
                          AppBadge(
                            label: secao.label,
                            backgroundColor: sectionColor(
                              colors,
                              secao,
                            ).withValues(alpha: 0.1),
                            foregroundColor: sectionColor(colors, secao),
                          ),
                        Text(formatFileSize(relatorio.sizeInBytes), style: xs),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Período: '
                      '${HealthReportContent.period(relatorio.period)}',
                      style: xs,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Gerado em '
                      '${HealthReportContent.dateTime(relatorio.generatedAt)}',
                      style: xs,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AppIconActionButton(
                key: ValueKey('view-relatorio-${relatorio.id}'),
                icon: 'eye',
                color: colors.primary,
                semanticLabel: 'Visualizar ${relatorio.title}',
                onTap: onView,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              action(
                kind: PdfDelivery.save,
                label: 'Baixar',
                icon: 'download',
                onPressed: onDownload,
              ),
              const SizedBox(width: 8),
              action(
                kind: PdfDelivery.share,
                label: 'Compartilhar',
                icon: 'share-2',
                onPressed: onShare,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
