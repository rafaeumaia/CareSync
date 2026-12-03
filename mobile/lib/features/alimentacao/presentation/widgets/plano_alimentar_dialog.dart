import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_formatters.dart';
import '../../../../core/widgets/app_action_message.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_confirm_dialog.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_error_banner.dart';
import '../../../../core/widgets/app_icon_action_button.dart';
import '../../../../core/widgets/app_picker_field.dart';
import '../../../../core/widgets/app_select_field.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/app_text_link.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../pacientes/state/pacientes_providers.dart';
import '../../domain/refeicao.dart';
import '../../state/alimentacao_providers.dart';

TextStyle _small(Color color) =>
    AppTypography.inter(size: 14, lineHeight: 20, color: color);

/// Fecha o diálogo de [context] se a pessoa ativa deixar de ser
/// [pacienteId]: um diálogo aberto para uma pessoa nunca mostra nem altera
/// os dados de outra.
void _closeOnPessoaChange(
  BuildContext context,
  WidgetRef ref,
  String pacienteId,
) {
  ref.listen(pacienteAtivoIdProvider, (_, next) {
    if (next == pacienteId) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  });
}

/// "Gerenciar plano" (melhoria aprovada na etapa 12E, para uma pessoa nova
/// poder montar o plano pelo app): os itens ativos do plano alimentar de
/// [pacienteId], cada um com nome, tipo, horário, editar e remover, e o
/// botão "Adicionar refeição ao plano". As mudanças valem a partir de hoje
/// em "Refeições do Dia"; os registros já feitos não mudam.
Future<void> showPlanoAlimentarDialog({
  required BuildContext context,
  required String pacienteId,
}) {
  return showAppDialog<void>(
    context: context,
    title: 'Plano Alimentar',
    builder: (dialogContext) => _PlanoAlimentarList(pacienteId: pacienteId),
  );
}

class _PlanoAlimentarList extends ConsumerWidget {
  const _PlanoAlimentarList({required this.pacienteId});

  final String pacienteId;

  PlanoAlimentarNotifier _notifier(WidgetRef ref) =>
      ref.read(planoAlimentarProvider.notifier);

  Future<void> _add(BuildContext context, WidgetRef ref) {
    final notifier = _notifier(ref);
    return showItemPlanoDialog(
      context: context,
      pacienteId: pacienteId,
      onSave: (draft) async {
        await notifier.adicionar(pacienteId, draft);
        if (context.mounted) {
          showAppSuccessToast(context, 'Refeição adicionada ao plano!');
        }
      },
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    ItemPlanoAlimentar item,
  ) {
    final notifier = _notifier(ref);
    return showItemPlanoDialog(
      context: context,
      pacienteId: pacienteId,
      original: item,
      onSave: (draft) async {
        final changed = await notifier.editar(pacienteId, item, draft);
        if (changed && context.mounted) {
          showAppSuccessToast(context, 'Plano atualizado!');
        }
      },
    );
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    ItemPlanoAlimentar item,
  ) async {
    final notifier = _notifier(ref);
    final confirmed = await showAppConfirmDialog(
      context: context,
      title: 'Remover do plano?',
      description:
          '"${item.name}" deixa de aparecer em Refeições do Dia. As '
          'refeições já registradas continuam no histórico.',
      confirmLabel: 'Remover',
      confirmColor: context.careSyncColors.destructive,
    );
    if (!confirmed) return;
    try {
      await notifier.remover(pacienteId, item);
      if (context.mounted) {
        showAppSuccessToast(context, 'Refeição removida do plano.');
      }
    } on Object catch (error) {
      if (context.mounted) {
        showAppErrorToast(
          context,
          userMessageFor(error, notFound: itemPlanoIndisponivelMessage),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    _closeOnPessoaChange(context, ref, pacienteId);
    final colors = context.careSyncColors;
    if (ref.watch(pacienteAtivoIdProvider) != pacienteId) {
      return const SizedBox.shrink();
    }
    final plano = ref.watch(planoAlimentarProvider);

    final Widget content = switch (plano) {
      AsyncData(value: final items?) when items.isEmpty => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          'Nenhuma refeição no plano.',
          style: _small(colors.mutedForeground),
        ),
      ),
      AsyncData(value: final items?) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final item in items)
            _PlanoRow(
              key: ValueKey('item-plano-${item.id}'),
              item: item,
              onEdit: () => _edit(context, ref, item),
              onDelete: () => _delete(context, ref, item),
            ),
        ],
      ),
      AsyncError(:final error) => AppActionMessage(
        key: const ValueKey('plano-erro'),
        message: 'Não foi possível carregar o plano. ${userMessageFor(error)}',
        actionLabel: 'Tentar novamente',
        actionIcon: 'refresh-cw',
        onAction: () => _notifier(ref).reload(),
      ),
      _ => Padding(
        key: const ValueKey('plano-carregando'),
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator(color: colors.success)),
      ),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          content,
          const SizedBox(height: 16),
          AppButton(
            label: 'Adicionar refeição ao plano',
            height: 36,
            color: colors.success,
            onPressed: plano is AsyncData ? () => _add(context, ref) : null,
          ),
        ],
      ),
    );
  }
}

