import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Switch do protótipo (`ui/switch.tsx`, Radix):
/// - trilho de 32x18.4px (`w-8 h-[1.15rem]`), `rounded-full`, borda de 1px
///   transparente; ligado em `primary`; desligado em `switch-background`
///   (`#CBCED4`) ou, no escuro, `input/80`;
/// - bolinha de 16px que desliza 14px (`translate-x-[calc(100%-2px)]`) em
///   150ms (`transition-transform`); `card` no claro e, no escuro,
///   `card-foreground` desligado / `primary-foreground` ligado.
///
/// A área de toque é maior que o desenho (48x40), sem mudar o visual.
/// [onChanged] nulo mantém o visual normal, mas não muda nada (como um
/// `Switch` controlado sem `onCheckedChange` no protótipo).
class AppSwitch extends StatelessWidget {
  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String semanticLabel;

  /// `--switch-background` (tema claro).
  static const _uncheckedLight = Color(0xFFCBCED4);

  /// `--input` escuro (rgba(255, 255, 255, 0.1)) a 80%.
  static const _uncheckedDark = Color(0x14FFFFFF);

  static const _duration = Duration(milliseconds: 150);
  static const _curve = Cubic(0.4, 0, 0.2, 1);

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final track = value
        ? colors.primary
        : (isDark ? _uncheckedDark : _uncheckedLight);
    final thumb = !isDark
        ? colors.card
        : (value ? colors.primaryForeground : colors.cardForeground);

    return Semantics(
      toggled: value,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged?.call(!value),
        child: SizedBox(
          width: 48,
          height: 40,
          child: Center(
            child: AnimatedContainer(
              duration: _duration,
              curve: _curve,
              width: 32,
              height: 18.4,
              padding: const EdgeInsets.all(1),
              decoration: BoxDecoration(
                color: track,
                borderRadius: BorderRadius.circular(999),
              ),
              child: AnimatedAlign(
                duration: _duration,
                curve: _curve,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: AnimatedContainer(
                  duration: _duration,
                  curve: _curve,
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: thumb,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
