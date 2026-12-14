import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_icon_action_button.dart';
import '../../../../core/widgets/app_text_field.dart';

/// Editor de "Condições de saúde" do "Editar Perfil" (melhoria aprovada,
/// fora do protótipo): uma linha editável por condição, com "Remover" (X)
/// e, abaixo, "Adicionar condição". O texto é livre (não há lista de
/// doenças). [onChanged] recebe as linhas como estão (inclusive vazias); a
/// limpeza (espaços, vazias e repetidas) é feita ao salvar, com a mesma
/// regra da API.
class CondicoesEditor extends StatefulWidget {
  const CondicoesEditor({
    super.key,
    required this.initial,
    required this.onChanged,
    this.errorText,
    this.enabled = true,
  });

  final List<String> initial;
  final ValueChanged<List<String>> onChanged;
  final String? errorText;
  final bool enabled;

  /// Limites da API: até 50 condições de até 100 caracteres.
  static const maxItems = 50;
  static const maxLength = 100;

  @override
  State<CondicoesEditor> createState() => _CondicoesEditorState();
}

class _CondicoesEditorState extends State<CondicoesEditor> {
  late final List<_Linha> _linhas = [for (final c in widget.initial) _Linha(c)];

  @override
  void dispose() {
    for (final l in _linhas) {
      l.dispose();
    }
    super.dispose();
  }

  void _notify() =>
      widget.onChanged([for (final l in _linhas) l.controller.text]);

  void _add() {
    if (_linhas.length >= CondicoesEditor.maxItems) return;
    final linha = _Linha('');
    setState(() => _linhas.add(linha));
    _notify();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) linha.focus.requestFocus();
    });
  }

  void _remove(_Linha linha) {
    setState(() => _linhas.remove(linha));
    linha.dispose();
    _notify();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final inputStyle = AppInputBox.textStyle(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AppFieldLabel('Condições de saúde', hasError: widget.errorText != null),
        const SizedBox(height: 8),
        for (var i = 0; i < _linhas.length; i++) ...[
          Row(
            key: ObjectKey(_linhas[i]),
            children: [
              Expanded(
                child: ListenableBuilder(
                  listenable: _linhas[i].focus,
                  builder: (context, _) => AppInputBox(
                    variant: AppInputVariant.standard,
                    focused: _linhas[i].focus.hasFocus,
                    child: TextField(
                      key: ValueKey('condicao-$i'),
                      controller: _linhas[i].controller,
                      focusNode: _linhas[i].focus,
                      enabled: widget.enabled,
                      textCapitalization: TextCapitalization.sentences,
                      inputFormatters: [
                        LengthLimitingTextInputFormatter(
                          CondicoesEditor.maxLength,
                        ),
                      ],
                      onChanged: (_) => _notify(),
                      style: inputStyle,
                      cursorColor: colors.foreground,
                      decoration: InputDecoration(
                        isCollapsed: true,
                        filled: false,
                        contentPadding: EdgeInsets.zero,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        hintText: 'Ex: Hipertensão',
                        hintStyle: inputStyle.copyWith(
                          color: colors.mutedForeground,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              AppIconActionButton(
                key: ValueKey('remover-condicao-$i'),
                icon: 'x',
                color: colors.destructive,
                semanticLabel: 'Remover condição',
                onTap: widget.enabled ? () => _remove(_linhas[i]) : () {},
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (_linhas.length < CondicoesEditor.maxItems)
          AppButton(
            key: const ValueKey('adicionar-condicao'),
            label: 'Adicionar condição',
            icon: 'plus',
            height: 32,
            variant: AppButtonVariant.outline,
            onPressed: widget.enabled ? _add : null,
          ),
        if (widget.errorText case final error?) ...[
          const SizedBox(height: 8),
          AppFieldError(error),
        ],
      ],
    );
  }
}

class _Linha {
  _Linha(String text) : controller = TextEditingController(text: text);

  final TextEditingController controller;
  final FocusNode focus = FocusNode();

  void dispose() {
    controller.dispose();
    focus.dispose();
  }
}
