import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_formatters.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_checkbox.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/widgets/app_picker_field.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../domain/health_report.dart';

/// Abre o diálogo "Gerar relatório": período (data inicial e final) e
/// seções. Começa com os últimos 30 dias e todas as seções marcadas.
///
/// "Gerar" só habilita com período válido (final não anterior à inicial) e
/// ao menos uma seção. Ao tocar, chama [onGenerate] com o botão em
/// carregamento; se der certo (`true`), o diálogo fecha.
Future<void> showGerarRelatorioDialog({
  required BuildContext context,
  required DateTime today,
  required Future<bool> Function(HealthReportRequest request) onGenerate,
}) {
  return showAppDialog<void>(
    context: context,
    title: 'Gerar relatório',
    builder: (_) => _GerarRelatorioFields(today: today, onGenerate: onGenerate),
  );
}

class _GerarRelatorioFields extends StatefulWidget {
  const _GerarRelatorioFields({required this.today, required this.onGenerate});

  final DateTime today;
  final Future<bool> Function(HealthReportRequest request) onGenerate;

  @override
  State<_GerarRelatorioFields> createState() => _GerarRelatorioFieldsState();
}

class _GerarRelatorioFieldsState extends State<_GerarRelatorioFields> {
  late final _default = ReportPeriod.lastDays(30, widget.today);
  late DateTime _start = _default.start;
  late DateTime _end = _default.end;
  final _secoes = {...SecaoRelatorio.values};
  var _generating = false;

  HealthReportRequest get _request => HealthReportRequest(
    period: ReportPeriod(start: _start, end: _end),
    secoes: _secoes,
  );

  Future<void> _pick({required bool start}) async {
    final current = start ? _start : _end;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(widget.today.year + 5, 12, 31),
      helpText: start ? 'Data inicial' : 'Data final',
    );
    if (picked == null || !mounted) return;
    setState(() => start ? _start = picked : _end = picked);
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    final ok = await widget.onGenerate(_request);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() => _generating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final request = _request;
    final heading = AppTypography.inter(
      size: 16,
      lineHeight: 24,
      weight: FontWeight.w600,
      color: colors.foreground,
    );
    const gap = SizedBox(height: 16);

    return Padding(
      // `space-y-4 py-4`, como os demais formulários em diálogo.
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Período', style: heading),
          const SizedBox(height: 12),
          AppPickerField(
            label: 'Data inicial',
            value: formatDdMmYyyy(_start),
            emptyText: 'dd/mm/aaaa',
            icon: 'calendar',
            onTap: () => _pick(start: true),
          ),
          gap,
          AppPickerField(
            label: 'Data final',
            value: formatDdMmYyyy(_end),
            emptyText: 'dd/mm/aaaa',
            icon: 'calendar',
            onTap: () => _pick(start: false),
            errorText: request.period.isValid
                ? null
                : 'A data final não pode ser anterior à data inicial.',
          ),
          const SizedBox(height: 24),
          Text('Conteúdo', style: heading),
          const SizedBox(height: 12),
          for (final (i, secao) in SecaoRelatorio.values.indexed) ...[
            if (i > 0) const SizedBox(height: 12),
            AppCheckbox(
              value: _secoes.contains(secao),
              label: secao.label,
              labelStyle: AppTypography.inter(
                size: 14,
                lineHeight: 20,
                color: colors.foreground,
              ),
              onChanged: (selected) => setState(
                () => selected ? _secoes.add(secao) : _secoes.remove(secao),
              ),
            ),
          ],
          if (_secoes.isEmpty) ...[
            const SizedBox(height: 8),
            const AppFieldError('Selecione pelo menos uma seção.'),
          ],
          const SizedBox(height: 24),
          AppButton(
            label: _generating ? 'Gerando...' : 'Gerar',
            height: 36,
            loading: _generating,
            onPressed: request.isValid ? _generate : null,
          ),
        ],
      ),
    );
  }
}