/// Um item do plano: nome (16px/600), tipo e horário abaixo (14px,
/// `muted-foreground`), e os botões editar e remover.
class _PlanoRow extends StatelessWidget {
  const _PlanoRow({
    super.key,
    required this.item,
    required this.onEdit,
    required this.onDelete,
  });

  final ItemPlanoAlimentar item;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.name,
                  style: AppTypography.inter(
                    size: 16,
                    lineHeight: 24,
                    weight: FontWeight.w600,
                    color: colors.cardForeground,
                  ),
                ),
                Text(
                  [
                    item.tipo.label,
                    if (item.time.isNotEmpty) item.time,
                  ].join(' · '),
                  style: _small(colors.mutedForeground),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          AppIconActionButton(
            key: ValueKey('editar-plano-${item.id}'),
            icon: 'pen',
            color: colors.mutedForeground,
            semanticLabel: 'Editar ${item.name}',
            onTap: onEdit,
          ),
          const SizedBox(width: 8),
          AppIconActionButton(
            key: ValueKey('remover-plano-${item.id}'),
            icon: 'trash-2',
            color: colors.destructive,
            semanticLabel: 'Remover ${item.name} do plano',
            onTap: onDelete,
          ),
        ],
      ),
    );
  }
}

/// Formulário de um item do plano: tipo, nome, horário (opcional) e
/// descrição (opcional) — os campos de `MealPlanItem`. Sem [original],
/// adiciona; com ele, edita (começa preenchido). Enquanto salva, o botão
/// mostra "Salvando..." e não aceita outro toque; o diálogo só fecha se der
/// certo, e um erro aparece no campo (400) ou acima do botão, mantendo o
/// que foi digitado.
Future<void> showItemPlanoDialog({
  required BuildContext context,
  required String pacienteId,
  required Future<void> Function(ItemPlanoDraft draft) onSave,
  ItemPlanoAlimentar? original,
}) {
  return showAppDialog<void>(
    context: context,
    title: original == null ? 'Adicionar ao Plano' : 'Editar Refeição do Plano',
    builder: (dialogContext) => _ItemPlanoForm(
      pacienteId: pacienteId,
      original: original,
      onSave: onSave,
    ),
  );
}

/// Campos da API que têm um campo no formulário.
const _apiFields = {
  'meal_type': 'tipo',
  'name': 'name',
  'time': 'time',
  'description': 'description',
};

class _ItemPlanoForm extends ConsumerStatefulWidget {
  const _ItemPlanoForm({
    required this.pacienteId,
    required this.onSave,
    this.original,
  });

