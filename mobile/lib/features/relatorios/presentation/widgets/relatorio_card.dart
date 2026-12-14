import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_action_button.dart';
import '../../../../core/widgets/lucide_icon.dart';
import '../../domain/health_report.dart';
import '../../domain/relatorio.dart';
import '../report_flow.dart';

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
/// Enquanto uma ação está em andamento ([busy]: o PDF está sendo baixado),
/// o botão dela mostra o carregamento e os demais ficam desabilitados.
///
/// Melhoria aprovada: com [onDelete] (a conta pode excluir este relatório),
/// a lixeira `trash-2` `destructive` fica abaixo do olho; durante a
/// exclusão ([deleting]) ela mostra o carregamento e as outras ações ficam
/// desabilitadas.
class RelatorioCard extends StatelessWidget {
  const RelatorioCard({
    super.key,
    required this.relatorio,
    required this.onView,
    required this.onDownload,
    required this.onShare,
    this.busy,
    this.onDelete,
    this.deleting = false,
  });

  final RelatorioGerado relatorio;
  final VoidCallback onView;
  final VoidCallback onDownload;
  final VoidCallback onShare;
  final AcaoRelatorio? busy;
  final VoidCallback? onDelete;
  final bool deleting;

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
      required AcaoRelatorio kind,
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
        onPressed: deleting
            ? null
            : busy == null
            ? onPressed
            : (busy == kind ? () {} : null),
      ),
    );

    return AppCard(
      padding: const EdgeInsets.all(16),
      // Com um download em andamento, tocar de novo não baixa outra vez.
      onTap: busy == null && !deleting ? onView : () {},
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
                        Text(formatFileSize(relatorio.fileSize), style: xs),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Período: '
                      '${formatReportPeriod(relatorio.period)}',
                      style: xs,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Gerado em '
                      '${formatReportDateTime(relatorio.generatedAt)}',
                      style: xs,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIconActionButton(
                    key: ValueKey('view-relatorio-${relatorio.id}'),
                    icon: 'eye',
                    color: colors.primary,
                    semanticLabel: 'Visualizar ${relatorio.title}',
                    onTap: busy == null && !deleting ? onView : () {},
                  ),
                  if (deleting)
                    SizedBox(
                      key: ValueKey('excluindo-relatorio-${relatorio.id}'),
                      width: 36,
                      height: 36,
                      child: Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.destructive,
                          ),
                        ),
                      ),
                    )
                  else if (onDelete != null)
                    AppIconActionButton(
                      key: ValueKey('excluir-relatorio-${relatorio.id}'),
                      icon: 'trash-2',
                      color: colors.destructive,
                      semanticLabel: 'Excluir ${relatorio.title}',
                      onTap: busy == null ? onDelete! : () {},
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              action(
                kind: AcaoRelatorio.baixar,
                label: 'Baixar',
                icon: 'download',
                onPressed: onDownload,
              ),
              const SizedBox(width: 8),
              action(
                kind: AcaoRelatorio.compartilhar,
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
