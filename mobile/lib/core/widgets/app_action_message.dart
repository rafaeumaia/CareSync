import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import 'app_button.dart';
import 'app_empty_state.dart';

/// Mensagem de uma tela sem conteúdo para mostrar (falha ao carregar, conta
/// sem pessoas cuidadas...) com uma ação: o estado vazio padrão das listas
/// (com [icon]) ou só o texto, e um botão outline de 36px (ex.: "Tentar
/// novamente").
class AppActionMessage extends StatelessWidget {
  const AppActionMessage({
    super.key,
    required this.message,
    required this.actionLabel,
    required this.actionIcon,
    required this.onAction,
    this.icon,
  });

  final String message;
  final String actionLabel;
  final String actionIcon;
  final VoidCallback onAction;
  final String? icon;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null)
          AppEmptyState(message: message, icon: icon)
        else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: AppTypography.inter(
                size: 16,
                lineHeight: 24,
                color: context.careSyncColors.mutedForeground,
              ),
            ),
          ),
        AppButton(
          label: actionLabel,
          icon: actionIcon,
          height: 36,
          variant: AppButtonVariant.outline,
          onPressed: onAction,
        ),
      ],
    );
  }
}
