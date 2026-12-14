import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/lucide_icon.dart';
import '../../../../core/widgets/tinted_icon_circle.dart';
import '../../domain/dashboard_summary.dart';

/// Card de acesso rápido ("Próxima em" / "Medicações"): card clicável com
/// padding de 16px, círculo de ícone de 48px e, ao lado (12px), um rótulo
/// de 14px em `muted-foreground` sobre um valor de 16px com peso 600.
class QuickAccessCard extends StatelessWidget {
  const QuickAccessCard({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String icon;
  final Color color;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    return AppCard(
      onTap: onTap,
      semanticLabel: '$label $value',
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          TintedIconCircle(icon: icon, color: color),
          const SizedBox(width: 12),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: AppTypography.inter(
                    size: 14,
                    lineHeight: 20,
                    color: colors.mutedForeground,
                  ),
                ),
                Text(
                  value,
                  style: AppTypography.inter(
                    size: 16,
                    lineHeight: 24,
                    weight: FontWeight.w600,
                    color: colors.cardForeground,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Card "Tarefas do Dia": cabeçalho com relógio `primary` de 20px e título
/// de 16px (`leading-none`), 24px de padding e 24px até a lista, com 12px
/// entre as tarefas.
///
/// Com [onToggle] (melhoria aprovada), cada tarefa tem à direita o controle
/// de marcar como feita ou desfazer; as de [busyKeys] mostram o
/// carregamento no lugar dele.
class TasksOfTheDayCard extends StatelessWidget {
  const TasksOfTheDayCard({
    super.key,
    required this.tasks,
    this.emptyMessage = 'Nenhuma tarefa para hoje.',
    this.onToggle,
    this.busyKeys = const {},
  });

  final List<DashboardTask> tasks;

  /// Texto sem tarefas (ex.: sem pessoa cuidada ativa).
  final String emptyMessage;
  final ValueChanged<DashboardTask>? onToggle;
  final Set<String> busyKeys;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    return AppCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              LucideIcon('clock', size: 20, color: colors.primary),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Tarefas do Dia',
                  style: AppTypography.inter(
                    size: 16,
                    lineHeight: 16,
                    color: colors.cardForeground,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          if (tasks.isEmpty)
            Text(
              emptyMessage,
              key: const ValueKey('tarefas-vazio'),
              style: AppTypography.inter(
                size: 14,
                lineHeight: 20,
                color: context.careSyncColors.mutedForeground,
              ),
            ),
          for (var i = 0; i < tasks.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            TaskTile(
              key: ValueKey('task-${tasks[i].key}'),
              task: tasks[i],
              busy: busyKeys.contains(tasks[i].key),
              onToggle: onToggle == null ? null : () => onToggle!(tasks[i]),
            ),
          ],
        ],
      ),
    );
  }
}

/// Linha de tarefa: fundo `secondary`, cantos `rounded-lg`, padding de
/// 12px, círculo de ícone de 40px (ícone de 20px) na cor do tipo, título de
/// 16px/500 (riscado e em `muted-foreground` quando concluída), horário de
/// 14px ("Sem horário" se não houver) e, se concluída, o badge "✓" verde.
///
/// Com [onToggle] (melhoria aprovada): pendente, um círculo vazio à direita
/// marca a tarefa como feita; concluída, tocar no badge "✓" desfaz. Com
/// [busy], o carregamento aparece no lugar do controle.
class TaskTile extends StatelessWidget {
  const TaskTile({
    super.key,
    required this.task,
    this.onToggle,
    this.busy = false,
  });

  final DashboardTask task;
  final VoidCallback? onToggle;
  final bool busy;

  static String _semanticAction(DashboardTask task) => switch (task.type) {
    DashboardTaskType.medication =>
      task.done ? 'Desmarcar dose de' : 'Marcar como tomado:',
    DashboardTaskType.meal =>
      task.done ? 'Desfazer refeição' : 'Confirmar refeição',
    DashboardTaskType.appointment =>
      task.done ? 'Voltar para agendada:' : 'Marcar como realizada:',
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final (icon, color) = switch (task.type) {
      DashboardTaskType.medication => ('pill', colors.success),
      DashboardTaskType.meal => ('utensils', colors.warning),
      DashboardTaskType.appointment => ('stethoscope', colors.primary),
    };
    final doneBadge = AppBadge(
      key: ValueKey('task-done-${task.key}'),
      label: '✓',
      backgroundColor: colors.success,
      foregroundColor: Colors.white,
    );
    final Widget? control;
    if (busy) {
      control = SizedBox(
        key: ValueKey('task-busy-${task.key}'),
        width: 22,
        height: 22,
        child: CircularProgressIndicator(strokeWidth: 2, color: color),
      );
    } else if (onToggle != null) {
      control = Semantics(
        button: true,
        checked: task.done,
        label: '${_semanticAction(task)} ${task.title}',
        excludeSemantics: true,
        child: GestureDetector(
          key: ValueKey('task-toggle-${task.key}'),
          behavior: HitTestBehavior.opaque,
          onTap: onToggle,
          child: Padding(
            // Área de toque de 40px ou mais.
            padding: const EdgeInsets.all(8),
            child: task.done
                ? doneBadge
                : Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: colors.card,
                      shape: BoxShape.circle,
                      border: Border.all(color: colors.border, width: 2),
                    ),
                  ),
          ),
        ),
      );
    } else {
      control = task.done ? doneBadge : null;
    }
    final titleColor = task.done
        ? colors.mutedForeground
        : colors.cardForeground;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.secondary,
        borderRadius: BorderRadius.circular(AppRadius.item),
      ),
      child: Row(
        children: [
          TintedIconCircle(icon: icon, color: color, size: 40, iconSize: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  task.title,
                  style: AppTypography.inter(
                    size: 16,
                    lineHeight: 24,
                    weight: FontWeight.w500,
                    color: titleColor,
                    decoration: task.done ? TextDecoration.lineThrough : null,
                  ),
                ),
                Text(
                  task.time ?? 'Sem horário',
                  style: AppTypography.inter(
                    size: 14,
                    lineHeight: 20,
                    color: colors.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          if (control != null) ...[
            SizedBox(width: onToggle != null && !busy ? 4 : 12),
            control,
          ],
        ],
      ),
    );
  }
}

/// Botão de ação rápida (Indicadores / Alimentação / Relatórios): card
/// clicável com padding de 16px, círculo de ícone de 48px e rótulo de 12px
/// centralizado, 8px abaixo.
class QuickActionButton extends StatelessWidget {
  const QuickActionButton({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  final String icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      semanticLabel: label,
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TintedIconCircle(icon: icon, color: color),
          const SizedBox(height: 8),
          Text(
            label,
            textAlign: TextAlign.center,
            style: AppTypography.inter(
              size: 12,
              lineHeight: 16,
              color: context.careSyncColors.cardForeground,
            ),
          ),
        ],
      ),
    );
  }
}
