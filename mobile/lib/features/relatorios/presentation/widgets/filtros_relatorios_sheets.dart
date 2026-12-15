import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_formatters.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_picker_field.dart';
import '../../domain/filtro_relatorios.dart';

/// "Classificar por": seleção única. Tocar numa opção aplica e fecha;
/// fechar sem escolher devolve `null` (nada muda).
Future<OrdemRelatorios?> showOrdemRelatoriosSheet({
  required BuildContext context,
  required OrdemRelatorios atual,
}) => showAppBottomSheet<OrdemRelatorios>(
  context: context,
  builder: (sheetContext) => Column(
    key: const ValueKey('sheet-classificar'),
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const AppBottomSheetHeader(title: 'Classificar por'),
      for (final ordem in OrdemRelatorios.values)
        AppRadioTile(
          key: ValueKey('ordem-${ordem.name}'),
          label: ordem.label,
          selected: ordem == atual,
          onTap: () => Navigator.of(sheetContext).pop(ordem),
        ),
    ],
  ),
);

/// "Filtrar por data": as opções fixas aplicam e fecham ao toque;
/// "Intervalo de datas" abre a segunda etapa (início, término e
/// "Aplicar"). Voltar ou fechar sem aplicar devolve `null`: a seleção
/// anterior continua. [hoje] é o dia da pessoa cuidada (limite das datas).
Future<PeriodoRelatorios?> showPeriodoRelatoriosSheet({
  required BuildContext context,
  required PeriodoRelatorios atual,
  required DateTime hoje,
}) => showAppBottomSheet<PeriodoRelatorios>(
  context: context,
  builder: (_) => _PeriodoSheet(atual: atual, hoje: hoje),
);

class _PeriodoSheet extends StatefulWidget {
  const _PeriodoSheet({required this.atual, required this.hoje});

  final PeriodoRelatorios atual;
  final DateTime hoje;

  @override
  State<_PeriodoSheet> createState() => _PeriodoSheetState();
}

class _PeriodoSheetState extends State<_PeriodoSheet> {
  var _intervalo = false;
  DateTime? _inicio;
  DateTime? _fim;

  /// Só mostra erro depois que as duas datas foram escolhidas.
  String? get _erro => _inicio == null || _fim == null
      ? null
      : validarIntervaloRelatorios(_inicio, _fim, widget.hoje);

  bool get _valido =>
      validarIntervaloRelatorios(_inicio, _fim, widget.hoje) == null;

  DateTime get _hoje =>
      DateTime(widget.hoje.year, widget.hoje.month, widget.hoje.day);

  void _abrirIntervalo() => setState(() {
    _intervalo = true;
    // Começa com o intervalo já aplicado, se houver.
    _inicio = widget.atual.inicio;
    _fim = widget.atual.fim;
  });

  Future<void> _escolher({required bool inicio}) async {
    final first = DateTime(2000);
    // Sem datas futuras; o início não passa do término (e vice-versa).
    final last = inicio ? (_fim ?? _hoje) : _hoje;
    final min = inicio ? first : (_inicio ?? first);
    var initial = (inicio ? _inicio : _fim) ?? last;
    if (initial.isAfter(last)) initial = last;
    if (initial.isBefore(min)) initial = min;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: min,
      lastDate: last,
      helpText: inicio ? 'Data de início' : 'Data de término',
    );
    if (picked == null || !mounted) return;
    setState(() => inicio ? _inicio = picked : _fim = picked);
  }

  @override
  Widget build(BuildContext context) {
    if (!_intervalo) {
      return Column(
        key: const ValueKey('sheet-periodo'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppBottomSheetHeader(title: 'Filtrar por data'),
          for (final periodo in PeriodoRelatorios.fixos)
            AppRadioTile(
              key: ValueKey('periodo-${periodo.tipo.name}'),
              label: periodo.tipo.label,
              selected: periodo == widget.atual,
              onTap: () => Navigator.of(context).pop(periodo),
            ),
          AppRadioTile(
            key: const ValueKey('periodo-intervalo'),
            label: TipoPeriodoRelatorios.intervalo.label,
            selected: widget.atual.tipo == TipoPeriodoRelatorios.intervalo,
            trailingHint: widget.atual.tipo == TipoPeriodoRelatorios.intervalo
                ? widget.atual.rotulo
                : null,
            onTap: _abrirIntervalo,
          ),
        ],
      );
    }
    final erro = _erro;
    return PopScope(
      // O "voltar" do sistema volta à lista de opções, sem aplicar.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _intervalo = false);
      },
      child: Column(
        key: const ValueKey('sheet-intervalo'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppBottomSheetHeader(
            title: TipoPeriodoRelatorios.intervalo.label,
            onBack: () => setState(() => _intervalo = false),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppPickerField(
                  key: const ValueKey('intervalo-inicio'),
                  label: 'Data de início',
                  value: _inicio == null ? null : formatDdMmYyyy(_inicio!),
                  emptyText: 'dd/mm/aaaa',
                  icon: 'calendar',
                  onTap: () => _escolher(inicio: true),
                ),
                const SizedBox(height: 16),
                AppPickerField(
                  key: const ValueKey('intervalo-fim'),
                  label: 'Data de término',
                  value: _fim == null ? null : formatDdMmYyyy(_fim!),
                  emptyText: 'dd/mm/aaaa',
                  icon: 'calendar',
                  onTap: () => _escolher(inicio: false),
                  errorText: erro,
                ),
                if (erro == null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'As duas datas entram no filtro.',
                    style: AppTypography.inter(
                      size: 12,
                      lineHeight: 16,
                      color: context.careSyncColors.mutedForeground,
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                AppButton(
                  key: const ValueKey('intervalo-aplicar'),
                  label: 'Aplicar',
                  height: 44,
                  onPressed: _valido
                      ? () => Navigator.of(context)
                            .pop(PeriodoRelatorios.intervalo(_inicio!, _fim!))
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
