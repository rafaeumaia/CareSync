import 'package:flutter/material.dart';

import '../../../../core/api/api_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/date_formatters.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_error_banner.dart';
import '../../../../core/widgets/app_picker_field.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../domain/refeicao.dart';
import '../../state/alimentacao_providers.dart';

/// Abre o diálogo "Adicionar Refeição" (`AlimentacaoScreen.tsx`): nome,
/// horário e descrição, e o botão verde "Adicionar".
///
/// Além do protótipo (aprovado), "Adicionar" registra de verdade uma
/// refeição avulsa de hoje (o dia é o de hoje no fuso da pessoa cuidada,
/// decidido pela API): o nome é obrigatório (com erro no campo); horário e
/// descrição são opcionais. [onAdd] envia os dados; enquanto envia, o botão
/// mostra "Salvando..." e não aceita outro toque. O diálogo só fecha se der
/// certo; um erro aparece no campo (400) ou acima do botão, e o que foi
/// digitado continua. Fechar sem adicionar não registra nada. O formulário
/// começa vazio a cada abertura.
///
/// Com [original] (melhoria aprovada: corrigir uma refeição avulsa), o
/// diálogo é "Editar Refeição", começa preenchido e o botão é "Salvar".
Future<void> showAdicionarRefeicaoDialog({
  required BuildContext context,
  required Future<void> Function(RefeicaoAvulsaDraft draft) onAdd,
  RegistroRefeicao? original,
}) {
  return showAppDialog<void>(
    context: context,
    title: original == null ? 'Adicionar Refeição' : 'Editar Refeição',
    builder: (dialogContext) =>
        _AdicionarRefeicaoFields(onAdd: onAdd, original: original),
  );
}

/// Campos da API que têm um campo no formulário.
const _apiFields = {
  'name': 'name',
  'time': 'time',
  'description': 'description',
};

class _AdicionarRefeicaoFields extends StatefulWidget {
  const _AdicionarRefeicaoFields({required this.onAdd, this.original});

  final Future<void> Function(RefeicaoAvulsaDraft draft) onAdd;
  final RegistroRefeicao? original;

  @override
  State<_AdicionarRefeicaoFields> createState() =>
      _AdicionarRefeicaoFieldsState();
}

class _AdicionarRefeicaoFieldsState extends State<_AdicionarRefeicaoFields> {
  late final _name = TextEditingController(text: widget.original?.name);
  late final _description = TextEditingController(
    text: widget.original?.description,
  );
  late TimeOfDay? _time = _parseTime(widget.original?.time ?? '');
  String? _nameError;
  String? _timeError;
  String? _descriptionError;
  String? _error;
  bool _saving = false;

  static TimeOfDay? _parseTime(String value) {
    final parts = value.split(':');
    if (parts.length < 2) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return null;
    return TimeOfDay(hour: hour, minute: minute);
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time ?? TimeOfDay.now(),
    );
    if (picked != null && mounted) {
      setState(() {
        _time = picked;
        _timeError = null;
      });
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Informe o nome da refeição.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onAdd(
        RefeicaoAvulsaDraft(
          name: name,
          time: _time == null ? '' : formatHhMm(_time!.hour, _time!.minute),
          description: _description.text.trim(),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      final errors = formErrorsFor(error, _apiFields);
      setState(() {
        _saving = false;
        _nameError = errors.fields['name'];
        _timeError = errors.fields['time'];
        _descriptionError = errors.fields['description'];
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
    return Padding(
      // `space-y-4 py-4`.
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppTextField(
            label: 'Nome da refeição',
            placeholder: 'Ex: Lanche da tarde',
            variant: AppInputVariant.standard,
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            errorText: _nameError,
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
          ),
          gap,
          AppPickerField(
            label: 'Horário',
            value: _time == null
                ? null
                : formatHhMm(_time!.hour, _time!.minute),
            emptyText: '--:--',
            icon: 'clock',
            errorText: _timeError,
            onTap: _pickTime,
          ),
          gap,
          AppTextField(
            label: 'Descrição',
            placeholder: 'O que foi consumido...',
            variant: AppInputVariant.multiline,
            controller: _description,
            textCapitalization: TextCapitalization.sentences,
            errorText: _descriptionError,
            onChanged: (_) {
              if (_descriptionError != null) {
                setState(() => _descriptionError = null);
              }
            },
          ),
          gap,
          if (_error case final error?) ...[
            AppErrorBanner(message: error),
            gap,
          ],
          AppButton(
            label: _saving
                ? 'Salvando...'
                : (widget.original == null ? 'Adicionar' : 'Salvar'),
            height: 36,
            color: context.careSyncColors.success,
            onPressed: _saving ? null : _submit,
          ),
        ],
      ),
    );
  }
}
