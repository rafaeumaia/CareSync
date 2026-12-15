import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_typography.dart';
import 'lucide_icon.dart';

/// Botão de filtro que abre as opções (ex.: num bottom sheet): mostra a
/// opção atual (14px/500, com reticências se não couber) e o chevron para
/// baixo. Fundo `card` com borda; com [active] (filtro diferente do
/// padrão), borda e texto `primary` sobre `primary` a 10%. Altura de 40px.
class AppFilterButton extends StatelessWidget {
  const AppFilterButton({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
    this.active = false,
  });

  final String label;

  /// Lido por leitores de tela (ex.: "Classificação: Mais recentes").
  final String semanticLabel;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final foreground = active ? colors.primary : colors.foreground;
    final radius = BorderRadius.circular(AppRadius.button);
    return Semantics(
      button: true,
      label: semanticLabel,
      hint: 'Toque para alterar',
      excludeSemantics: true,
      child: Material(
        color: active ? colors.primary.withValues(alpha: 0.1) : colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: active ? colors.primary : colors.border),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: SizedBox(
            height: 40,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.inter(
                        size: 14,
                        lineHeight: 20,
                        weight: FontWeight.w500,
                        color: foreground,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  LucideIcon(
                    'chevron-down',
                    size: 16,
                    color: active ? colors.primary : colors.mutedForeground,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
