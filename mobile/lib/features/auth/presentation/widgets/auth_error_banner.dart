import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/lucide_icon.dart';

/// Faixa de erro dos formulários de autenticação (Login e Cadastro): fundo
/// `destructive` a 10%, cantos de 10px, ícone de alerta de 16px e texto de
/// 14px em `destructive`. Anunciada a leitores de tela.
class AuthErrorBanner extends StatelessWidget {
  const AuthErrorBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final destructive = context.careSyncColors.destructive;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: destructive.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: LucideIcon('circle-alert', size: 16, color: destructive),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: AppTypography.inter(
                  size: 14,
                  lineHeight: 20,
                  color: destructive,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
