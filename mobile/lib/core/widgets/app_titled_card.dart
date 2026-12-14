import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import 'app_card.dart';
import 'lucide_icon.dart';

/// Card com cabeçalho do protótipo (`Card` + `CardHeader` + `CardTitle
/// className="flex items-center gap-2"` + `CardContent`): ícone lucide de
/// 20px a 8px do título de 16px (`leading-none`), padding de 24px e 24px
/// entre o cabeçalho e o [child] (`gap-6`). Sem [icon], o título fica
/// sozinho (`CardTitle` sem classes).
class AppTitledCard extends StatelessWidget {
  const AppTitledCard({
    super.key,
    this.icon,
    this.iconColor,
    required this.title,
    required this.child,
    this.titleSize = 16,
    this.trailing,
  });

  final String? icon;
  final Color? iconColor;
  final String title;
  final Widget child;

  /// Tamanho do título (`leading-none`); 18px com `text-lg`.
  final double titleSize;

  /// Ação discreta à direita do título (ex.: editar), fora do protótipo.
  final Widget? trailing;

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
              if (icon != null) ...[
                LucideIcon(icon!, size: 20, color: iconColor),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  title,
                  style: AppTypography.inter(
                    size: titleSize,
                    lineHeight: titleSize,
                    color: colors.cardForeground,
                  ),
                ),
              ),
              if (trailing case final trailing?) ...[const Spacer(), trailing],
            ],
          ),
          const SizedBox(height: 24),
          child,
        ],
      ),
    );
  }
}
