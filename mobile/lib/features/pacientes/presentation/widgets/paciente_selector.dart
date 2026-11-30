import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/current_user.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_formatters.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_header.dart';
import '../../../../core/widgets/app_picker_field.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/lucide_icon.dart';
import '../../domain/paciente.dart';
import '../../state/pacientes_providers.dart';

/// "Cuidando de Maria da Silva Santos ▾" (14px: rótulo em
/// `muted-foreground`, nome em `primary` 600 e a seta de 16px). Tocar abre
/// a escolha da pessoa cuidada.
class PacienteAtivoSelector extends ConsumerWidget {
  const PacienteAtivoSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.careSyncColors;
    final paciente = ref.watch(pacienteAtivoProvider);
    if (paciente == null) return const SizedBox.shrink();
    final small = AppTypography.inter(size: 14, lineHeight: 20);

    return Semantics(
      button: true,
      label: 'Cuidando de ${paciente.name}. Trocar pessoa cuidada',
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('paciente-ativo-selector'),
        behavior: HitTestBehavior.opaque,
        onTap: () => showEscolherPacienteDialog(context: context, ref: ref),
        child: Row(
          children: [
            Text(
              'Cuidando de ',
              style: small.copyWith(color: colors.mutedForeground),
            ),
            Flexible(
              child: Text(
                paciente.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: small.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 4),
            LucideIcon('chevron-down', size: 16, color: colors.primary),
          ],
        ),
      ),
    );
  }
}

/// Diálogo "Pessoa cuidada": as pessoas da conta (a ativa com borda
/// `primary` e check) e "Adicionar pessoa cuidada". Escolher uma pessoa a
/// torna ativa em todo o app.
Future<void> showEscolherPacienteDialog({
  required BuildContext context,
  required WidgetRef ref,
}) {
  return showAppDialog<void>(
    context: context,
    title: 'Pessoa cuidada',
    builder: (dialogContext) => _EscolherPaciente(
      onAdd: () {
        Navigator.of(dialogContext).pop();
        showAdicionarPacienteDialog(context: context, ref: ref);
      },
    ),
  );
}

class _EscolherPaciente extends ConsumerWidget {
  const _EscolherPaciente({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.careSyncColors;
    final pacientes = ref.watch(pacientesProvider).value ?? const [];
    final activeId = ref.watch(pacienteAtivoIdProvider);
    final today = ref.watch(currentDateProvider);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final paciente in pacientes) ...[
            _PacienteOption(
              paciente: paciente,
              today: today,
              selected: paciente.id == activeId,
              onTap: () {
                ref.read(pacienteAtivoIdProvider.notifier).select(paciente.id);
                Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 4),
          AppButton(
            label: 'Adicionar pessoa cuidada',
            icon: 'plus',
            height: 36,
            variant: AppButtonVariant.outline,
            onPressed: onAdd,
          ),
          if (pacientes.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Nenhuma pessoa cuidada cadastrada.',
                textAlign: TextAlign.center,
                style: AppTypography.inter(
                  size: 14,
                  lineHeight: 20,
                  color: colors.mutedForeground,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Uma pessoa na escolha: avatar com as iniciais (`accent`, como o do
/// header), nome (16px/500) e idade (14px, `muted-foreground`); a ativa tem
/// borda `primary` e check.
class _PacienteOption extends StatelessWidget {
  const _PacienteOption({
    required this.paciente,
    required this.today,
    required this.selected,
    required this.onTap,
  });

  final Paciente paciente;
  final DateTime today;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final age = paciente.ageOn(today);
    return Semantics(
      button: true,
      selected: selected,
      label: paciente.name,
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('paciente-${paciente.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(AppRadius.item),
            border: Border.all(
              color: selected ? colors.primary : colors.border,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.accent,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  initialsOf(paciente.name),
                  style: AppTypography.inter(
                    size: 14,
                    lineHeight: 20,
                    weight: FontWeight.w500,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      paciente.name,
                      style: AppTypography.inter(
                        size: 16,
                        lineHeight: 24,
                        weight: FontWeight.w500,
                        color: colors.foreground,
                      ),
                    ),
                    if (age != null)
                      Text(
                        '$age anos',
                        style: AppTypography.inter(
                          size: 14,
                          lineHeight: 20,
                          color: colors.mutedForeground,
                        ),
                      ),
                  ],
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 8),
                LucideIcon('check', size: 20, color: colors.primary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Diálogo "Adicionar pessoa cuidada": nome completo e data de nascimento
/// (ambos obrigatórios: "Adicionar" só habilita com os dois). Ao adicionar,
/// a pessoa passa a ser a ativa e aparece o toast.
Future<void> showAdicionarPacienteDialog({
  required BuildContext context,
  required WidgetRef ref,
}) {
  return showAppDialog<void>(
    context: context,
    title: 'Adicionar pessoa cuidada',
    builder: (_) => _AdicionarPacienteFields(
      today: ref.read(currentDateProvider),
      onAdd: (draft) async {
        final paciente = await ref.read(pacientesProvider.notifier).add(draft);
        ref.read(pacienteAtivoIdProvider.notifier).select(paciente.id);
        if (context.mounted) {
          showAppSuccessToast(context, 'Pessoa cuidada adicionada!');
        }
      },
    ),
  );
}

class _AdicionarPacienteFields extends StatefulWidget {
  const _AdicionarPacienteFields({required this.today, required this.onAdd});

  final DateTime today;
  final ValueChanged<PacienteDraft> onAdd;

  @override
  State<_AdicionarPacienteFields> createState() =>
      _AdicionarPacienteFieldsState();
}

class _AdicionarPacienteFieldsState extends State<_AdicionarPacienteFields> {
  final _name = TextEditingController();
  DateTime? _birthDate;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickBirthDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(widget.today.year - 70),
      firstDate: DateTime(1900),
      lastDate: widget.today,
      helpText: 'Data de nascimento',
    );
    if (picked != null && mounted) setState(() => _birthDate = picked);
  }

  @override
  Widget build(BuildContext context) {
    final birthDate = _birthDate;
    final valid = _name.text.trim().isNotEmpty && birthDate != null;
    return Padding(
      // `space-y-4 py-4`.
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppTextField(
            label: 'Nome completo',
            placeholder: 'Ex: Maria da Silva',
            variant: AppInputVariant.standard,
            controller: _name,
            keyboardType: TextInputType.name,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
          ),
          const SizedBox(height: 16),
          AppPickerField(
            label: 'Data de nascimento',
            value: birthDate == null ? null : formatDdMmYyyy(birthDate),
            emptyText: 'dd/mm/aaaa',
            icon: 'calendar',
            onTap: _pickBirthDate,
          ),
          const SizedBox(height: 16),
          AppButton(
            label: 'Adicionar',
            height: 36,
            onPressed: valid
                ? () {
                    Navigator.of(context).pop();
                    widget.onAdd(
                      PacienteDraft(
                        name: _name.text.trim(),
                        birthDate: birthDate,
                      ),
                    );
                  }
                : null,
          ),
        ],
      ),
    );
  }
}
