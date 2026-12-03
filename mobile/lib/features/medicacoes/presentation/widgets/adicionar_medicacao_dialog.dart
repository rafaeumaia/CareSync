import 'package:flutter/material.dart';

import '../../../../core/api/api_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_formatters.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_error_banner.dart';
import '../../../../core/widgets/app_picker_field.dart';
import '../../../../core/widgets/app_select_field.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../domain/medicacao.dart';
import '../../state/medicacoes_providers.dart' show SemPacienteAtivoException;

/// Estado do formulário de medicação.
///
/// Em "Adicionar Medicação" fica com a tela (não com o diálogo), como o
/// `formData` do protótipo: fechar o diálogo sem adicionar mantém o que foi
/// preenchido, e adicionar limpa o formulário. Em "Editar Medicação" é um
/// formulário novo, preenchido com a medicação ([AdicionarMedicacaoForm.fromMedicacao]).
///
/// Os campos de horário seguem a frequência (aprovado): Diariamente, 1;
/// 2x ao dia, 2; 3x ao dia, 3; Semanalmente, os dias da semana e 1
/// horário; Quando necessário, 1 horário opcional.
class AdicionarMedicacaoForm extends ChangeNotifier {
  AdicionarMedicacaoForm() {
    name.addListener(notifyListeners);
    dosage.addListener(notifyListeners);
  }

  /// Preenchido com [medicacao]. Se ela tiver mais horários do que a
  /// frequência sugere (a API permite), todos aparecem no formulário.
  factory AdicionarMedicacaoForm.fromMedicacao(Medicacao medicacao) {
    final form = AdicionarMedicacaoForm();
    form.name.text = medicacao.name;
    form.dosage.text = medicacao.dosage;
    form._frequency = medicacao.frequency;
    final schedules = medicacao.schedules;
    if (medicacao.frequency.isWeekly) {
      form._weekdays.addAll([
        for (final s in schedules)
          if (s.weekday != null) s.weekday!,
      ]);
      if (schedules.isNotEmpty) form._times[0] = _parse(schedules.first.time);
    } else {
      final times = [for (final s in schedules) _parse(s.time)];
      for (var i = 0; i < times.length; i++) {
        if (i < form._times.length) {
          form._times[i] = times[i];
        } else {
          form._times.add(times[i]);
        }
      }
      form._editedFrequency = medicacao.frequency;
      form._editedSlots = times.length;
    }
    return form;
  }

  static TimeOfDay? _parse(String value) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value);
    if (match == null) return null;
    return TimeOfDay(
      hour: int.parse(match.group(1)!),
      minute: int.parse(match.group(2)!),
    );
  }

  final name = TextEditingController();
  final dosage = TextEditingController();
  FrequenciaMedicacao? _frequency;
  final List<TimeOfDay?> _times = [null, null, null];
  final Set<int> _weekdays = {};

  /// Na edição: a frequência original e quantos horários ela tinha.
  FrequenciaMedicacao? _editedFrequency;
  var _editedSlots = 0;

  FrequenciaMedicacao? get frequency => _frequency;
  set frequency(FrequenciaMedicacao? value) {
    _frequency = value;
    notifyListeners();
  }

  /// Quantos campos "Horário" aparecem.
  int get timeSlots {
    final f = _frequency;
    if (f == null) return 1;
    if (f == _editedFrequency && _editedSlots > f.timeSlots) {
      return _editedSlots;
    }
    return f.timeSlots;
  }

  TimeOfDay? timeAt(int index) => _times[index];

  void setTime(int index, TimeOfDay value) {
    _times[index] = value;
    notifyListeners();
  }

  Set<int> get weekdays => Set.unmodifiable(_weekdays);

  void toggleWeekday(int weekday) {
    if (!_weekdays.remove(weekday)) _weekdays.add(weekday);
    notifyListeners();
  }

  String? _hhmm(int index) => switch (_times[index]) {
    final t? => formatHhMm(t.hour, t.minute),
    null => null,
  };

  /// Índice de um horário repetido (a API não aceita), ou `null`.
  int? get duplicateTimeIndex {
    if (_frequency?.isWeekly ?? false) return null;
    final seen = <String>{};
    for (var i = 0; i < timeSlots; i++) {
      final t = _hhmm(i);
      if (t != null && !seen.add(t)) return i;
    }
    return null;
  }

  /// O botão só habilita com os campos obrigatórios preenchidos, como no
  /// protótipo.
  bool get isComplete {
    final f = _frequency;
    if (name.text.trim().isEmpty || dosage.text.trim().isEmpty || f == null) {
      return false;
    }
    if (duplicateTimeIndex != null) return false;
    if (f.isAsNeeded) return true;
    if (f.isWeekly) return _weekdays.isNotEmpty && _times[0] != null;
    for (var i = 0; i < timeSlots; i++) {
      if (_times[i] == null) return false;
    }
    return true;
  }

  MedicacaoDraft toDraft() {
    final f = _frequency!;
    final List<HorarioMedicacao> schedules;
    if (f.isWeekly) {
      schedules = [
        for (final d in _weekdays.toList()..sort())
          HorarioMedicacao(weekday: d, time: _hhmm(0)!),
      ];
    } else {
      schedules = [
        for (var i = 0; i < timeSlots; i++)
          if (_hhmm(i) case final time?) HorarioMedicacao(time: time),
      ];
    }
    return MedicacaoDraft(
      name: name.text.trim(),
      dosage: dosage.text.trim(),
      frequency: f,
      schedules: schedules,
    );
  }

  void reset() {
    name.clear();
    dosage.clear();
    _frequency = null;
    _times.setAll(0, [null, null, null]);
    _times.length = 3;
    _weekdays.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    name.dispose();
    dosage.dispose();
    super.dispose();
  }
}

