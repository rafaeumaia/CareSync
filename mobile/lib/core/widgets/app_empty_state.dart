import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import 'lucide_icon.dart';

/// Estado vazio de lista do protótipo (`text-center py-12`): ícone lucide
/// opcional de 64px em `muted-foreground`, 16px acima (`mb-4`) do texto
/// centralizado de 16px em `muted-foreground`.
///
/// Com [title], ele vem antes (16px/600, `foreground`), 4px acima da
/// mensagem, que passa a 14px.
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.message,
    this.icon,
    this.title,
  });

  final String message;
  final String? icon;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            LucideIcon(icon!, size: 64, color: colors.mutedForeground),
            const SizedBox(height: 16),
          ],
          if (title != null) ...[
            Text(
              title!,
              textAlign: TextAlign.center,
              style: AppTypography.inter(
                size: 16,
                lineHeight: 24,
                weight: FontWeight.w600,
                color: colors.foreground,
              ),
            ),
            const SizedBox(height: 4),
          ],
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTypography.inter(
              size: title == null ? 16 : 14,
              lineHeight: title == null ? 24 : 20,
              color: colors.mutedForeground,
            ),
          ),
        ],
      ),
    );
  }
}
