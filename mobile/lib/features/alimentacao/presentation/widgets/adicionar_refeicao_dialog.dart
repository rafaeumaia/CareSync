import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/date_formatters.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_picker_field.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../domain/refeicao_avulsa.dart';

/// Abre o diálogo "Adicionar Refeição" (`AlimentacaoScreen.tsx`): nome,
/// horário e descrição, e o botão verde "Adicionar".
///
/// Além do protótipo (aprovado), "Adicionar" registra de verdade uma
/// refeição avulsa de [today]: o nome é obrigatório (com erro no campo);
/// horário e descrição são opcionais. [onAdd] recebe os dados e o diálogo
/// fecha; fechar sem adicionar não registra nada. O formulário começa vazio
/// a cada abertura.
Future<void> showAdicionarRefeicaoDialog({
  required BuildContext context,
  required DateTime today,
  required Future<void> Function(RefeicaoAvulsaDraft draft) onAdd,
}) {
  return showAppDialog<void>(
    context: context,
    title: 'Adicionar Refeição',
    builder: (dialogContext) =>
        _AdicionarRefeicaoFields(today: today, onAdd: onAdd),
  );
}

class _AdicionarRefeicaoFields extends StatefulWidget {
  const _AdicionarRefeicaoFields({required this.today, required this.onAdd});

  final DateTime today;
  final Future<void> Function(RefeicaoAvulsaDraft draft) onAdd;

  @override
  State<_AdicionarRefeicaoFields> createState() =>
      _AdicionarRefeicaoFieldsState();
}

class _AdicionarRefeicaoFieldsState extends State<_AdicionarRefeicaoFields> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  TimeOfDay? _time;
  String? _nameError;
  bool _saving = false;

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
    if (picked != null && mounted) setState(() => _time = picked);
  }

  Future<void> _submit() async {
    if (_saving) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Informe o nome da refeição.');
      return;
    }
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    await widget.onAdd(
      RefeicaoAvulsaDraft(
        name: name,
        date: DateTime(widget.today.year, widget.today.month, widget.today.day),
        time: _time == null ? '' : formatHhMm(_time!.hour, _time!.minute),
        description: _description.text.trim(),
      ),
    );
    navigator.pop();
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
            onTap: _pickTime,
          ),
          gap,
          AppTextField(
            label: 'Descrição',
            placeholder: 'O que foi consumido...',
            variant: AppInputVariant.multiline,
            controller: _description,
            textCapitalization: TextCapitalization.sentences,
          ),
          gap,
          AppButton(
            label: 'Adicionar',
            height: 36,
            color: context.careSyncColors.success,
            onPressed: _saving ? null : _submit,
          ),
        ],
      ),
    );
  }
}
