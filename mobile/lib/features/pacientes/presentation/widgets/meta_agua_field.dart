import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../domain/paciente.dart';

/// Campo "Meta diária de água (ml)" (melhoria aprovada, fora do protótipo),
/// o mesmo no cadastro da pessoa, no "Editar Perfil" e na edição pela
/// Hidratação: só dígitos, com o equivalente em litros abaixo (a partir de
/// 1000ml) e a orientação discreta de que a meta vem do profissional de
/// saúde. O app não sugere nem calcula uma quantidade.
class MetaAguaField extends StatelessWidget {
  const MetaAguaField({
    super.key,
    required this.controller,
    this.errorText,
    this.onChanged,
    this.textInputAction,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String? errorText;
  final ValueChanged<String>? onChanged;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final hint = AppTypography.inter(
      size: 12,
      lineHeight: 16,
      color: colors.mutedForeground,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AppTextField(
          key: const ValueKey('meta-agua-field'),
          label: 'Meta diária de água (ml)',
          placeholder: 'Ex: ${MetaAgua.padraoMl}',
          variant: AppInputVariant.standard,
          controller: controller,
          keyboardType: TextInputType.number,
          textInputAction: textInputAction,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(5),
          ],
          errorText: errorText,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            final ml = int.tryParse(value.text);
            if (ml == null || ml < 1000) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Equivale a ${MetaAgua.formatarLitros(ml)} por dia',
                key: const ValueKey('meta-agua-litros'),
                style: hint,
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        Text(MetaAgua.orientacao, style: hint),
      ],
    );
  }
}
