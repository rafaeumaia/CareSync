import 'package:flutter/material.dart';

import '../../../../core/api/api_exception.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_error_banner.dart';
import '../../../pacientes/domain/paciente.dart';
import '../../../pacientes/presentation/widgets/meta_agua_field.dart';

/// "Meta diária de água" (melhoria aprovada, pelo lápis do card de
/// Hidratação): o mesmo campo do cadastro e do "Editar Perfil", começando
/// com a meta salva da pessoa. [onSave] envia só a meta; os registros de
/// água não mudam. O diálogo só fecha se der certo (sem envio duplo; erros
/// aparecem nele). Devolve `true` se a meta foi salva.
Future<bool> showMetaAguaDialog({
  required BuildContext context,
  required int currentGoalMl,
  required Future<void> Function(int goalMl) onSave,
}) async {
  final saved = await showAppDialog<bool>(
    context: context,
    title: 'Meta diária de água',
    builder: (_) => _MetaAguaForm(currentGoalMl: currentGoalMl, onSave: onSave),
  );
  return saved ?? false;
}

class _MetaAguaForm extends StatefulWidget {
  const _MetaAguaForm({required this.currentGoalMl, required this.onSave});

  final int currentGoalMl;
  final Future<void> Function(int goalMl) onSave;

  @override
  State<_MetaAguaForm> createState() => _MetaAguaFormState();
}

class _MetaAguaFormState extends State<_MetaAguaForm> {
  late final _goal = TextEditingController(text: '${widget.currentGoalMl}');
  var _saving = false;
  String? _fieldError;
  String? _error;

  @override
  void dispose() {
    _goal.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final invalid = MetaAgua.validar(_goal.text);
    if (invalid != null) {
      setState(() => _fieldError = invalid);
      return;
    }
    final goal = int.parse(_goal.text.trim());
    if (goal == widget.currentGoalMl) {
      Navigator.of(context).pop(false);
      return;
    }
    setState(() {
      _saving = true;
      _fieldError = null;
      _error = null;
    });
    try {
      await widget.onSave(goal);
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (!mounted) return;
      final errors = formErrorsFor(error, const {
        'daily_water_goal_ml': 'goal',
      }, notFound: 'Esta pessoa cuidada não está mais disponível.');
      setState(() {
        _saving = false;
        _fieldError = errors.fields['goal'];
        _error = errors.general;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          MetaAguaField(
            controller: _goal,
            errorText: _fieldError,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
            onChanged: (_) {
              if (_fieldError != null) setState(() => _fieldError = null);
            },
          ),
          if (_error case final error?) ...[
            const SizedBox(height: 16),
            AppErrorBanner(message: error),
          ],
          const SizedBox(height: 16),
          AppButton(
            key: const ValueKey('salvar-meta-agua'),
            label: _saving ? 'Salvando...' : 'Salvar meta',
            height: 36,
            loading: _saving,
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}
