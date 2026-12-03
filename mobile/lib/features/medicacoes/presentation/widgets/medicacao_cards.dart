import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_action_button.dart';
import '../../../../core/widgets/lucide_icon.dart';
import '../../domain/medicacao.dart';

/// Card de uma medicação (`MedicacoesScreen.tsx`), com padding de 16px:
/// - à esquerda, a pílula de 28px num quadrado de 56px `rounded-xl` — verde
///   (`success`) se todas as doses de hoje foram tomadas, azul (`primary`)
///   se não — a 16px (`gap-4`) do conteúdo;
/// - nome (18px/600) e dosagem (14px, `muted-foreground`), com o badge
///   "Tomado" à direita quando todas as doses de hoje foram tomadas;
/// - o relógio com o horário e, 4px abaixo (`space-y-1`), a frequência
///   recuada 24px; 12px abaixo (`mb-3`), o botão verde "Marcar como tomado"
///   (`size="sm"`, 32px) ou, quando tomada, o `outline` "Desmarcar como
///   tomado".
///
/// O estado é por dose (aprovado): com várias doses no dia (ex.: 2x ao
/// dia), cada uma tem a sua linha do relógio, o seu badge "Tomado" e o seu
/// botão; com uma dose, o card fica igual ao do protótipo. Sem dose hoje
/// (semanal em outro dia) ou antes da confirmação da API, mostra os
/// horários cadastrados, sem botão.
///
/// Além do protótipo (melhorias aprovadas): editar (lápis) e excluir
/// (lixeira `destructive`, como em Consultas) no canto superior direito.
class MedicacaoCard extends StatelessWidget {
  const MedicacaoCard({
    super.key,
    required this.medicacao,
    required this.doses,
    required this.onMarkTaken,
    required this.onUnmarkTaken,
    required this.onEdit,
    required this.onDelete,
  });

  final Medicacao medicacao;

  /// Doses de hoje (nulo: ainda não confirmadas pela API).
  final List<DoseMedicacao>? doses;
  final ValueChanged<DoseMedicacao> onMarkTaken;
  final ValueChanged<DoseMedicacao> onUnmarkTaken;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  static const _semHorario = 'Sem horário fixo';

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final doses = this.doses ?? const <DoseMedicacao>[];
    final allTaken = doses.isNotEmpty && doses.every((d) => d.taken);
    final tint = allTaken ? colors.success : colors.primary;
    final small = AppTypography.inter(size: 14, lineHeight: 20);

