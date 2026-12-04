import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/router/route_paths.dart';
import '../../../core/session/current_user.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_action_message.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_fab.dart';
import '../../../core/widgets/app_header.dart';
import '../../../core/widgets/app_segmented_tabs.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/bottom_nav_shell.dart';
import '../../../core/widgets/header_screen_layout.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../../relatorios/domain/health_report.dart';
import '../../relatorios/presentation/report_flow.dart';
import '../../relatorios/state/relatorios_providers.dart';
import '../domain/indicador.dart';
import '../state/indicadores_providers.dart';
import 'widgets/adicionar_indicador_dialog.dart';
import 'widgets/indicator_card.dart';
import 'widgets/indicator_chart_card.dart';
import 'widgets/indicator_records_dialog.dart';

/// Indicadores / Saúde (PROJECT_SPEC.md, seção 2), fiel a
/// `IndicadoresScreen.tsx` do protótipo Figma Make:
/// - header padrão; grade 2×2 com Pressão Arterial, Glicemia, Temperatura e
///   Peso, cada um com a medição mais recente;
/// - gráficos de linha do histórico (pressão com sistólica e diastólica e
///   legenda);
/// - "Gerar Relatório Completo (PDF)" (no protótipo, só um toast) gera de
///   verdade, pelo mesmo fluxo da tela Relatórios, um relatório com todas
///   as seções no período escolhido nos gráficos, e abre a pré-visualização
///   (de onde se salva ou compartilha); o relatório entra na lista de
///   Relatórios;
/// - FAB verde abre "Adicionar Indicador"; BottomNav com "Saúde" ativa.
///
/// Melhorias aprovadas além do protótipo: "Adicionar Registro" salva a
/// medição (com validação), gráficos também para Temperatura e Peso, escolha
/// de período (7/30/90 dias, nas abas do design system), eixo Y ajustado
/// aos dados e, tocando num card, os registros do indicador para editar ou
/// excluir (com confirmação). Cores hardcoded viram tokens do tema.
///
/// Dados pela API Django, da pessoa cuidada ativa e só do período escolhido
/// (`from`/`to`): cards (medição mais recente do período), gráficos e
/// registros derivam dessa mesma lista. Carregando mostra o indicador; falha,
/// a mensagem com "Tentar novamente"; sem pessoa ativa, os cards vazios
/// (nada é pedido à API e o FAB avisa que falta a pessoa).
class IndicadoresScreen extends ConsumerStatefulWidget {
  const IndicadoresScreen({super.key});

  @override
  ConsumerState<IndicadoresScreen> createState() => _IndicadoresScreenState();
}

class _IndicadoresScreenState extends ConsumerState<IndicadoresScreen> {
  /// Indicador escolhido no diálogo (`selectedIndicator` do protótipo):
  /// continua marcado ao reabrir.
  final _selectedIndicator = ValueNotifier<IndicatorType?>(null);

  /// Período dos gráficos; 7 dias, como no protótipo.
  ChartPeriod _period = ChartPeriod.week;

  /// "Gerar Relatório Completo (PDF)" em andamento.
  var _generatingReport = false;

  /// "Gerar Relatório Completo (PDF)": o mesmo caminho da tela Relatórios
  /// (`POST reports/` com todas as seções e o período dos gráficos); o PDF
  /// gerado pelo servidor é baixado e aberto, e fica no histórico.
  Future<void> _generateReport() async {
    if (_generatingReport) return;
    final pacienteId = ref.read(pacienteAtivoIdProvider);
    if (pacienteId == null) {
      showAppErrorToast(context, SemPacienteRelatorioException.message);
      return;
    }
    setState(() => _generatingReport = true);
    try {
      final relatorio = await ref
          .read(relatoriosProvider.notifier)
          .gerar(
            pacienteId,
            HealthReportRequest(
              period: ReportPeriod.lastDays(
                _period.days,
                ref.read(pacienteHojeProvider),
              ),
              secoes: SecaoRelatorio.values.toSet(),
            ),
          );
      if (mounted) {
        await runReportAction(
          context: context,
          ref: ref,
          pacienteId: pacienteId,
          relatorio: relatorio,
          acao: AcaoRelatorio.visualizar,
        );
      }
    } catch (error) {
      if (mounted && ref.read(pacienteAtivoIdProvider) == pacienteId) {
        showAppErrorToast(
          context,
          'Não foi possível gerar o relatório. ${userMessageFor(error)}',
        );
      }
    } finally {
      if (mounted) setState(() => _generatingReport = false);
    }
  }

  @override
  void dispose() {
    _selectedIndicator.dispose();
    super.dispose();
  }

