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
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/lucide_icon.dart';
import '../../domain/indicador.dart';
import '../../domain/indicator_validation.dart';
import '../../state/indicadores_providers.dart'
    show SemPacienteAtivoException, medicaoIndisponivelMessage;
import 'indicator_card.dart';

/// Abre o diálogo "Adicionar Indicador":
/// - grade 2×2 com os indicadores; o escolhido fica em [selected], que
///   pertence à tela (no protótipo a escolha continua marcada ao reabrir);
/// - escolhido um indicador, aparecem os campos de valor ("Valor", ou
///   "Sistólica" e "Diastólica" na pressão arterial), "Data e hora" e o
///   botão "Adicionar Registro". Os campos começam vazios a cada abertura;
/// - "Adicionar Registro" valida os campos ([validateIndicatorForm]); com
///   erro, mostra as mensagens e mantém o diálogo aberto; sem erro, chama
///   [onAdd] com a medição ("Salvando..." enquanto isso, sem envio duplo)
///   e fecha o diálogo só se der certo. Erros da API aparecem no campo
///   correspondente ou numa mensagem geral, com os dados digitados mantidos.
Future<void> showAdicionarIndicadorDialog({
  required BuildContext context,
  required ValueNotifier<IndicatorType?> selected,
  required Future<void> Function(IndicatorRecordDraft draft) onAdd,
  DateTime Function() clock = DateTime.now,
}) {
  return showAppDialog<void>(
    context: context,
    title: 'Adicionar Indicador',
    builder: (dialogContext) => _AdicionarIndicadorFields(
      selected: selected,
      onSubmit: onAdd,
      clock: clock,
    ),
  );
}

/// Abre "Editar Indicador": o mesmo formulário, preenchido com [record].
/// O tipo fica fixo (mostrado, mas sem escolha); dá para corrigir os
/// valores e a data/hora. "Salvar Alterações" valida como no cadastro e
/// chama [onSave]; fechar o diálogo descarta as mudanças.
Future<void> showEditarIndicadorDialog({
  required BuildContext context,
  required IndicatorRecord record,
  required Future<void> Function(IndicatorRecordDraft draft) onSave,
  DateTime Function() clock = DateTime.now,
}) {
  return showAppDialog<void>(
    context: context,
    title: 'Editar Indicador',
    builder: (dialogContext) => _AdicionarIndicadorFields(
      editing: record,
      onSubmit: onSave,
      clock: clock,
    ),
  );
}

/// Campos da API ligados aos do formulário (na pressão, a sistólica fica
/// no campo principal).
const _apiFields = {
  'value': 'value',
  'systolic': 'value',
  'diastolic': 'diastolic',
  'measured_at': 'dateTime',
};

class _AdicionarIndicadorFields extends StatefulWidget {
  const _AdicionarIndicadorFields({
    this.selected,
    this.editing,
    required this.onSubmit,
    required this.clock,
  }) : assert((selected == null) != (editing == null));

  /// Escolha do tipo no cadastro (pertence à tela).
  final ValueNotifier<IndicatorType?>? selected;

  /// Medição em edição: tipo fixo e campos preenchidos.
  final IndicatorRecord? editing;
  final Future<void> Function(IndicatorRecordDraft draft) onSubmit;
  final DateTime Function() clock;

  @override
  State<_AdicionarIndicadorFields> createState() =>
      _AdicionarIndicadorFieldsState();
}

class _AdicionarIndicadorFieldsState extends State<_AdicionarIndicadorFields> {
  final _value = TextEditingController();
  final _diastolic = TextEditingController();
  DateTime? _dateTime;
  IndicatorFormErrors _errors = const IndicatorFormErrors();
  bool _saving = false;

  /// Erro do envio sem campo correspondente (ex.: sem conexão, 409).
  String? _error;

  /// Na edição, um tipo fixo que pertence a este formulário.
  late final ValueNotifier<IndicatorType?> _selected =
      widget.selected ?? ValueNotifier(widget.editing!.type);