    Widget clockRow(String text, {bool taken = false}) => Row(
      children: [
        LucideIcon('clock', size: 16, color: colors.mutedForeground),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: small.copyWith(color: colors.cardForeground),
          ),
        ),
        if (taken) ...[
          const SizedBox(width: 8),
          AppBadge(
            label: 'Tomado',
            icon: 'check',
            backgroundColor: colors.success,
            foregroundColor: Colors.white,
          ),
        ],
      ],
    );

    final frequency = Padding(
      padding: const EdgeInsets.only(left: 24),
      child: Text(
        medicacao.frequency.label,
        style: small.copyWith(color: colors.mutedForeground),
      ),
    );

    Widget button(DoseMedicacao dose) => dose.taken
        ? AppButton(
            key: ValueKey('desmarcar-tomado-${medicacao.id}-${dose.key}'),
            label: 'Desmarcar como tomado',
            icon: 'undo-2',
            iconSpacing: 14,
            height: 32,
            variant: AppButtonVariant.outline,
            onPressed: () => onUnmarkTaken(dose),
          )
        : AppButton(
            key: ValueKey('marcar-tomado-${medicacao.id}-${dose.key}'),
            label: 'Marcar como tomado',
            icon: 'check',
            // `gap-1.5` do botão `sm` + `mr-2` do ícone.
            iconSpacing: 14,
            height: 32,
            color: colors.success,
            onPressed: () => onMarkTaken(dose),
          );

    final List<Widget> body;
    if (doses.isEmpty) {
      final schedules = medicacao.schedules;
      body = [
        if (schedules.isEmpty)
          clockRow(_semHorario)
        else
          for (var i = 0; i < schedules.length; i++) ...[
            if (i > 0) const SizedBox(height: 4),
            clockRow(schedules[i].label),
          ],
        const SizedBox(height: 4),
        frequency,
      ];
    } else if (doses.length == 1) {
      final dose = doses.single;
      body = [
        clockRow(dose.time ?? _semHorario),
        const SizedBox(height: 4),
        frequency,
        const SizedBox(height: 12),
        button(dose),
      ];
    } else {
      body = [
        for (var i = 0; i < doses.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          clockRow(doses[i].time ?? _semHorario, taken: doses[i].taken),
          const SizedBox(height: 8),
          button(doses[i]),
        ],
        const SizedBox(height: 8),
        frequency,
      ];
    }

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(AppRadius.card),
            ),
            child: LucideIcon('pill', size: 28, color: tint),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    // Em cards estreitos (ex.: tela de 320px), o badge
                    // "Tomado" desce para baixo da dosagem, para o nome
                    // caber ao lado de editar e excluir.
                    final badgeBelow = constraints.maxWidth < 240;
                    final badge = AppBadge(
                      key: ValueKey('tomado-medicacao-${medicacao.id}'),
                      label: 'Tomado',
                      icon: 'check',
                      backgroundColor: colors.success,
                      foregroundColor: Colors.white,
                    );
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                medicacao.name,
                                style: AppTypography.inter(
                                  size: 18,
                                  lineHeight: 28,
                                  weight: FontWeight.w600,
                                  color: colors.cardForeground,
                                ),
                              ),
                              Text(
                                medicacao.dosage,
                                style: small.copyWith(
                                  color: colors.mutedForeground,
                                ),
                              ),
                              if (allTaken && badgeBelow) ...[
                                const SizedBox(height: 4),
                                badge,
                              ],
                            ],
                          ),
                        ),
                        if (allTaken && !badgeBelow) ...[
                          const SizedBox(width: 8),
                          badge,
                        ],
                        const SizedBox(width: 8),
                        AppIconActionButton(
                          key: ValueKey('editar-medicacao-${medicacao.id}'),
                          icon: 'pen',
                          color: colors.mutedForeground,
                          semanticLabel: 'Editar ${medicacao.name}',
                          onTap: onEdit,
                        ),
                        const SizedBox(width: 8),
                        AppIconActionButton(
                          key: ValueKey('excluir-medicacao-${medicacao.id}'),
                          icon: 'trash-2',
                          color: colors.destructive,
                          semanticLabel: 'Excluir ${medicacao.name}',
                          onTap: onDelete,
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 8),
                ...body,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Card informativo "Lembre-se": fundo `accent` a 10%, sem borda visível
/// (o `border-0` do Card prevalece), 💡 de 24px a 12px (`gap-3`) do título
/// (16px/500) e, 4px abaixo (`mb-1`), do texto (14px, `muted-foreground`).
///
/// Os lembretes são locais, um por horário cadastrado (exceto "Quando
/// necessário"), sincronizados com a API.
class LembreteInfoCard extends StatelessWidget {
  const LembreteInfoCard({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    return AppCard(
      padding: const EdgeInsets.all(16),
      color: colors.accent.withValues(alpha: 0.1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('💡', style: AppTypography.inter(size: 24, lineHeight: 32)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Lembre-se',
                  style: AppTypography.inter(
                    size: 16,
                    lineHeight: 24,
                    weight: FontWeight.w500,
                    color: colors.cardForeground,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Você receberá notificações automáticas nos horários '
                  'programados para cada medicamento.',
                  style: AppTypography.inter(
                    size: 14,
                    lineHeight: 20,
                    color: colors.mutedForeground,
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
