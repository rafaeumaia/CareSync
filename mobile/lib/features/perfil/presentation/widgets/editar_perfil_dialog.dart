import 'package:flutter/material.dart';

import '../../../../core/utils/date_formatters.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_picker_field.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../pacientes/domain/paciente.dart';

/// Abre "Editar Perfil" (`PerfilScreen.tsx`): nome completo, data de
/// nascimento, endereço e observações médicas, preenchidos com [paciente],
/// e "Salvar Alterações".
///
/// No protótipo os campos alteravam o perfil a cada tecla (fechar o diálogo
/// não desfazia nada). Aqui o diálogo edita uma cópia: só "Salvar
/// Alterações" chama [onSave]; fechar pelo X, por fora ou pelo voltar
/// descarta as alterações.
Future<void> showEditarPerfilDialog({
  required BuildContext context,
  required Paciente paciente,
  required DateTime today,
  required ValueChanged<PacienteUpdate> onSave,
}) {
  return showAppDialog<void>(
    context: context,
    title: 'Editar Perfil',
    builder: (_) =>
        _EditarPerfilFields(paciente: paciente, today: today, onSave: onSave),
  );
}

class _EditarPerfilFields extends StatefulWidget {
  const _EditarPerfilFields({
    required this.paciente,
    required this.today,
    required this.onSave,
  });

  final Paciente paciente;
  final DateTime today;
  final ValueChanged<PacienteUpdate> onSave;

  @override
  State<_EditarPerfilFields> createState() => _EditarPerfilFieldsState();
}

class _EditarPerfilFieldsState extends State<_EditarPerfilFields> {
  late final _name = TextEditingController(text: widget.paciente.name);
  late final _address = TextEditingController(text: widget.paciente.address);
  late final _observations = TextEditingController(
    text: widget.paciente.observations,
  );
  late DateTime? _birthDate = widget.paciente.birthDate;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _observations.dispose();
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

  void _save() {
    Navigator.of(context).pop();
    widget.onSave(
      PacienteUpdate(
        name: _name.text.trim(),
        birthDate: _birthDate,
        address: _address.text.trim(),
        observations: _observations.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 16);
    final birthDate = _birthDate;
    return Padding(
      // `space-y-4 py-4`.
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppTextField(
            label: 'Nome completo',
            variant: AppInputVariant.standard,
            controller: _name,
            keyboardType: TextInputType.name,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
          ),
          gap,
          AppPickerField(
            label: 'Data de nascimento',
            value: birthDate == null ? null : formatDdMmYyyy(birthDate),
            emptyText: 'dd/mm/aaaa',
            icon: 'calendar',
            onTap: _pickBirthDate,
          ),
          gap,
          AppTextField(
            label: 'Endereço',
            variant: AppInputVariant.standard,
            controller: _address,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
          ),
          gap,
          AppTextField(
            label: 'Observações médicas',
            variant: AppInputVariant.multiline,
            controller: _observations,
            textCapitalization: TextCapitalization.sentences,
          ),
          gap,
          AppButton(label: 'Salvar Alterações', height: 36, onPressed: _save),
        ],
      ),
    );
  }
}