/// Abre "Adicionar Medicação". [onAdd] recebe os dados ao tocar em
/// "Adicionar Medicação"; só depois do sucesso o diálogo fecha e o
/// formulário é limpo. Com erro, ele continua aberto com o que foi
/// preenchido e a mensagem.
Future<void> showAdicionarMedicacaoDialog({
  required BuildContext context,
  required AdicionarMedicacaoForm form,
  required Future<void> Function(MedicacaoDraft draft) onAdd,
}) {
  return showAppDialog<void>(
    context: context,
    title: 'Adicionar Medicação',
    builder: (dialogContext) => _MedicacaoFields(
      form: form,
      submitLabel: 'Adicionar Medicação',
      resetOnSuccess: true,
      onSubmit: onAdd,
    ),
  );
}

/// Abre "Editar Medicação": o mesmo formulário, preenchido com
/// [medicacao]. Fechar (X ou voltar) descarta as mudanças.
Future<void> showEditarMedicacaoDialog({
  required BuildContext context,
  required Medicacao medicacao,
  required Future<void> Function(MedicacaoDraft draft) onSave,
}) {
  return showAppDialog<void>(
    context: context,
    title: 'Editar Medicação',
    builder: (dialogContext) =>
        _EditarMedicacaoFields(medicacao: medicacao, onSave: onSave),
  );
}

class _EditarMedicacaoFields extends StatefulWidget {
  const _EditarMedicacaoFields({required this.medicacao, required this.onSave});

  final Medicacao medicacao;
  final Future<void> Function(MedicacaoDraft draft) onSave;

  @override
  State<_EditarMedicacaoFields> createState() => _EditarMedicacaoFieldsState();
}

class _EditarMedicacaoFieldsState extends State<_EditarMedicacaoFields> {
  late final _form = AdicionarMedicacaoForm.fromMedicacao(widget.medicacao);

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _MedicacaoFields(
    form: _form,
    submitLabel: 'Salvar Alterações',
    resetOnSuccess: false,
    onSubmit: widget.onSave,
  );
}

/// Campos da API ligados aos campos do formulário. Erros de horários vão
/// para a mensagem geral.
const _apiFields = {
  'name': 'name',
  'dosage': 'dosage',
  'frequency': 'frequency',
};

class _MedicacaoFields extends StatefulWidget {
  const _MedicacaoFields({
    required this.form,
    required this.submitLabel,
    required this.resetOnSuccess,
    required this.onSubmit,
  });

  final AdicionarMedicacaoForm form;
  final String submitLabel;
  final bool resetOnSuccess;
  final Future<void> Function(MedicacaoDraft draft) onSubmit;

  @override
  State<_MedicacaoFields> createState() => _MedicacaoFieldsState();
}

class _MedicacaoFieldsState extends State<_MedicacaoFields> {
  AdicionarMedicacaoForm get form => widget.form;

  var _submitting = false;
  Map<String, String> _fieldErrors = const {};
  String? _error;

