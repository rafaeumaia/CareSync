import 'package:flutter/material.dart';

import '../../../../core/api/api_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_formatters.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_error_banner.dart';
import '../../../../core/widgets/app_picker_field.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../pacientes/domain/paciente.dart';
import '../../../pacientes/presentation/widgets/condicoes_editor.dart';
import '../../../pacientes/presentation/widgets/meta_agua_field.dart';

/// Abre "Editar Perfil" (`PerfilScreen.tsx`): nome completo, data de
/// nascimento, endereço e observações médicas, preenchidos com [paciente],
/// e "Salvar Alterações". Devolve `true` se as alterações foram salvas.
///
/// Além do protótipo (aprovado): "Condições de saúde" (lista livre, com
/// adicionar, editar e remover; salvar sem nenhuma apaga todas) e "Meta
/// diária de água (ml)", o mesmo campo da Hidratação.
///
/// No protótipo os campos alteravam o perfil a cada tecla (fechar o diálogo
/// não desfazia nada). Aqui o diálogo edita uma cópia: só "Salvar
/// Alterações" chama [onSave]; fechar pelo X, por fora ou pelo voltar
/// descarta as alterações. Durante o envio à API o botão mostra
/// "Salvando..." (sem envio duplo); erros aparecem no diálogo, que continua
/// aberto com o que foi digitado.
Future<bool> showEditarPerfilDialog({
  required BuildContext context,
  required Paciente paciente,
  required DateTime today,
  required Future<void> Function(PacienteUpdate update) onSave,
}) async {
  final saved = await showAppDialog<bool>(
    context: context,
    title: 'Editar Perfil',
    builder: (_) =>
        _EditarPerfilFields(paciente: paciente, today: today, onSave: onSave),
  );
  return saved ?? false;
}

class _EditarPerfilFields extends StatefulWidget {
  const _EditarPerfilFields({
    required this.paciente,
    required this.today,
    required this.onSave,
  });

  final Paciente paciente;
  final DateTime today;
  final Future<void> Function(PacienteUpdate update) onSave;

  @override
  State<_EditarPerfilFields> createState() => _EditarPerfilFieldsState();
}

class _EditarPerfilFieldsState extends State<_EditarPerfilFields> {
  late final _name = TextEditingController(text: widget.paciente.name);
  late final _address = TextEditingController(text: widget.paciente.address);
  late final _observations = TextEditingController(
    text: widget.paciente.observations,
  );
  late final _waterGoal = TextEditingController(
    text: '${widget.paciente.dailyWaterGoalMl}',
  );
  late List<String> _conditions = widget.paciente.conditions;
  late DateTime? _birthDate = widget.paciente.birthDate;
  var _submitting = false;
  Map<String, String> _fieldErrors = const {};
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _observations.dispose();
    _waterGoal.dispose();
    super.dispose();
  }

  Future<void> _pickBirthDate() async {
    if (_submitting) return;
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(widget.today.year - 70),
      firstDate: DateTime(1900),
      lastDate: widget.today,
      helpText: 'Data de nascimento',
    );
    if (picked != null && mounted) setState(() => _birthDate = picked);
  }

  Future<void> _save() async {
    if (_submitting) return;
    final goalError = MetaAgua.validar(_waterGoal.text);
    if (goalError != null) {
      setState(() => _fieldErrors = {'waterGoal': goalError});
      return;
    }
    setState(() {
      _submitting = true;
      _fieldErrors = const {};
      _error = null;
    });
    try {
      await widget.onSave(
        PacienteUpdate(
          name: _name.text.trim(),
          birthDate: _birthDate,
          address: _address.text.trim(),
          observations: _observations.text.trim(),
          conditions: normalizarCondicoes(_conditions),
          dailyWaterGoalMl: int.parse(_waterGoal.text.trim()),
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (!mounted) return;
      final errors = formErrorsFor(error, const {
        'full_name': 'name',
        'birth_date': 'birthDate',
        'address': 'address',
        'medical_notes': 'observations',
        'conditions': 'conditions',
        'daily_water_goal_ml': 'waterGoal',
      }, notFound: 'Esta pessoa cuidada não está mais disponível.');
      setState(() {
        _submitting = false;
        _fieldErrors = errors.fields;
        _error = errors.general;
      });
    }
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
            errorText: _fieldErrors['name'],
          ),
          gap,
          AppPickerField(
            label: 'Data de nascimento',
            value: birthDate == null ? null : formatDdMmYyyy(birthDate),
            emptyText: 'dd/mm/aaaa',
            icon: 'calendar',
            onTap: _pickBirthDate,
          ),
          if (_fieldErrors['birthDate'] case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                error,
                style: AppTypography.inter(
                  size: 14,
                  lineHeight: 20,
                  color: context.careSyncColors.destructive,
                ),
              ),
            ),
          gap,
          AppTextField(
            label: 'Endereço',
            variant: AppInputVariant.standard,
            controller: _address,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            errorText: _fieldErrors['address'],
          ),
          gap,
          CondicoesEditor(
            initial: widget.paciente.conditions,
            enabled: !_submitting,
            errorText: _fieldErrors['conditions'],
            onChanged: (value) => _conditions = value,
          ),
          gap,
          MetaAguaField(
            controller: _waterGoal,
            errorText: _fieldErrors['waterGoal'],
            onChanged: (_) {
              if (_fieldErrors.containsKey('waterGoal')) {
                setState(
                  () => _fieldErrors = {..._fieldErrors}..remove('waterGoal'),
                );
              }
            },
          ),
          gap,
          AppTextField(
            label: 'Observações médicas',
            variant: AppInputVariant.multiline,
            controller: _observations,
            textCapitalization: TextCapitalization.sentences,
            errorText: _fieldErrors['observations'],
          ),
          if (_error case final error?) ...[
            gap,
            AppErrorBanner(message: error),
          ],
          gap,
          AppButton(
            label: _submitting ? 'Salvando...' : 'Salvar Alterações',
            height: 36,
            loading: _submitting,
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}
