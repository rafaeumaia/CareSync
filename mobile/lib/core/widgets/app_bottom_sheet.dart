import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_typography.dart';
import 'lucide_icon.dart';

/// Abre um bottom sheet no visual do CareSync: fundo `background` (como os
/// diálogos), cantos superiores `rounded-2xl`, alça de arraste e altura
/// ajustada ao conteúdo (no máximo 90% da tela, com rolagem se precisar).
/// Fecha ao tocar fora, arrastar para baixo ou voltar (devolve `null`).
Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final colors = context.careSyncColors;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: colors.background,
    barrierColor: Colors.black.withValues(alpha: 0.5),
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      maxWidth: 640,
    ),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.card)),
    ),
    builder: (sheetContext) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 12, bottom: 4),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.border,
                  borderRadius: BorderRadius.circular(AppRadius.full),
                ),
              ),
            ),
            builder(sheetContext),
            const SizedBox(height: 16),
          ],
        ),
      ),
    ),
  );
}

/// Título centralizado de um bottom sheet (16px/600), com o botão de
/// voltar à esquerda quando há [onBack] (segunda etapa), e a linha
/// divisória abaixo.
class AppBottomSheetHeader extends StatelessWidget {
  const AppBottomSheetHeader({super.key, required this.title, this.onBack});

  final String title;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 52,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 56),
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.inter(
                      size: 16,
                      lineHeight: 24,
                      weight: FontWeight.w600,
                      color: colors.foreground,
                    ),
                  ),
                ),
              ),
              if (onBack != null)
                Positioned(
                  left: 8,
                  child: Semantics(
                    button: true,
                    label: 'Voltar',
                    excludeSemantics: true,
                    child: InkResponse(
                      key: const ValueKey('sheet-voltar'),
                      onTap: onBack,
                      radius: 24,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: LucideIcon(
                          'arrow-left',
                          size: 20,
                          color: colors.foreground,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Divider(height: 1, thickness: 1, color: colors.border),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// Opção de seleção única de um bottom sheet: texto de 16px à esquerda e o
/// rádio de 22px à direita (`primary` quando selecionado). A linha inteira
/// é tocável (48px ou mais) e é lida como item de um grupo exclusivo.
class AppRadioTile extends StatelessWidget {
  const AppRadioTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.trailingHint,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Texto secundário abaixo do rótulo (ex.: o intervalo escolhido).
  final String? trailingHint;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      label: trailingHint == null ? label : '$label, $trailingHint',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: AppTypography.inter(
                          size: 16,
                          lineHeight: 24,
                          color: colors.foreground,
                        ),
                      ),
                      if (trailingHint != null)
                        Text(
                          trailingHint!,
                          style: AppTypography.inter(
                            size: 14,
                            lineHeight: 20,
                            color: colors.mutedForeground,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? colors.primary : colors.mutedForeground,
                      width: 2,
                    ),
                  ),
                  child: selected
                      ? Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: colors.primary,
                            shape: BoxShape.circle,
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
