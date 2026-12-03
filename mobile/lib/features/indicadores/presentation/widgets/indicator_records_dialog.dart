import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_formatters.dart';
import '../../../../core/widgets/app_confirm_dialog.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_icon_action_button.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../domain/indicador.dart';
import '../../state/indicadores_providers.dart';
import 'adicionar_indicador_dialog.dart';
import 'indicator_card.dart';

/// Abre "Registros de {indicador}" (melhoria aprovada além do protótipo,
/// para corrigir medições digitadas erradas): as medições de [type] da
/// pessoa cuidada ativa no [period] escolhido na tela (o que foi carregado
/// da API), da mais recente para a mais antiga, cada uma com editar e
/// excluir. A lista acompanha as mudanças na hora, assim como os cards e
/// gráficos da tela.
Future<void> showIndicatorRecordsDialog({
  required BuildContext context,
  required IndicatorType type,
  required ChartPeriod period,
  required DateTime Function() clock,
}) {
  return showAppDialog<void>(
    context: context,
    title: 'Registros de ${type.label}',
    builder: (dialogContext) =>
        _IndicatorRecordsList(type: type, period: period, clock: clock),
  );
}

class _IndicatorRecordsList extends ConsumerWidget {
  const _IndicatorRecordsList({
    required this.type,
    required this.period,
    required this.clock,
  });

  final IndicatorType type;
  final ChartPeriod period;
  final DateTime Function() clock;

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    IndicatorRecord record,
  ) {
    final notifier = ref.read(indicadoresProvider(period).notifier);
    return showEditarIndicadorDialog(
      context: context,
      record: record,
      clock: clock,
      onSave: (draft) async {
        final changed = await notifier.edit(record, draft);
        if (changed && context.mounted) {
          showAppSuccessToast(context, 'Medição atualizada com sucesso!');
        }
      },
    );
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    IndicatorRecord record,
  ) async {
    final confirmed = await showAppConfirmDialog(
      context: context,
      title: 'Excluir esta medição?',
      description:
          '${type.label}: ${record.formattedValue} ${type.unit}, em '
          '${_dateTimeLabel(record.measuredAt)}. Ela sairá dos cards, dos '
          'gráficos e dos próximos relatórios.',
      confirmLabel: 'Excluir',
      confirmColor: context.careSyncColors.destructive,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(indicadoresProvider(period).notifier).delete(record);
    } on Object catch (error) {
      if (context.mounted) {
        showAppErrorToast(
          context,
          userMessageFor(error, notFound: medicaoIndisponivelMessage),
        );
      }
      return;
    }
    if (context.mounted) {
      showAppSuccessToast(context, 'Medição excluída com sucesso!');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.careSyncColors;
    final records = recordsOfType(
      ref.watch(indicadoresProvider(period)).value ?? const [],
      type,
    ).reversed.toList();

    if (records.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(
          'Nenhuma medição nos últimos ${period.label}.',
          textAlign: TextAlign.center,
          style: AppTypography.inter(
            size: 14,
            lineHeight: 20,
            color: colors.mutedForeground,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < records.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.border),
            _RecordRow(
              key: ValueKey('registro-indicador-${records[i].id}'),
              record: records[i],
              onEdit: () => _edit(context, ref, records[i]),
              onDelete: () => _delete(context, ref, records[i]),
            ),
          ],
        ],
      ),
    );
  }
}

String _dateTimeLabel(DateTime at) =>
    '${formatDdMmYyyy(at)} às ${formatHhMm(at.hour, at.minute)}';

/// Uma medição: valor (16px/600 na cor do indicador) com a unidade, a data
/// e hora abaixo (14px, `muted-foreground`), e os botões editar e excluir.
class _RecordRow extends StatelessWidget {
  const _RecordRow({
    super.key,
    required this.record,
    required this.onEdit,
    required this.onDelete,
  });

  final IndicatorRecord record;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final style = indicatorStyle(context, record.type);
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
                  '${record.formattedValue} ${record.type.unit}',
                  style: AppTypography.inter(
                    size: 16,
                    lineHeight: 24,
                    weight: FontWeight.w600,
                    color: style.color,
                  ),
                ),
                Text(
                  _dateTimeLabel(record.measuredAt),
                  style: AppTypography.inter(
                    size: 14,
                    lineHeight: 20,
                    color: colors.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          AppIconActionButton(
            key: ValueKey('editar-indicador-${record.id}'),
            icon: 'pen',
            color: colors.mutedForeground,
            semanticLabel: 'Editar medição',
            onTap: onEdit,
          ),
          const SizedBox(width: 8),
          AppIconActionButton(
            key: ValueKey('excluir-indicador-${record.id}'),
            icon: 'trash-2',
            color: colors.destructive,
            semanticLabel: 'Excluir medição',
            onTap: onDelete,
          ),
        ],
      ),
    );
  }
}
