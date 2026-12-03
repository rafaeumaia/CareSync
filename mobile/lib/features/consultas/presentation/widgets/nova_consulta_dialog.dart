import 'package:flutter/material.dart';

import '../../../../core/api/api_exception.dart';
import '../../../../core/utils/date_formatters.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_error_banner.dart';
import '../../../../core/widgets/app_picker_field.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../domain/consulta.dart';
import '../../state/consultas_providers.dart' show SemPacienteAtivoException;

/// Estado do formulário de consulta.
///
/// Em "Nova Consulta" fica com a tela (não com o diálogo), como o
/// `formData` do protótipo: fechar o diálogo sem adicionar mantém o que foi
/// digitado, e adicionar limpa o formulário. Em "Editar Consulta" é um
/// formulário novo, preenchido com a consulta ([NovaConsultaForm.fromConsulta])
/// e descartado ao fechar, sem salvar nada.
class NovaConsultaForm {
  NovaConsultaForm();

  NovaConsultaForm.fromConsulta(Consulta consulta) {
    doctor.text = consulta.doctor;
    specialty.text = consulta.specialty;
    location.text = consulta.location;
    notes.text = consulta.notes ?? '';
    date.value = consulta.date;
    time.value = _parseHhMm(consulta.time);
  }

  /// `HH:mm` → horário; vazio ou inválido → sem horário.
  static TimeOfDay? _parseHhMm(String value) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value);
    if (match == null) return null;
    return TimeOfDay(
      hour: int.parse(match.group(1)!),
      minute: int.parse(match.group(2)!),
    );
  }

  final doctor = TextEditingController();
  final specialty = TextEditingController();
  final location = TextEditingController();
  final notes = TextEditingController();
  final date = ValueNotifier<DateTime?>(null);
  final time = ValueNotifier<TimeOfDay?>(null);

  ConsultaDraft toDraft() => ConsultaDraft(
    doctor: doctor.text,
    specialty: specialty.text,
    date: date.value!,
    time: time.value == null
        ? ''
        : formatHhMm(time.value!.hour, time.value!.minute),
    location: location.text,
    notes: notes.text,
  );

  void reset() {
    for (final c in [doctor, specialty, location, notes]) {
      c.clear();
    }
    date.value = null;
    time.value = null;
  }

  void dispose() {
    for (final c in [doctor, specialty, location, notes]) {
      c.dispose();
    }
    date.dispose();
    time.dispose();
  }
}

/// Abre o diálogo "Nova Consulta". [onAdd] recebe os dados ao tocar em
/// "Adicionar Consulta"; só depois do sucesso o diálogo fecha e o
/// formulário é limpo. Com erro, ele continua aberto, com o que foi
/// digitado e a mensagem (no campo certo, quando a API indica o campo).
Future<void> showNovaConsultaDialog({
  required BuildContext context,
  required NovaConsultaForm form,
  required DateTime today,
  required Future<void> Function(ConsultaDraft draft) onAdd,
}) {
  return showAppDialog<void>(
    context: context,
    title: 'Nova Consulta',
    builder: (dialogContext) => _ConsultaFormFields(
      form: form,
      today: today,
      submitLabel: 'Adicionar Consulta',
      resetOnSuccess: true,
      notFoundMessage: 'Esta pessoa cuidada não está mais disponível.',
      onSubmit: onAdd,
    ),
  );
}

/// Abre "Editar Consulta": o mesmo formulário, preenchido com [consulta].
/// [onSave] recebe todos os campos do formulário ao tocar em "Salvar
/// Alterações"; fechar o diálogo (X ou voltar) descarta as mudanças.
Future<void> showEditarConsultaDialog({
  required BuildContext context,
  required Consulta consulta,
  required DateTime today,
  required Future<void> Function(ConsultaDraft draft) onSave,
}) {
  return showAppDialog<void>(
    context: context,
    title: 'Editar Consulta',
    builder: (dialogContext) =>
        _EditarConsultaFields(consulta: consulta, today: today, onSave: onSave),
  );
}

/// Mensagem de uma consulta removida por outra pessoa enquanto era vista.
const consultaIndisponivelMessage = 'Esta consulta não está mais disponível.';

/// Formulário de edição: criado com os dados da consulta e liberado quando
/// o diálogo sai da tela (salvando ou não).
class _EditarConsultaFields extends StatefulWidget {
  const _EditarConsultaFields({
    required this.consulta,
    required this.today,
    required this.onSave,
  });