  void _openAdicionar() {
    if (ref.read(pacienteAtivoIdProvider) == null) {
      showAppErrorToast(context, SemPacienteAtivoException.message);
      return;
    }
    final notifier = ref.read(indicadoresProvider(_period).notifier);
    showAdicionarIndicadorDialog(
      context: context,
      selected: _selectedIndicator,
      clock: ref.read(clockProvider),
      onAdd: (draft) async {
        await notifier.add(draft);
        if (mounted) {
          showAppSuccessToast(context, 'Indicador registrado com sucesso!');
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final user = ref.watch(currentUserProvider);
    final pacienteId = ref.watch(pacienteAtivoIdProvider);
    final pacientes = ref.watch(pacientesProvider);
    final indicadores = ref.watch(indicadoresProvider(_period));
    final isTablet =
        MediaQuery.sizeOf(context).width >= AppSpacing.tabletBreakpoint;
    final horizontalPadding = isTablet
        ? AppSpacing.screenPaddingTablet
        : AppSpacing.screenPaddingMobile;
    // `space-y-4 md:space-y-6`.
    final gap = isTablet ? 24.0 : 16.0;

    final periodTabs = AppSegmentedTabs(
      labels: [for (final p in ChartPeriod.values) p.label],
      selectedIndex: _period.index,
      onChanged: (index) => setState(() => _period = ChartPeriod.values[index]),
    );
    final loading = Padding(
      key: const ValueKey('indicadores-carregando'),
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(child: CircularProgressIndicator(color: colors.primary)),
    );
    Widget error(String what, Object e, VoidCallback retry) => AppActionMessage(
      key: const ValueKey('indicadores-erro'),
      message: 'Não foi possível carregar $what. ${userMessageFor(e)}',
      actionLabel: 'Tentar novamente',
      actionIcon: 'refresh-cw',
      onAction: retry,
    );
    List<Widget> loaded(List<IndicatorRecord> records) => [
      _IndicatorGrid(
        records: records,
        onOpen: (type) => showIndicatorRecordsDialog(
          context: context,
          type: type,
          period: _period,
          clock: ref.read(clockProvider),
        ),
      ),
      periodTabs,
      for (final type in IndicatorType.values)
        IndicatorChartCard(
          type: type,
          period: _period,
          records: recordsOfType(records, type),
        ),
    ];

    final List<Widget> content;
    if (pacienteId == null) {
      // Sem pessoa ativa: a lista de pessoas ainda carrega, falhou, ou a
      // conta não tem pessoas cuidadas (cards e gráficos vazios).
      content = switch (pacientes) {
        AsyncError(error: final e) when !pacientes.isLoading => [
          error(
            'as pessoas cuidadas',
            e,
            () => ref.read(pacientesProvider.notifier).reload(),
          ),
        ],
        AsyncData() when !pacientes.isLoading => loaded(const []),
        _ => [loading, periodTabs],
      };
    } else {
      content = switch (indicadores) {
        AsyncData(:final value) => loaded(value),
        AsyncError(error: final e) => [
          error(
            'os indicadores',
            e,
            () => ref.read(indicadoresProvider(_period).notifier).reload(),
          ),
          periodTabs,
        ],
        // Carregando (inclusive após trocar a pessoa ou o período: os dados
        // anteriores nunca são mostrados).
        AsyncLoading() => [loading, periodTabs],
      };
    }

    final sections = <Widget>[
      ...content,
      AppButton(
        label: 'Gerar Relatório Completo (PDF)',
        icon: 'file-down',
        iconSize: 20,
        // `gap-2` do botão + `mr-2` do ícone.
        iconSpacing: 16,
        color: colors.success,
        loading: _generatingReport,
        onPressed: _generateReport,
      ),
    ];

    return HeaderScreenLayout(
      header: AppHeader(
        userName: user.name,
        notificationCount: user.notificationCount,
        onAvatarTap: () => context.push(RoutePaths.perfil),
      ),
      fab: AppFab(
        semanticLabel: 'Adicionar indicador',
        color: colors.success,
        onPressed: _openAdicionar,
      ),
      body: Padding(
        // `px-4 md:px-6 py-6` + `pb-20` da tela menos os 68px do BottomNav.
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          24,
          horizontalPadding,
          24 + 80 - AppBottomNav.height,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < sections.length; i++) ...[
              if (i > 0) SizedBox(height: gap),
              sections[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// `grid grid-cols-2 gap-4`: um card por indicador, com a medição mais
/// recente; cards de mesma altura em cada linha.
class _IndicatorGrid extends StatelessWidget {
  const _IndicatorGrid({required this.records, required this.onOpen});

  final List<IndicatorRecord> records;
  final void Function(IndicatorType type) onOpen;

  @override
  Widget build(BuildContext context) {
    const types = IndicatorType.values;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var row = 0; row < types.length; row += 2) ...[
          if (row > 0) const SizedBox(height: 16),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var col = 0; col < 2; col++) ...[
                  if (col > 0) const SizedBox(width: 16),
                  Expanded(
                    child: IndicatorCard(
                      type: types[row + col],
                      latest: latestRecord(records, types[row + col]),
                      onTap: () => onOpen(types[row + col]),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}
