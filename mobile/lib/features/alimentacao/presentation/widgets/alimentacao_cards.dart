import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_icon_action_button.dart';
import '../../../../core/widgets/app_progress_bar.dart';
import '../../../../core/widgets/app_text_link.dart';
import '../../../../core/widgets/app_titled_card.dart';
import '../../../../core/widgets/lucide_icon.dart';
import '../../domain/hidratacao.dart';
import '../../domain/planejamento_semanal.dart';
import '../../domain/recomendacao.dart';
import '../../domain/refeicao.dart';

TextStyle _small(Color color) =>
    AppTypography.inter(size: 14, lineHeight: 20, color: color);

/// Card "Refeições do Dia": as [refeicoes] a 12px uma da outra
/// (`space-y-3`). Com [onManagePlan], 12px abaixo, à direita, o link
/// discreto "Gerenciar plano" (14px/500, `success`; melhoria aprovada na
/// etapa 12E).
///
/// Melhorias aprovadas: uma refeição planejada confirmada mostra "Refeição
/// realizada" com "Desfazer" ([onUndo]); uma refeição avulsa pode ser
/// corrigida ([onEditAvulsa]) e excluída ([onDeleteAvulsa]).
class RefeicoesDoDiaCard extends StatelessWidget {
  const RefeicoesDoDiaCard({
    super.key,
    required this.refeicoes,
    required this.onConfirm,
    this.avulsas = const [],
    this.onManagePlan,
    this.onUndo,
    this.onEditAvulsa,
    this.onDeleteAvulsa,
  });

  final List<Refeicao> refeicoes;
  final ValueChanged<Refeicao> onConfirm;
  final ValueChanged<Refeicao>? onUndo;
  final ValueChanged<RegistroRefeicao>? onEditAvulsa;
  final ValueChanged<RegistroRefeicao>? onDeleteAvulsa;

  /// Outras refeições de hoje (avulsas, de "Adicionar Refeição", ou de
  /// itens que saíram do plano), depois das planejadas.
  final List<RegistroRefeicao> avulsas;

  /// Abre "Gerenciar plano".
  final VoidCallback? onManagePlan;

