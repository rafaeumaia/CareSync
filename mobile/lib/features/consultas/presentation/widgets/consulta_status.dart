import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_confirm_dialog.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../domain/consulta.dart';

/// Ícone e cor de cada situação, nos tokens do tema (claro e escuro).
({String icon, Color color}) _style(BuildContext context, ConsultaStatus s) {
  final colors = context.careSyncColors;
  return switch (s) {
    ConsultaStatus.agendada => (icon: 'clock', color: colors.primary),
    ConsultaStatus.realizada => (icon: 'check', color: colors.success),
    ConsultaStatus.cancelada => (icon: 'x', color: colors.destructive),
  };
}

/// Selo discreto com a situação da consulta (o [AppBadge] do design system
/// com fundo da cor a 10%). Tocar abre as opções de situação.
class ConsultaStatusBadge extends StatelessWidget {
  const ConsultaStatusBadge({
    super.key,
    required this.status,
    required this.onTap,
  });

  final ConsultaStatus status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = _style(context, status);
    return Semantics(
      button: true,
      label: 'Situação: ${status.label}. Alterar situação',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        // Área de toque um pouco maior que o selo, sem mudar o layout.
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: AppBadge(
            label: status.label,
            icon: style.icon,
            backgroundColor: style.color.withValues(alpha: 0.1),
            foregroundColor: style.color,
          ),
        ),
      ),
    );
  }
}

/// Mostra as mudanças de situação possíveis para [consulta] e devolve a
/// escolhida (ou `null` se o diálogo for fechado):
/// - agendada: "Marcar como realizada" ou "Cancelar consulta";
/// - realizada ou cancelada: "Voltar para agendada" (desfaz um engano).
///
/// Cancelar pede confirmação antes de devolver [ConsultaStatus.cancelada].
Future<ConsultaStatus?> showConsultaStatusDialog({
  required BuildContext context,
  required Consulta consulta,
}) async {
  final choice = await showAppDialog<ConsultaStatus>(
    context: context,
    title: 'Situação da consulta',
    builder: (dialogContext) {
      final colors = dialogContext.careSyncColors;
      void choose(ConsultaStatus s) => Navigator.of(dialogContext).pop(s);
      final options = <Widget>[
        if (consulta.status == ConsultaStatus.agendada) ...[
          AppButton(
            label: 'Marcar como realizada',
            icon: 'check',
            height: 36,
            color: colors.success,
            onPressed: () => choose(ConsultaStatus.realizada),
          ),
          AppButton(
            label: 'Cancelar consulta',
            icon: 'x',
            height: 36,
            variant: AppButtonVariant.outline,
            color: colors.destructive,
            onPressed: () => choose(ConsultaStatus.cancelada),
          ),
        ] else
          AppButton(
            label: 'Voltar para agendada',
            icon: 'undo-2',
            height: 36,
            variant: AppButtonVariant.outline,
            onPressed: () => choose(ConsultaStatus.agendada),
          ),
      ];
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < options.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              options[i],
            ],
          ],
        ),
      );
    },
  );
  if (choice != ConsultaStatus.cancelada || !context.mounted) return choice;

  final confirmed = await showAppConfirmDialog(
    context: context,
    title: 'Cancelar esta consulta?',
    description:
        'A consulta continuará na lista com a situação "Cancelada". '
        'Você pode voltar para agendada depois.',
    confirmLabel: 'Cancelar consulta',
    cancelLabel: 'Voltar',
    confirmColor: context.careSyncColors.destructive,
  );
  return confirmed ? ConsultaStatus.cancelada : null;
}
