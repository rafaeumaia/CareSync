import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/router/route_paths.dart';
import '../../../core/session/current_user.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_shadows.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/widgets/app_action_message.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_fab.dart';
import '../../../core/widgets/app_header.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/bottom_nav_shell.dart';
import '../../pacientes/presentation/widgets/paciente_selector.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../domain/dashboard_summary.dart';
import '../state/dashboard_providers.dart';
import 'widgets/dashboard_widgets.dart';

/// Dashboard / Início (PROJECT_SPEC.md, seção 2), fiel a `Dashboard.tsx`
/// do protótipo Figma Make.
///
/// Navegação (a mesma do protótipo):
/// - avatar do header → Perfil;
/// - card "Próxima em" e FAB (+) → Consultas (aba Agenda);
/// - card "Medicações" → Medicações;
/// - ações rápidas → Indicadores (aba Saúde), Alimentação e Relatórios.
///
/// Correções de inconsistências do protótipo (CLAUDE.md): cores
/// hardcoded (`bg-white`, `#2F80ED`, `#27AE60`, `#EB5757`) viram os tokens
/// `card`, `primary`, `success` e `destructive`, respeitando o dark mode; e
/// a data abaixo do header, fixa no protótipo ("Segunda-feira, 27 de
/// Outubro"), mostra a data de hoje no mesmo formato.
///
/// Abaixo da data, "Cuidando de …" mostra a pessoa cuidada ativa e permite
/// trocá-la ou adicionar outra; os dados do Início são dessa pessoa.
///
/// Dados: uma chamada a `care-recipients/{uuid}/today/`
/// ([dashboardSummaryProvider]). "Hoje" e a data exibida vêm do `date` da
/// API (fuso da pessoa cuidada). Ao voltar ao Início (aba ou tela empilhada
/// fechada), o resumo é buscado de novo sem indicador de carregamento.
///
/// Melhoria aprovada: em "Tarefas do Dia", cada tarefa pode ser marcada
/// como feita ou desfeita ali mesmo (dose tomada, refeição confirmada,
/// consulta realizada — esta com confirmação), pelos mesmos endpoints das
/// telas de cada área ([DashboardNotifier.alternarTarefa]).
class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  GoRouter? _router;
  bool _onDashboard = true;

  /// Tarefas com alteração em andamento (mostram o carregamento).
  final _busyTasks = <String>{};

  Future<void> _toggleTask(DashboardTask task) async {
    if (_busyTasks.contains(task.key)) return;
    if (task.type == DashboardTaskType.appointment) {
      final doctor = task.consulta?.doctor ?? '';
      final confirmed = task.done
          ? await showAppConfirmDialog(
              context: context,
              title: 'Voltar consulta para agendada?',
              description:
                  'A consulta com $doctor deixará de constar como realizada.',
              confirmLabel: 'Voltar para agendada',
            )
          : await showAppConfirmDialog(
              context: context,
              title: 'Marcar consulta como realizada?',
              description:
                  'A consulta com $doctor será marcada como realizada. Para '
                  'cancelar uma consulta, use a tela Consultas.',
              confirmLabel: 'Marcar como realizada',
              confirmColor: context.careSyncColors.success,
            );
      if (!confirmed || !mounted) return;
    }
    setState(() => _busyTasks.add(task.key));
    try {
      final changed = await ref
          .read(dashboardSummaryProvider.notifier)
          .alternarTarefa(task);
      if (changed && mounted) {
        showAppSuccessToast(context, _successMessage(task));
      }
    } on Object catch (error) {
      if (mounted) {
        showAppErrorToast(
          context,
          userMessageFor(error, notFound: tarefaIndisponivelMessage),
        );
      }
    } finally {
      if (mounted) setState(() => _busyTasks.remove(task.key));
    }
  }

  static String _successMessage(DashboardTask task) => switch (task.type) {
    DashboardTaskType.medication =>
      task.done ? 'Dose desmarcada.' : 'Dose registrada como tomada!',
    DashboardTaskType.meal =>
      task.done ? 'Confirmação desfeita.' : '${task.title} confirmado!',
    DashboardTaskType.appointment =>
      task.done
          ? 'Consulta voltou para agendada.'
          : 'Consulta marcada como realizada!',
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context);
    if (router != _router) {
      _router?.routerDelegate.removeListener(_onRouteChanged);
      _router = router;
      router?.routerDelegate.addListener(_onRouteChanged);
      _onDashboard = _isDashboardOnTop();
    }
  }

  @override
  void dispose() {
    _router?.routerDelegate.removeListener(_onRouteChanged);
    super.dispose();
  }

  bool _isDashboardOnTop() {
    final router = _router;
    if (router == null) return true;
    try {
      return router.state.matchedLocation == RoutePaths.dashboard;
    } on Object {
      return false;
    }
  }

  /// Voltou ao Início (de outra aba ou de uma tela empilhada): os dados
  /// podem ter mudado lá, então o resumo é buscado de novo.
  void _onRouteChanged() {
    final onDashboard = _isDashboardOnTop();
    final returned = onDashboard && !_onDashboard;
    _onDashboard = onDashboard;
    if (returned && mounted) {
      ref.read(dashboardSummaryProvider.notifier).refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pacienteId = ref.watch(pacienteAtivoIdProvider);
    final async = ref.watch(dashboardSummaryProvider);
    // Só os dados da pessoa ativa (nunca os da anterior durante a troca).
    final DashboardSummary? summary = switch (async) {
      AsyncData(value: final s?) when s.pessoa.id == pacienteId => s,
      _ => null,
    };
    final DateTime today = summary?.date ?? ref.watch(todayProvider);
    final pacientes = ref.watch(pacientesProvider);
    final _DashboardBody body;
    if (summary != null) {
      body = _DashboardBody.data(summary);
    } else if (pacienteId == null) {
      body = switch (pacientes) {
        AsyncError(error: final e) when !pacientes.isLoading =>
          _DashboardBody.error(
            'as pessoas cuidadas',
            e,
            () => ref.read(pacientesProvider.notifier).reload(),
          ),
        AsyncData() when !pacientes.isLoading => const _DashboardBody.empty(),
        _ => const _DashboardBody.loading(),
      };
    } else {
      body = switch (async) {
        AsyncError(error: final e) when !async.isLoading =>
          _DashboardBody.error(
            'o resumo de hoje',
            e,
            () => ref.read(dashboardSummaryProvider.notifier).reload(),
          ),
        _ => const _DashboardBody.loading(),
      };
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent),
      child: ColoredBox(
        color: colors.background,
        child: Stack(
          children: [
            // `VerticalDirection.up` mantém o header no topo mas o
            // pinta por último, para que a sombra dele fique sobre o
            // conteúdo rolado (`sticky top-0 z-10`).
            Column(
              verticalDirection: VerticalDirection.up,
              children: [
                Expanded(
                  child: MediaQuery.removePadding(
                    context: context,
                    removeTop: true,
                    child: _DashboardContent(
                      body: body,
                      today: today,
                      onToggleTask: summary == null || summary.pessoa.isArchived
                          ? null
                          : _toggleTask,
                      busyTasks: _busyTasks,
                    ),
                  ),
                ),
                AppHeader(
                  userName: ref.watch(currentUserProvider).name,
                  notificationCount: ref
                      .watch(currentUserProvider)
                      .notificationCount,
                  onAvatarTap: () => context.push(RoutePaths.perfil),
                ),
              ],
            ),
            Positioned(
              right: AppFab.right,
              bottom: AppFab.bottom,
              child: AppFab(
                semanticLabel: 'Nova consulta',
                onPressed: () => context.go(RoutePaths.consultas),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// O que o meio do Início mostra (cards "Próxima em"/"Medicações" e
/// "Tarefas do Dia").
class _DashboardBody {
  const _DashboardBody.data(DashboardSummary this.summary)
    : what = null,
      error = null,
      retry = null,
      loading = false;
  const _DashboardBody.empty()
    : summary = null,
      what = null,
      error = null,
      retry = null,
      loading = false;
  const _DashboardBody.loading()
    : summary = null,
      what = null,
      error = null,
      retry = null,
      loading = true;
  const _DashboardBody.error(String this.what, Object this.error, this.retry)
    : summary = null,
      loading = false;

  final DashboardSummary? summary;
  final String? what;
  final Object? error;
  final VoidCallback? retry;
  final bool loading;
}

class _DashboardContent extends StatelessWidget {
  const _DashboardContent({
    required this.body,
    required this.today,
    required this.onToggleTask,
    required this.busyTasks,
  });

  final _DashboardBody body;
  final DateTime today;
  final ValueChanged<DashboardTask>? onToggleTask;
  final Set<String> busyTasks;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final isTablet =
        MediaQuery.sizeOf(context).width >= AppSpacing.tabletBreakpoint;
    // `px-4 md:px-6` e `mb-3 md:mb-4`.
    final horizontalPadding = isTablet
        ? AppSpacing.screenPaddingTablet
        : AppSpacing.screenPaddingMobile;
    final sectionGap = isTablet
        ? AppSpacing.sectionGapTablet
        : AppSpacing.sectionGapMobile;
    final summary = body.summary;
    final days = summary?.proximaConsulta?.daysUntil;

    return SingleChildScrollView(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppSpacing.maxContentWidth,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Data do dia: `bg-white px-6 py-3` com a sombra padrão.
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: colors.card,
                  boxShadow: AppShadows.card,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      formatWeekdayDayMonth(today),
                      style: AppTypography.inter(
                        size: 14,
                        lineHeight: 20,
                        color: colors.mutedForeground,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const PacienteAtivoSelector(),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  16,
                  horizontalPadding,
                  // `pb-20` da tela menos os 68px do BottomNav.
                  80 - AppBottomNav.height,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (body.loading)
                      Padding(
                        key: const ValueKey('dashboard-carregando'),
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: colors.primary,
                          ),
                        ),
                      )
                    else if (body.error != null) ...[
                      AppActionMessage(
                        key: const ValueKey('dashboard-erro'),
                        message:
                            'Não foi possível carregar ${body.what}. '
                            '${userMessageFor(body.error!, notFound: pessoaIndisponivelMessage)}',
                        actionLabel: 'Tentar novamente',
                        actionIcon: 'refresh-cw',
                        onAction: body.retry!,
                      ),
                      SizedBox(height: sectionGap),
                    ] else ...[
                      _EqualHeightRow(
                        children: [
                          QuickAccessCard(
                            icon: 'stethoscope',
                            color: colors.primary,
                            label: 'Próxima em',
                            value: switch (days) {
                              null => '—',
                              0 => 'Hoje',
                              1 => '1 dia',
                              _ => '$days dias',
                            },
                            onTap: () => context.go(RoutePaths.consultas),
                          ),
                          QuickAccessCard(
                            icon: 'pill',
                            color: colors.success,
                            label: 'Medicações',
                            value: summary == null
                                ? '—'
                                : '${summary.medicacoes.count} hoje',
                            onTap: () => context.push(RoutePaths.medicacoes),
                          ),
                        ],
                      ),
                      SizedBox(height: sectionGap),
                      TasksOfTheDayCard(
                        tasks: summary?.tarefas ?? const [],
                        onToggle: onToggleTask,
                        busyKeys: busyTasks,
                        emptyMessage: summary == null
                            ? 'Cadastre ou selecione uma pessoa cuidada para '
                                  'ver as tarefas do dia.'
                            : 'Nenhuma tarefa para hoje.',
                      ),
                      SizedBox(height: sectionGap),
                    ],
                    _EqualHeightRow(
                      children: [
                        QuickActionButton(
                          icon: 'heart_outline',
                          color: colors.destructive,
                          label: 'Indicadores',
                          onTap: () => context.go(RoutePaths.indicadores),
                        ),
                        QuickActionButton(
                          icon: 'utensils',
                          color: colors.success,
                          label: 'Alimentação',
                          onTap: () => context.push(RoutePaths.alimentacao),
                        ),
                        QuickActionButton(
                          icon: 'file-text',
                          color: colors.primary,
                          label: 'Relatórios',
                          onTap: () => context.go(RoutePaths.relatorios),
                        ),
                      ],
                    ),
                    SizedBox(height: sectionGap),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Linha de colunas iguais com 12px entre elas (`grid grid-cols-N gap-3`),
/// esticando todos os itens até a altura do mais alto, como no grid CSS.
class _EqualHeightRow extends StatelessWidget {
  const _EqualHeightRow({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: children[i]),
          ],
        ],
      ),
    );
  }
}