  Future<void> _pickTime(int index) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: form.timeAt(index) ?? TimeOfDay.now(),
    );
    if (picked != null) form.setTime(index, picked);
  }

  Future<void> _submit() async {
    if (_submitting || !form.isComplete) return;
    setState(() {
      _submitting = true;
      _fieldErrors = const {};
      _error = null;
    });
    try {
      await widget.onSubmit(form.toDraft());
    } on Object catch (error) {
      if (!mounted) return;
      final errors = formErrorsFor(
        error,
        _apiFields,
        notFound: 'Este medicamento não está mais disponível.',
      );
      setState(() {
        _submitting = false;
        _fieldErrors = errors.fields;
        _error = error is SemPacienteAtivoException
            ? SemPacienteAtivoException.message
            : errors.general;
      });
      return;
    }
    if (!mounted) return;
    if (widget.resetOnSuccess) form.reset();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 16);
    return ListenableBuilder(
      listenable: form,
      builder: (context, _) {
        final frequency = form.frequency;
        final slots = form.timeSlots;
        final duplicate = form.duplicateTimeIndex;
        String timeLabel(int i) {
          if (slots > 1) return 'Horário ${i + 1}';
          return frequency?.isAsNeeded ?? false
              ? 'Horário (opcional)'
              : 'Horário';
        }

        return Padding(
          // `space-y-4 py-4`.
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              AppTextField(
                label: 'Nome do medicamento',
                placeholder: 'Ex: Losartana',
                variant: AppInputVariant.standard,
                controller: form.name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                errorText: _fieldErrors['name'],
              ),
              gap,
              AppTextField(
                label: 'Dosagem',
                placeholder: 'Ex: 50mg',
                variant: AppInputVariant.standard,
                controller: form.dosage,
                textInputAction: TextInputAction.done,
                errorText: _fieldErrors['dosage'],
              ),
              gap,
              AppSelectField(
                label: 'Frequência',
                placeholder: 'Selecione a frequência',
                options: frequenciasMedicacao,
                value: frequency?.label,
                onChanged: (value) =>
                    form.frequency = FrequenciaMedicacao.fromLabel(value),
              ),
              if (_fieldErrors['frequency'] case final error?) ...[
                const SizedBox(height: 8),
                AppFieldError(error),
              ],
              if (frequency?.isWeekly ?? false) ...[
                gap,
                _WeekdayPicker(
                  selected: form.weekdays,
                  onToggle: form.toggleWeekday,
                ),
              ],
              for (var i = 0; i < slots; i++) ...[
                gap,
                AppPickerField(
                  key: ValueKey('horario-medicacao-$i'),
                  label: timeLabel(i),
                  value: switch (form.timeAt(i)) {
                    final t? => formatHhMm(t.hour, t.minute),
                    null => null,
                  },
                  emptyText: '--:--',
                  icon: 'clock',
                  errorText: duplicate == i
                      ? 'Este horário já foi informado.'
                      : null,
                  onTap: () => _pickTime(i),
                ),
              ],
              if (_error case final error?) ...[
                gap,
                AppErrorBanner(message: error),
              ],
              gap,
              AppButton(
                label: _submitting ? 'Salvando...' : widget.submitLabel,
                height: 36,
                color: context.careSyncColors.success,
                loading: _submitting,
                onPressed: form.isComplete ? _submit : null,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Dias da semana de um medicamento semanal: rótulo "Dias da semana" e um
/// botão por dia (Seg–Dom), marcável, no verde das medicações.
class _WeekdayPicker extends StatelessWidget {
  const _WeekdayPicker({required this.selected, required this.onToggle});

  final Set<int> selected;
  final ValueChanged<int> onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const AppFieldLabel('Dias da semana'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var day = 1; day <= 7; day++)
              Semantics(
                button: true,
                selected: selected.contains(day),
                label: diasDaSemana[day - 1],
                excludeSemantics: true,
                child: GestureDetector(
                  key: ValueKey('dia-semana-$day'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onToggle(day),
                  child: Container(
                    width: 44,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected.contains(day)
                          ? colors.success
                          : colors.inputBackground,
                      borderRadius: BorderRadius.circular(AppRadius.button),
                      border: Border.all(
                        color: selected.contains(day)
                            ? colors.success
                            : colors.border,
                      ),
                    ),
                    child: Text(
                      diasDaSemanaCurtos[day - 1],
                      style: AppTypography.inter(
                        size: 12,
                        lineHeight: 16,
                        weight: FontWeight.w500,
                        color: selected.contains(day)
                            ? Colors.white
                            : colors.foreground,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
