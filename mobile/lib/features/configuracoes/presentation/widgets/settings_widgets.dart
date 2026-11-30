import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/lucide_icon.dart';
import '../../../../core/widgets/tinted_icon_circle.dart';

/// Grupo de Configurações (`space-y-3`): título em 14px/500
/// `muted-foreground`, maiúsculo e espaçado (`uppercase tracking-wide
/// px-2`), 12px acima do card com os [items] separados por linhas de 1px
/// `border` recuadas 16px (`h-px bg-border mx-4`).
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.title, required this.items});

  final String title;
  final List<Widget> items;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            title.toUpperCase(),
            style: AppTypography.inter(
              size: 14,
              lineHeight: 20,
              weight: FontWeight.w500,
              color: colors.mutedForeground,
            ).copyWith(letterSpacing: 14 * 0.025),
          ),
        ),
        const SizedBox(height: 12),
        AppCard(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.card),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Container(height: 1, color: colors.border),
                    ),
                  items[i],
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Item de Configurações (`p-4`): ícone de 20px num círculo de 40px na cor
/// do item a 10%, 12px (`gap-3`) do rótulo (16px/500) e, opcionalmente, do
/// [value] abaixo (14px, `muted-foreground`). À direita, o [trailing] (ex.:
/// switch) ou a seta `chevron-right` de 20px em `muted-foreground`.
///
/// Pressionado, fundo `secondary` a 50% (`hover:bg-secondary/50`). Como no
/// protótipo, tocar na linha de um switch não o alterna (só o switch).
class SettingsTile extends StatefulWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    this.value,
    this.trailing,
    this.onTap,
  });

  final String icon;
  final Color color;
  final String label;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  State<SettingsTile> createState() => _SettingsTileState();
}

class _SettingsTileState extends State<SettingsTile> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    return Semantics(
      button: widget.trailing == null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: widget.onTap ?? () {},
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          color: _pressed
              ? colors.secondary.withValues(alpha: 0.5)
              : colors.secondary.withValues(alpha: 0),
          child: Row(
            children: [
              TintedIconCircle(
                icon: widget.icon,
                color: widget.color,
                size: 40,
                iconSize: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.label,
                        style: AppTypography.inter(
                          size: 16,
                          lineHeight: 24,
                          weight: FontWeight.w500,
                          color: colors.cardForeground,
                        ),
                      ),
                      if (widget.value != null)
                        Text(
                          widget.value!,
                          style: AppTypography.inter(
                            size: 14,
                            lineHeight: 20,
                            color: colors.mutedForeground,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              widget.trailing ??
                  LucideIcon(
                    'chevron-right',
                    size: 20,
                    color: colors.mutedForeground,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