  @override
  Widget build(BuildContext context) {
    return AppTitledCard(
      title: 'Refeições do Dia',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (refeicoes.isEmpty && avulsas.isEmpty)
            Text(
              'Nenhuma refeição cadastrada.',
              style: _small(context.careSyncColors.mutedForeground),
            ),
          for (var i = 0; i < refeicoes.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            RefeicaoItem(
              key: ValueKey('refeicao-${refeicoes[i].id}'),
              refeicao: refeicoes[i],
              onConfirm: () => onConfirm(refeicoes[i]),
              onUndo: onUndo == null ? null : () => onUndo!(refeicoes[i]),
            ),
          ],
          for (var i = 0; i < avulsas.length; i++) ...[
            if (refeicoes.isNotEmpty || i > 0) const SizedBox(height: 12),
            RefeicaoItem.avulsa(
              key: ValueKey('refeicao-avulsa-${avulsas[i].id}'),
              refeicao: avulsas[i],
              onEdit: onEditAvulsa == null
                  ? null
                  : () => onEditAvulsa!(avulsas[i]),
              onDelete: onDeleteAvulsa == null
                  ? null
                  : () => onDeleteAvulsa!(avulsas[i]),
            ),
          ],
          if (onManagePlan != null) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: AppTextLink(
                key: const ValueKey('gerenciar-plano'),
                label: 'Gerenciar plano',
                style: AppTypography.inter(
                  size: 14,
                  lineHeight: 20,
                  weight: FontWeight.w500,
                  color: context.careSyncColors.success,
                ),
                onPressed: onManagePlan,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Uma refeição (`p-4 rounded-xl border-2`):
/// - confirmada: borda `success` e fundo `success` a 5%; ícone branco num
///   círculo `success` de 48px e badge de check à direita do nome;
/// - pendente: borda `border`; ícone `warning` num círculo `warning` a 20%
///   e, 8px abaixo da descrição (`mt-2`), o botão `outline` verde
///   "Confirmar refeição" (`size="sm"`, 32px);
/// - 12px (`gap-3`) entre o ícone e o conteúdo: nome (16px/600), 4px abaixo
///   (`mb-1`) o horário (14px, `muted-foreground`) e, 4px abaixo, a
///   descrição (14px).
///
/// Confirmada e com [onUndo] (melhoria aprovada): 8px abaixo, "Refeição
/// realizada" (14px/500, `success`) e o botão `outline` "Desfazer" (32px).
/// Avulsa com [onEdit]/[onDelete]: editar e excluir à direita do nome.
class RefeicaoItem extends StatelessWidget {
  RefeicaoItem({
    super.key,
    required Refeicao refeicao,
    required VoidCallback this.onConfirm,
    this.onUndo,
  }) : id = '${refeicao.id}',
       name = refeicao.name,
       time = refeicao.time,
       description = refeicao.description,
       icon = iconFor(refeicao.tipo),
       completed = refeicao.completed,
       onEdit = null,
       onDelete = null;

  /// Refeição registrada fora do plano ("Adicionar Refeição"): já feita, no
  /// estilo de confirmada e sem o botão de confirmar; sem tipo, o ícone de
  /// talheres.
  RefeicaoItem.avulsa({
    super.key,
    required RegistroRefeicao refeicao,
    this.onEdit,
    this.onDelete,
  }) : id = 'avulsa-${refeicao.id}',
       name = refeicao.name,
       time = refeicao.time,
       description = refeicao.description,
       icon = refeicao.tipo == null ? 'utensils' : iconFor(refeicao.tipo!),
       completed = true,
       onConfirm = null,
       onUndo = null;

  final String id;
  final String name;
  final String time;
  final String description;
  final String icon;
  final bool completed;
  final VoidCallback? onConfirm;
  final VoidCallback? onUndo;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  static String iconFor(TipoRefeicao tipo) => switch (tipo) {
    TipoRefeicao.cafeDaManha => 'coffee',
    TipoRefeicao.almoco => 'sun',
    TipoRefeicao.lanche => 'sandwich',
    TipoRefeicao.jantar => 'moon',
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;

    return AnimatedContainer(
      // `transition-all` (150ms).
      duration: const Duration(milliseconds: 150),
      curve: const Cubic(0.4, 0, 0.2, 1),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: completed
            ? colors.success.withValues(alpha: 0.05)
            : colors.success.withValues(alpha: 0),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(
          color: completed ? colors.success : colors.border,
          width: 2,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: completed
                  ? colors.success
                  : colors.warning.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: LucideIcon(
              icon,
              size: 24,
              color: completed ? Colors.white : colors.warning,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        style: AppTypography.inter(
                          size: 16,
                          lineHeight: 24,
                          weight: FontWeight.w600,
                          color: colors.cardForeground,
                        ),
                      ),
                    ),
                    if (onEdit != null) ...[
                      const SizedBox(width: 4),
                      AppIconActionButton(
                        key: ValueKey('editar-refeicao-$id'),
                        icon: 'pen',
                        color: colors.mutedForeground,
                        semanticLabel: 'Editar $name',
                        onTap: onEdit!,
                      ),
                    ],
                    if (onDelete != null) ...[
                      const SizedBox(width: 4),
                      AppIconActionButton(
                        key: ValueKey('excluir-refeicao-$id'),
                        icon: 'trash-2',
                        color: colors.destructive,
                        semanticLabel: 'Excluir $name',
                        onTap: onDelete!,
                      ),
                    ],
                    if (completed) ...[
                      const SizedBox(width: 8),
                      Semantics(
                        label: 'Confirmada',
                        child: AppBadge(
                          icon: 'check',
                          backgroundColor: colors.success,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ],
                  ],
                ),
                if (time.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(time, style: _small(colors.mutedForeground)),
                ],
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(description, style: _small(colors.cardForeground)),
                ],
                if (!completed && onConfirm != null) ...[
                  const SizedBox(height: 8),
                  AppButton(
                    key: ValueKey('confirmar-refeicao-$id'),
                    label: 'Confirmar refeição',
                    variant: AppButtonVariant.outline,
                    color: colors.success,
                    height: 32,
                    horizontalPadding: 12,
                    expand: false,
                    onPressed: onConfirm,
                  ),
                ],
                if (completed && onUndo != null) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Refeição realizada',
                        style: AppTypography.inter(
                          size: 14,
                          lineHeight: 20,
                          weight: FontWeight.w500,
                          color: colors.success,
                        ),
                      ),
                      AppButton(
                        key: ValueKey('desfazer-refeicao-$id'),
                        label: 'Desfazer',
                        icon: 'undo-2',
                        variant: AppButtonVariant.outline,
                        height: 32,
                        horizontalPadding: 12,
                        expand: false,
                        onPressed: onUndo,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Card "Hidratação": gota `primary` no título; total / meta (14px,
/// `muted-foreground`) e percentual (16px/600, `primary`) acima da barra de
/// progresso de 12px (`h-3`, 8px abaixo — `mb-2`) e, 16px abaixo
/// (`space-y-4`), os botões `outline` de quantidade, divididos igualmente
/// a 8px um do outro (`flex gap-2`).
///
/// Valores da API: o total é o real (pode passar da meta), a barra e o
/// percentual param em 100%. Pedido na etapa 12E, abaixo da barra: quanto
/// falta para a meta (14px, `muted-foreground`).
///
/// Melhorias aprovadas: o lápis à direita do título edita a meta diária
/// ([onEditGoal], só para quem gerencia a pessoa); abaixo dos botões,
/// "Desfazer último registro" (com registros hoje) e "Registros de hoje"
/// (o histórico do dia, com exclusão de um registro).
class HidratacaoCard extends StatelessWidget {
  const HidratacaoCard({
    super.key,
    required this.hidratacao,
    required this.onAdd,
    this.onEditGoal,
    this.onUndoLast,
    this.onOpenHistory,
  });

  final Hidratacao hidratacao;
  final ValueChanged<int> onAdd;
  final VoidCallback? onEditGoal;
  final VoidCallback? onUndoLast;
  final VoidCallback? onOpenHistory;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final link = AppTypography.inter(
      size: 14,
      lineHeight: 20,
      weight: FontWeight.w500,
      color: colors.primary,
    );
    final hasRecords = hidratacao.registros.isNotEmpty;
    return AppTitledCard(
      icon: 'droplets',
      iconColor: colors.primary,
      title: 'Hidratação',
      trailing: onEditGoal == null
          ? null
          : AppIconActionButton(
              key: const ValueKey('editar-meta-agua'),
              icon: 'pen',
              color: colors.mutedForeground,
              semanticLabel: 'Editar meta diária de água',
              onTap: onEditGoal!,
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${hidratacao.consumedMl}ml / ${hidratacao.goalMl}ml',
                  style: _small(colors.mutedForeground),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${hidratacao.progressPercent}%',
                style: AppTypography.inter(
                  size: 16,
                  lineHeight: 24,
                  weight: FontWeight.w600,
                  color: colors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          AppProgressBar(
            value: hidratacao.progress,
            height: 12,
            semanticLabel: 'Hidratação',
          ),
          const SizedBox(height: 8),
          Text(
            hidratacao.remainingMl > 0
                ? 'Faltam ${hidratacao.remainingMl}ml para a meta'
                : 'Meta do dia atingida',
            key: const ValueKey('agua-restante'),
            style: _small(colors.mutedForeground),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              for (var i = 0; i < quantidadesAguaMl.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: AppButton(
                    label: '+${quantidadesAguaMl[i]}ml',
                    variant: AppButtonVariant.outline,
                    height: 32,
                    horizontalPadding: 12,
                    onPressed: () => onAdd(quantidadesAguaMl[i]),
                  ),
                ),
              ],
            ],
          ),
          if ((hasRecords && onUndoLast != null) || onOpenHistory != null) ...[
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 16,
              runSpacing: 8,
              children: [
                if (hasRecords && onUndoLast != null)
                  AppTextLink(
                    key: const ValueKey('desfazer-ultima-agua'),
                    label: 'Desfazer último registro',
                    style: link,
                    onPressed: onUndoLast,
                  ),
                if (onOpenHistory != null)
                  AppTextLink(
                    key: const ValueKey('historico-agua'),
                    label: 'Registros de hoje',
                    style: link,
                    onPressed: onOpenHistory,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Card "Recomendações": cada item com fundo `secondary`, cantos
/// `rounded-lg` e padding de 12px; emoji de 24px a 12px (`gap-3`) do texto
/// de 14px. Itens a 12px um do outro (`space-y-3`).
class RecomendacoesCard extends StatelessWidget {
  const RecomendacoesCard({
    super.key,
    this.recomendacoes = recomendacoesAlimentacao,
  });

  final List<Recomendacao> recomendacoes;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    return AppTitledCard(
      title: 'Recomendações',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < recomendacoes.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.secondary,
                borderRadius: BorderRadius.circular(AppRadius.item),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Text(
                      recomendacoes[i].emoji,
                      style: AppTypography.inter(size: 24, lineHeight: 32),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      recomendacoes[i].text,
                      style: _small(colors.cardForeground),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Card "Planejamento Semanal": seta de tendência `primary` no título; os 7
/// dias em colunas iguais a 8px uma da outra (`grid-cols-7 gap-2`), cada
/// uma com a abreviação (12px, `muted-foreground`) e, 8px abaixo (`mb-2`),
/// o círculo de 40px do status:
/// - completo: `success` com check branco de 20px;
/// - parcial: `warning` com "~" branco;
/// - incompleto: `destructive` a 20% com "○" `destructive`.
///
/// 16px abaixo (`mt-4`), a legenda centralizada (bolinhas de 12px a 4px do
/// texto de 12px, itens a 16px um do outro).
///
/// No protótipo, o círculo tem 40px fixos e, em telas estreitas (abaixo de
/// ~412px), a grade transborda o card; aqui o círculo diminui até caber na
/// coluna.
class PlanejamentoSemanalCard extends StatelessWidget {
  const PlanejamentoSemanalCard({super.key, required this.dias});

  final List<DiaPlanejamento> dias;

  static String statusLabel(StatusDiaPlanejamento status) => switch (status) {
    StatusDiaPlanejamento.completo => 'Completo',
    StatusDiaPlanejamento.parcial => 'Parcial',
    StatusDiaPlanejamento.incompleto => 'Incompleto',
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final xs = AppTypography.inter(size: 12, lineHeight: 16);

    Widget legend(Color color, StatusDiaPlanejamento status) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          statusLabel(status),
          style: xs.copyWith(color: colors.cardForeground),
        ),
      ],
    );

    return AppTitledCard(
      icon: 'trending-up',
      iconColor: colors.primary,
      title: 'Planejamento Semanal',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < dias.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    label: '${dias[i].label}: ${statusLabel(dias[i].status)}',
                    excludeSemantics: true,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          dias[i].label,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.visible,
                          style: xs.copyWith(color: colors.mutedForeground),
                        ),
                        const SizedBox(height: 8),
                        LayoutBuilder(
                          builder: (context, constraints) => _StatusCircle(
                            status: dias[i].status,
                            size: math.min(40, constraints.maxWidth),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 16,
            runSpacing: 8,
            children: [
              legend(colors.success, StatusDiaPlanejamento.completo),
              legend(colors.warning, StatusDiaPlanejamento.parcial),
              legend(
                colors.destructive.withValues(alpha: 0.2),
                StatusDiaPlanejamento.incompleto,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusCircle extends StatelessWidget {
  const _StatusCircle({required this.status, required this.size});

  final StatusDiaPlanejamento status;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final (background, foreground) = switch (status) {
      StatusDiaPlanejamento.completo => (colors.success, Colors.white),
      StatusDiaPlanejamento.parcial => (colors.warning, Colors.white),
      StatusDiaPlanejamento.incompleto => (
        colors.destructive.withValues(alpha: 0.2),
        colors.destructive,
      ),
    };
    final text = AppTypography.inter(
      size: 16,
      lineHeight: 24,
      color: foreground,
    );

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: background, shape: BoxShape.circle),
      child: switch (status) {
        StatusDiaPlanejamento.completo => LucideIcon(
          'check',
          size: math.min(20, size / 2),
          color: foreground,
        ),
        StatusDiaPlanejamento.parcial => Text('~', style: text),
        StatusDiaPlanejamento.incompleto => Text('○', style: text),
      },
    );
  }
}