  final String pacienteId;
  final ItemPlanoAlimentar? original;
  final Future<void> Function(ItemPlanoDraft draft) onSave;

  @override
  ConsumerState<_ItemPlanoForm> createState() => _ItemPlanoFormState();
}

class _ItemPlanoFormState extends ConsumerState<_ItemPlanoForm> {
  late final _name = TextEditingController(text: widget.original?.name);
  late final _description = TextEditingController(
    text: widget.original?.description,
  );
  late TipoRefeicao? _tipo = widget.original?.tipo;
  late String _time = widget.original?.time ?? '';
  Map<String, String> _errors = const {};
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  void _clearError(String field) {
    if (_errors.containsKey(field)) {
      setState(() => _errors = {..._errors}..remove(field));
    }
  }

  Future<void> _pickTime() async {
    final parts = _time.split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: _time.isEmpty
          ? TimeOfDay.now()
          : TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])),
    );
    if (picked != null && mounted) {
      setState(() => _time = formatHhMm(picked.hour, picked.minute));
      _clearError('time');
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    final name = _name.text.trim();
    final errors = {
      if (_tipo == null) 'tipo': 'Escolha o tipo de refeição.',
      if (name.isEmpty) 'name': 'Informe o nome da refeição.',
    };
    if (errors.isNotEmpty) {
      setState(() => _errors = errors);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _errors = const {};
    });
    try {
      await widget.onSave(
        ItemPlanoDraft(
          tipo: _tipo!,
          name: name,
          time: _time,
          description: _description.text.trim(),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      final form = formErrorsFor(
        error,
        _apiFields,
        notFound: itemPlanoIndisponivelMessage,
      );
      setState(() {
        _saving = false;
        _errors = form.fields;
        _error = form.general;
      });
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    _closeOnPessoaChange(context, ref, widget.pacienteId);
    final colors = context.careSyncColors;
    const gap = SizedBox(height: 16);
    final labels = [for (final t in TipoRefeicao.values) t.label];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSelectField(
            key: const ValueKey('campo-tipo-refeicao'),
            label: 'Tipo de refeição',
            placeholder: 'Selecione o tipo',
            options: labels,
            value: _tipo?.label,
            onChanged: (label) {
              setState(
                () => _tipo = TipoRefeicao.values.firstWhere(
                  (t) => t.label == label,
                ),
              );
              _clearError('tipo');
            },
          ),
          if (_errors['tipo'] case final message?) ...[
            const SizedBox(height: 8),
            AppFieldError(message),
          ],
          gap,
          AppTextField(
            label: 'Nome da refeição',
            placeholder: 'Ex: Almoço',
            variant: AppInputVariant.standard,
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            errorText: _errors['name'],
            onChanged: (_) => _clearError('name'),
          ),
          gap,
          AppPickerField(
            label: 'Horário',
            value: _time.isEmpty ? null : _time,
            emptyText: '--:--',
            icon: 'clock',
            errorText: _errors['time'],
            onTap: _pickTime,
          ),
          if (_time.isNotEmpty) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: AppTextLink(
                label: 'Sem horário',
                style: _small(colors.mutedForeground),
                onPressed: () => setState(() => _time = ''),
              ),
            ),
          ],
          gap,
          AppTextField(
            label: 'Descrição',
            placeholder: 'Ex: Arroz + feijão + salada',
            variant: AppInputVariant.multiline,
            controller: _description,
            textCapitalization: TextCapitalization.sentences,
            errorText: _errors['description'],
            onChanged: (_) => _clearError('description'),
          ),
          gap,
          if (_error case final error?) ...[
            AppErrorBanner(message: error),
            gap,
          ],
          AppButton(
            label: _saving
                ? 'Salvando...'
                : widget.original == null
                ? 'Adicionar'
                : 'Salvar Alterações',
            height: 36,
            color: colors.success,
            onPressed: _saving ? null : _submit,
          ),
        ],
      ),
    );
  }
}
