import 'package:flutter/material.dart';

import '../../../../core/api/api_exception.dart';
import '../../../../core/utils/phone_input_formatter.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_error_banner.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../pacientes/domain/paciente.dart';

/// "Adicionar contato" (sem [contato]) ou "Editar contato": nome,
/// parentesco (opcional) e telefone com DDD, nos mesmos campos e botão dos
/// outros diálogos. O botão só habilita com nome e telefone de 10 ou 11
/// dígitos; durante o envio mostra "Salvando..." (sem envio duplo) e os
/// erros da API aparecem no diálogo, que continua aberto. Devolve `true` se
/// o contato foi salvo.
Future<bool> showContatoEmergenciaDialog({
  required BuildContext context,
  ContatoEmergencia? contato,
  required Future<void> Function(ContatoEmergenciaDraft draft) onSave,
}) async {
  final saved = await showAppDialog<bool>(
    context: context,
    title: contato == null ? 'Adicionar contato' : 'Editar contato',
    builder: (_) => _ContatoFields(contato: contato, onSave: onSave),
  );
  return saved ?? false;
}

class _ContatoFields extends StatefulWidget {
  const _ContatoFields({required this.contato, required this.onSave});

  final ContatoEmergencia? contato;
  final Future<void> Function(ContatoEmergenciaDraft draft) onSave;

  @override
  State<_ContatoFields> createState() => _ContatoFieldsState();
}

class _ContatoFieldsState extends State<_ContatoFields> {
  late final _name = TextEditingController(text: widget.contato?.name);
  late final _relationship = TextEditingController(
    text: widget.contato?.relationship,
  );
  late final _phone = TextEditingController(
    text: widget.contato?.formattedPhone,
  );
  var _submitting = false;
  Map<String, String> _fieldErrors = const {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _name.addListener(_changed);
    _phone.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _name.dispose();
    _relationship.dispose();
    _phone.dispose();
    super.dispose();
  }

  String get _phoneDigits => _phone.text.replaceAll(RegExp(r'\D'), '');

  bool get _valid =>
      _name.text.trim().isNotEmpty &&
      _phoneDigits.length >= 10 &&
      _phoneDigits.length <= BrazilianPhoneInputFormatter.maxDigits;

  Future<void> _save() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _fieldErrors = const {};
      _error = null;
    });
    try {
      await widget.onSave(
        ContatoEmergenciaDraft(
          name: _name.text.trim(),
          relationship: _relationship.text.trim(),
          phone: _phoneDigits,
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (!mounted) return;
      final errors = formErrorsFor(error, const {
        'name': 'name',
        'relationship': 'relationship',
        'phone': 'phone',
      }, notFound: 'Este contato não está mais disponível.');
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
    final editing = widget.contato != null;
    return Padding(
      // `space-y-4 py-4`.
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppTextField(
            label: 'Nome',
            placeholder: 'Ex: João Silva',
            variant: AppInputVariant.standard,
            controller: _name,
            keyboardType: TextInputType.name,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            errorText: _fieldErrors['name'],
          ),
          gap,
          AppTextField(
            label: 'Parentesco (opcional)',
            placeholder: 'Ex: Filho',
            variant: AppInputVariant.standard,
            controller: _relationship,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            errorText: _fieldErrors['relationship'],
          ),
          gap,
          AppTextField(
            label: 'Telefone',
            placeholder: '(00) 00000-0000',
            variant: AppInputVariant.standard,
            controller: _phone,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.done,
            inputFormatters: const [BrazilianPhoneInputFormatter()],
            errorText: _fieldErrors['phone'],
          ),
          if (_error case final error?) ...[
            gap,
            AppErrorBanner(message: error),
          ],
          gap,
          AppButton(
            label: _submitting
                ? 'Salvando...'
                : editing
                ? 'Salvar Alterações'
                : 'Adicionar',
            height: 36,
            loading: _submitting,
            onPressed: _valid ? _save : null,
          ),
        ],
      ),
    );
  }
}