  final Consulta consulta;
  final DateTime today;
  final Future<void> Function(ConsultaDraft draft) onSave;

  @override
  State<_EditarConsultaFields> createState() => _EditarConsultaFieldsState();
}

class _EditarConsultaFieldsState extends State<_EditarConsultaFields> {
  late final _form = NovaConsultaForm.fromConsulta(widget.consulta);

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ConsultaFormFields(
    form: _form,
    today: widget.today,
    submitLabel: 'Salvar Alterações',
    resetOnSuccess: false,
    notFoundMessage: consultaIndisponivelMessage,
    onSubmit: widget.onSave,
  );
}

/// Campos da API ligados aos campos do formulário.
const _apiFields = {
  'doctor': 'doctor',
  'specialty': 'specialty',
  'date': 'date',
  'time': 'time',
  'location': 'location',
  'notes': 'notes',
};

class _ConsultaFormFields extends StatefulWidget {
  const _ConsultaFormFields({
    required this.form,
    required this.today,
    required this.submitLabel,
    required this.resetOnSuccess,
    required this.notFoundMessage,
    required this.onSubmit,
  });

  final NovaConsultaForm form;
  final DateTime today;
  final String submitLabel;
  final bool resetOnSuccess;
  final String notFoundMessage;
  final Future<void> Function(ConsultaDraft draft) onSubmit;

  @override
  State<_ConsultaFormFields> createState() => _ConsultaFormFieldsState();
}

class _ConsultaFormFieldsState extends State<_ConsultaFormFields> {
  NovaConsultaForm get form => widget.form;

  var _submitting = false;
  Map<String, String> _fieldErrors = const {};
  String? _error;

  Future<void> _pickDate(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: form.date.value ?? widget.today,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
    );
    if (picked != null) form.date.value = picked;
  }

  Future<void> _pickTime(BuildContext context) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: form.time.value ?? TimeOfDay.now(),
    );
    if (picked != null) form.time.value = picked;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    // Sem data a consulta não entraria em nenhuma das abas (no protótipo ela
    // simplesmente desaparece); em vez disso, o seletor de data é aberto.
    if (form.date.value == null) {
      await _pickDate(context);
      return;
    }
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
        notFound: widget.notFoundMessage,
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
    // Fechado durante o envio: a consulta foi salva, nada mais a fazer aqui.
    if (!mounted) return;
    if (widget.resetOnSuccess) form.reset();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 16);
    return Padding(
      // `space-y-4 py-4`.
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppTextField(
            label: 'Médico',
            placeholder: 'Nome do médico',
            variant: AppInputVariant.standard,
            controller: form.doctor,
            errorText: _fieldErrors['doctor'],
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
          ),
          gap,
          AppTextField(
            label: 'Especialidade',
            placeholder: 'Ex: Cardiologia',
            variant: AppInputVariant.standard,
            controller: form.specialty,
            errorText: _fieldErrors['specialty'],
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
          ),
          gap,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ValueListenableBuilder(
                  valueListenable: form.date,
                  builder: (context, date, _) => AppPickerField(
                    label: 'Data',
                    value: date == null ? null : formatDdMmYyyy(date),
                    emptyText: 'dd/mm/aaaa',
                    icon: 'calendar',
                    errorText: _fieldErrors['date'],
                    onTap: () => _pickDate(context),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: ValueListenableBuilder(
                  valueListenable: form.time,
                  builder: (context, time, _) => AppPickerField(
                    label: 'Horário',
                    value: time == null
                        ? null
                        : formatHhMm(time.hour, time.minute),
                    emptyText: '--:--',
                    icon: 'clock',
                    errorText: _fieldErrors['time'],
                    onTap: () => _pickTime(context),
                  ),
                ),
              ),
            ],
          ),
          gap,
          AppTextField(
            label: 'Local',
            placeholder: 'Clínica ou hospital',
            variant: AppInputVariant.standard,
            controller: form.location,
            errorText: _fieldErrors['location'],
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
          ),
          gap,
          AppTextField(
            label: 'Observações',
            placeholder: 'Informações adicionais...',
            variant: AppInputVariant.multiline,
            controller: form.notes,
            errorText: _fieldErrors['notes'],
            textCapitalization: TextCapitalization.sentences,
          ),
          if (_error case final error?) ...[
            gap,
            AppErrorBanner(message: error),
          ],
          gap,
          AppButton(
            label: _submitting ? 'Salvando...' : widget.submitLabel,
            height: 36,
            loading: _submitting,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}