  bool get _isEditing => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final record = widget.editing;
    if (record != null) {
      _value.text = formatMeasurement(record.mainValue);
      if (record.diastolic case final diastolic?) {
        _diastolic.text = formatMeasurement(diastolic);
      }
      _dateTime = record.measuredAt;
    }
    _selected.addListener(_onTypeChanged);
  }

  @override
  void dispose() {
    _selected.removeListener(_onTypeChanged);
    if (widget.selected == null) _selected.dispose();
    _value.dispose();
    _diastolic.dispose();
    super.dispose();
  }

  /// Trocar o indicador descarta os erros do anterior.
  void _onTypeChanged() => setState(() {
    _errors = const IndicatorFormErrors();
    _error = null;
  });

  /// `<input type="datetime-local">`: escolhe a data e depois o horário.
  Future<void> _pickDateTime() async {
    final now = widget.clock();
    final initial = _dateTime ?? now;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year, now.month, now.day),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    setState(() {
      _dateTime = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
      _errors = IndicatorFormErrors(
        value: _errors.value,
        diastolic: _errors.diastolic,
      );
    });
  }

  Future<void> _register(IndicatorType type) async {
    if (_saving) return;
    final errors = validateIndicatorForm(
      type: type,
      valueText: _value.text,
      diastolicText: _diastolic.text,
      dateTime: _dateTime,
      now: widget.clock(),
    );
    if (!errors.isValid) {
      setState(() => _errors = errors);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final isPressure = type == IndicatorType.pressure;
    final main = parseMeasurement(_value.text)!;
    try {
      await widget.onSubmit(
        IndicatorRecordDraft(
          type: type,
          measuredAt: _dateTime!,
          value: isPressure ? null : main,
          systolic: isPressure ? main : null,
          diastolic: isPressure ? parseMeasurement(_diastolic.text) : null,
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      final errors = formErrorsFor(
        error,
        _apiFields,
        notFound: medicaoIndisponivelMessage,
      );
      setState(() {
        _saving = false;
        _errors = IndicatorFormErrors(
          value: errors.fields['value'],
          diastolic: errors.fields['diastolic'],
          dateTime: errors.fields['dateTime'],
        );
        _error = error is SemPacienteAtivoException
            ? SemPacienteAtivoException.message
            : errors.general;
      });
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 16);
    final dateTime = _dateTime;
    const numberKeyboard = TextInputType.numberWithOptions(decimal: true);
    return ValueListenableBuilder(
      valueListenable: _selected,
      builder: (context, selected, _) => Padding(
        // `space-y-4 py-4`.
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Na edição, só o tipo da medição, sem escolha.
            if (_isEditing)
              Semantics(
                label: 'Tipo: ${selected!.label} (não pode ser alterado)',
                excludeSemantics: true,
                child: _IndicatorOption(
                  key: const ValueKey('tipo-fixo'),
                  type: selected,
                  selected: true,
                ),
              )
            else
              // `grid grid-cols-2 gap-3`.
              for (
                var row = 0;
                row < IndicatorType.values.length;
                row += 2
              ) ...[
                if (row > 0) const SizedBox(height: 12),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var col = 0; col < 2; col++) ...[
                        if (col > 0) const SizedBox(width: 12),
                        Expanded(
                          child: _IndicatorOption(
                            type: IndicatorType.values[row + col],
                            selected:
                                selected == IndicatorType.values[row + col],
                            onTap: () => _selected.value =
                                IndicatorType.values[row + col],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            if (selected != null) ...[
              gap,
              if (selected == IndicatorType.pressure)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: AppTextField(
                        key: const ValueKey('campo-sistolica'),
                        label: 'Sistólica',
                        placeholder: 'mmHg',
                        variant: AppInputVariant.standard,
                        controller: _value,
                        keyboardType: numberKeyboard,
                        textInputAction: TextInputAction.next,
                        errorText: _errors.value,
                        onChanged: (_) => _clearValueError(),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: AppTextField(
                        key: const ValueKey('campo-diastolica'),
                        label: 'Diastólica',
                        placeholder: 'mmHg',
                        variant: AppInputVariant.standard,
                        controller: _diastolic,
                        keyboardType: numberKeyboard,
                        textInputAction: TextInputAction.done,
                        errorText: _errors.diastolic,
                        onChanged: (_) => _clearDiastolicError(),
                      ),
                    ),
                  ],
                )
              else
                AppTextField(
                  key: const ValueKey('campo-valor'),
                  label: 'Valor',
                  placeholder: 'Digite o valor',
                  variant: AppInputVariant.standard,
                  controller: _value,
                  keyboardType: numberKeyboard,
                  textInputAction: TextInputAction.done,
                  errorText: _errors.value,
                  onChanged: (_) => _clearValueError(),
                ),
              gap,
              AppPickerField(
                label: 'Data e hora',
                value: dateTime == null
                    ? null
                    : '${formatDdMmYyyy(dateTime)} '
                          '${formatHhMm(dateTime.hour, dateTime.minute)}',
                emptyText: 'dd/mm/aaaa --:--',
                icon: 'calendar',
                errorText: _errors.dateTime,
                onTap: _pickDateTime,
              ),
              if (_error case final error?) ...[
                gap,
                AppErrorBanner(message: error),
              ],
              gap,
              AppButton(
                label: _saving
                    ? 'Salvando...'
                    : _isEditing
                    ? 'Salvar Alterações'
                    : 'Adicionar Registro',
                height: 36,
                color: context.careSyncColors.success,
                loading: _saving,
                onPressed: _saving ? null : () => _register(selected),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _clearValueError() {
    if (_errors.value == null) return;
    setState(
      () => _errors = IndicatorFormErrors(
        diastolic: _errors.diastolic,
        dateTime: _errors.dateTime,
      ),
    );
  }

  void _clearDiastolicError() {
    if (_errors.diastolic == null) return;
    setState(
      () => _errors = IndicatorFormErrors(
        value: _errors.value,
        dateTime: _errors.dateTime,
      ),
    );
  }
}

/// Opção da grade: padding de 16px, cantos `rounded-lg`, borda de 2px
/// (`border` do tema; `success` quando escolhida, com fundo `success` a 5%;
/// `success` a 50% enquanto pressionada), ícone de 24px na cor do
/// indicador, 8px acima do nome (12px, centralizado).
class _IndicatorOption extends StatefulWidget {
  const _IndicatorOption({
    super.key,
    required this.type,
    required this.selected,
    this.onTap,
  });

  final IndicatorType type;
  final bool selected;

  /// Sem [onTap], a opção só é exibida (tipo fixo na edição).
  final VoidCallback? onTap;

  @override
  State<_IndicatorOption> createState() => _IndicatorOptionState();
}

class _IndicatorOptionState extends State<_IndicatorOption> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final style = indicatorStyle(context, widget.type);
    final borderColor = widget.selected
        ? colors.success
        : _pressed
        ? colors.success.withValues(alpha: 0.5)
        : colors.border;

    return Semantics(
      button: widget.onTap != null,
      selected: widget.selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onTap == null ? null : (_) => _setPressed(true),
        onTapUp: widget.onTap == null ? null : (_) => _setPressed(false),
        onTapCancel: widget.onTap == null ? null : () => _setPressed(false),
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(14), // 16px menos a borda de 2px.
          decoration: BoxDecoration(
            color: widget.selected
                ? colors.success.withValues(alpha: 0.05)
                : colors.success.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(AppRadius.item),
            border: Border.all(color: borderColor, width: 2),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LucideIcon(style.icon, size: 24, color: style.color),
              const SizedBox(height: 8),
              Text(
                widget.type.label,
                textAlign: TextAlign.center,
                style: AppTypography.inter(
                  size: 12,
                  lineHeight: 16,
                  color: colors.foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
