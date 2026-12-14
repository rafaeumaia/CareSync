import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_formatters.dart';
import '../../../../core/widgets/app_confirm_dialog.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_icon_action_button.dart';
import '../../../pacientes/state/pacientes_providers.dart';
import '../../domain/hidratacao.dart';
import '../../state/alimentacao_providers.dart';

/// Horário de um registro de água (`HH:mm`).
String horaDoRegistro(RegistroAgua registro) =>
    formatHhMm(registro.recordedAt.hour, registro.recordedAt.minute);

/// "Registros de hoje" (melhoria aprovada): os registros de água de hoje
/// da pessoa [pacienteId], do mais recente para o mais antigo, com
/// quantidade, horário e excluir. A lista acompanha a Alimentação (a mesma
/// fonte, `nutrition/today/`): excluir aqui atualiza total, restante e
/// percentual na hora. Excluir pede confirmação ("Excluir registro de
/// água?") e então chama [onDelete]. O diálogo fecha se a pessoa ativa
/// mudar.
Future<void> showHistoricoAguaDialog({
  required BuildContext context,
  required String pacienteId,
  required Future<void> Function(RegistroAgua registro) onDelete,
}) {
  return showAppDialog<void>(
    context: context,
    title: 'Registros de água de hoje',
    builder: (_) => _HistoricoAgua(pacienteId: pacienteId, onDelete: onDelete),
  );
}

class _HistoricoAgua extends ConsumerStatefulWidget {
  const _HistoricoAgua({required this.pacienteId, required this.onDelete});

  final String pacienteId;
  final Future<void> Function(RegistroAgua registro) onDelete;

  @override
  ConsumerState<_HistoricoAgua> createState() => _HistoricoAguaState();
}

class _HistoricoAguaState extends ConsumerState<_HistoricoAgua> {
  /// Exclusões em andamento (toques repetidos não repetem).
  final _deleting = <int>{};

  Future<void> _delete(RegistroAgua registro) async {
    if (_deleting.contains(registro.id)) return;
    final confirmed = await showAppConfirmDialog(
      context: context,
      title: 'Excluir registro de água?',
      description:
          'O registro de ${registro.amountMl}ml das ${horaDoRegistro(registro)} '
          'será excluído. O total de hoje será atualizado.',
      confirmLabel: 'Excluir',
      confirmColor: context.careSyncColors.destructive,
    );
    if (!confirmed || !mounted || !_deleting.add(registro.id)) return;
    setState(() {});
    try {
      await widget.onDelete(registro);
    } finally {
      _deleting.remove(registro.id);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(pacienteAtivoIdProvider, (_, next) {
      if (next == widget.pacienteId) return;
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) {
        Navigator.of(context).removeRoute(route);
      }
    });
    final colors = context.careSyncColors;
    final small = AppTypography.inter(
      size: 14,
      lineHeight: 20,
      color: colors.mutedForeground,
    );
    final hoje = ref.watch(alimentacaoHojeProvider).value;
    final registros =
        hoje?.hidratacao.registrosRecentesPrimeiro ?? const <RegistroAgua>[];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hoje != null)
            Text(
              'Total: ${hoje.hidratacao.consumedMl}ml de '
              '${hoje.hidratacao.goalMl}ml',
              key: const ValueKey('historico-agua-total'),
              style: small,
            ),
          const SizedBox(height: 8),
          if (registros.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('Nenhum registro de água hoje.', style: small),
            ),
          for (final r in registros)
            Padding(
              key: ValueKey('registro-agua-${r.id}'),
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${r.amountMl}ml',
                          style: AppTypography.inter(
                            size: 16,
                            lineHeight: 24,
                            weight: FontWeight.w600,
                            color: colors.cardForeground,
                          ),
                        ),
                        Text('às ${horaDoRegistro(r)}', style: small),
                      ],
                    ),
                  ),
                  if (_deleting.contains(r.id))
                    SizedBox(
                      width: 32,
                      height: 32,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.destructive,
                        ),
                      ),
                    )
                  else
                    AppIconActionButton(
                      key: ValueKey('excluir-agua-${r.id}'),
                      icon: 'trash-2',
                      color: colors.destructive,
                      semanticLabel:
                          'Excluir registro de ${r.amountMl}ml das '
                          '${horaDoRegistro(r)}',
                      onTap: () => _delete(r),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
