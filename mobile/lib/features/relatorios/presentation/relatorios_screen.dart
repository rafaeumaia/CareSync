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
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_filter_button.dart';
import '../../../core/widgets/app_header.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/bottom_nav_shell.dart';
import '../../../core/widgets/header_screen_layout.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../domain/filtro_relatorios.dart';
import '../domain/relatorio.dart';
import '../state/relatorios_providers.dart';
import 'report_flow.dart';
import 'widgets/filtros_relatorios_sheets.dart';
import 'widgets/gerar_relatorio_dialog.dart';
import 'widgets/relatorio_card.dart';

/// Relatórios (PROJECT_SPEC.md, seção 2), no visual de
/// `RelatoriosScreen.tsx` do protótipo Figma Make (header padrão, cards
/// com "Baixar" e "Compartilhar", BottomNav com "Relatórios" ativa), com
/// os relatórios reais da API:
/// - a lista é o histórico completo do servidor da pessoa cuidada ativa
///   (a API não pagina);
/// - melhoria aprovada: no lugar das abas "Todos"/"Saúde"/"Alimentação" do
///   protótipo, dois filtros lado a lado — "Classificar por" (mais recentes
///   ou mais antigos primeiro) e "Filtrar por data" (todas, últimos 7 ou 30
///   dias, últimos 12 meses ou intervalo) —, ambos pela data de geração, no
///   dia da pessoa cuidada; valem juntos e continuam após gerar ou excluir;
/// - "Gerar relatório" abre o diálogo de período e seções; o PDF é gerado e
///   guardado pelo servidor (`POST reports/`) e, ao concluir, é baixado e
///   aberto na pré-visualização;
/// - em cada card: visualizar (olho ou toque no card), baixar e
///   compartilhar baixam o PDF guardado daquele relatório (o documento da
///   geração, nunca remontado com os dados atuais);
/// - sem relatórios, estado vazio com "Gerar primeiro relatório".
class RelatoriosScreen extends ConsumerStatefulWidget {
  const RelatoriosScreen({super.key});

  @override
  ConsumerState<RelatoriosScreen> createState() => _RelatoriosScreenState();
}

class _RelatoriosScreenState extends ConsumerState<RelatoriosScreen> {
  var _filtros = const FiltrosRelatorios();

  Future<void> _escolherOrdem() async {
    final ordem = await showOrdemRelatoriosSheet(
      context: context,
      atual: _filtros.ordem,
    );
    if (ordem != null && mounted) {
      setState(() => _filtros = _filtros.copyWith(ordem: ordem));
    }
  }

  Future<void> _escolherPeriodo() async {
    final periodo = await showPeriodoRelatoriosSheet(
      context: context,
      atual: _filtros.periodo,
      hoje: ref.read(pacienteHojeProvider),
    );
    if (periodo != null && mounted) {
      setState(() => _filtros = _filtros.copyWith(periodo: periodo));
    }
  }

  /// Ação em andamento por relatório, de cada pessoa (a de outra pessoa
  /// nunca aparece na lista da ativa).
  final _busy = <(String, int), AcaoRelatorio>{};

  /// Relatórios com exclusão em andamento, de cada pessoa.
  final _deleting = <(String, int)>{};

  /// Melhoria aprovada: exclui o relatório (registro e PDF no servidor),
  /// depois de confirmar. Os dados usados na geração não mudam.
  Future<void> _excluir(String pacienteId, RelatorioGerado relatorio) async {
    final key = (pacienteId, relatorio.id);
    if (_deleting.contains(key) || _busy.containsKey(key)) return;
    final confirmed = await showAppConfirmDialog(
      context: context,
      title: 'Excluir relatório?',
      description: 'Esta ação não poderá ser desfeita.',
      confirmLabel: 'Excluir',
    );
    if (!confirmed || !mounted || _deleting.contains(key)) return;
    setState(() => _deleting.add(key));
    try {
      final deleted = await ref
          .read(relatoriosProvider.notifier)
          .excluir(pacienteId, relatorio);
      if (deleted && mounted) {
        showAppSuccessToast(context, 'Relatório excluído.');
      }
    } on Object catch (error) {
      if (mounted) {
        showAppErrorToast(
          context,
          userMessageFor(error, notFound: relatorioIndisponivelMessage),
        );
      }
    } finally {
      if (mounted) setState(() => _deleting.remove(key));
    }
  }

  Future<void> _openGerar() async {
    final pacienteId = ref.read(pacienteAtivoIdProvider);
    if (pacienteId == null) {
      showAppErrorToast(context, SemPacienteRelatorioException.message);
      return;
    }
    final relatorio = await showGerarRelatorioDialog(
      context: context,
      // Dia da pessoa cuidada (fuso dela), não o do aparelho.
      today: ref.read(pacienteHojeProvider),
      // Sempre na pessoa em que o diálogo foi aberto.
      onGenerate: (request) =>
          ref.read(relatoriosProvider.notifier).gerar(pacienteId, request),
    );
    if (relatorio == null || !mounted) return;
    // A pessoa mudou durante a geração: o relatório fica no histórico dela,
    // e nada é baixado nem aberto na tela da outra.
    if (ref.read(pacienteAtivoIdProvider) != pacienteId) return;
    // Abre o PDF recém-gerado (baixado do servidor), se a pessoa ainda for
    // a mesma.
    await _run(pacienteId, relatorio, AcaoRelatorio.visualizar);
  }

  Future<void> _run(
    String pacienteId,
    RelatorioGerado relatorio,
    AcaoRelatorio acao,
  ) async {
    final key = (pacienteId, relatorio.id);
    if (_busy.containsKey(key) || _deleting.contains(key)) return;
    setState(() => _busy[key] = acao);
    await runReportAction(
      context: context,
      ref: ref,
      pacienteId: pacienteId,
      relatorio: relatorio,
      acao: acao,
    );
    if (mounted) setState(() => _busy.remove(key));
  }

  Widget _list(
    String pacienteId,
    List<RelatorioGerado> relatorios, {
    required bool readOnly,
  }) {
    final visible = _filtros.aplicar(
      relatorios,
      hoje: ref.watch(pacienteHojeProvider),
      timezone: ref.watch(
        pacienteAtivoProvider.select((paciente) => paciente?.timezone),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppButton(
          label: 'Gerar relatório',
          icon: 'plus',
          iconSize: 20,
          // `gap-2` do botão + `mr-2` do ícone.
          iconSpacing: 16,
          onPressed: _openGerar,
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: AppFilterButton(
                key: const ValueKey('filtro-classificacao'),
                label: _filtros.ordem.shortLabel,
                semanticLabel: 'Classificação: ${_filtros.ordem.label}',
                active: _filtros.ordem != OrdemRelatorios.maisRecentes,
                onTap: _escolherOrdem,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AppFilterButton(
                key: const ValueKey('filtro-periodo'),
                label: _filtros.periodo.rotulo,
                semanticLabel: 'Período: ${_filtros.periodo.descricao}',
                active: !_filtros.periodo.isTodas,
                onTap: _escolherPeriodo,
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        if (visible.isEmpty)
          Column(
            key: const ValueKey('relatorios-sem-resultado'),
            children: [
              const AppEmptyState(
                icon: 'file-text',
                title: 'Nenhum relatório encontrado',
                message: 'Não há relatórios gerados no período selecionado.',
              ),
              AppButton(
                key: const ValueKey('limpar-filtros'),
                label: 'Limpar filtros',
                icon: 'x',
                variant: AppButtonVariant.outline,
                height: 40,
                expand: false,
                onPressed: () =>
                    setState(() => _filtros = const FiltrosRelatorios()),
              ),
            ],
          )
        else
          for (var i = 0; i < visible.length; i++) ...[
            if (i > 0) const SizedBox(height: 16),
            RelatorioCard(
              key: ValueKey('relatorio-${visible[i].id}'),
              relatorio: visible[i],
              busy: _busy[(pacienteId, visible[i].id)],
              deleting: _deleting.contains((pacienteId, visible[i].id)),
              // Pessoa arquivada: somente leitura (a API recusa).
              onDelete: visible[i].canDelete && !readOnly
                  ? () => _excluir(pacienteId, visible[i])
                  : null,
              onView: () =>
                  _run(pacienteId, visible[i], AcaoRelatorio.visualizar),
              onDownload: () =>
                  _run(pacienteId, visible[i], AcaoRelatorio.baixar),
              onShare: () =>
                  _run(pacienteId, visible[i], AcaoRelatorio.compartilhar),
            ),
          ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final pacienteId = ref.watch(pacienteAtivoIdProvider);
    final pacientes = ref.watch(pacientesProvider);
    final relatorios = ref.watch(relatoriosProvider);
    final isTablet =
        MediaQuery.sizeOf(context).width >= AppSpacing.tabletBreakpoint;
    final horizontalPadding = isTablet
        ? AppSpacing.screenPaddingTablet
        : AppSpacing.screenPaddingMobile;

    final loading = Padding(
      key: const ValueKey('relatorios-carregando'),
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(
        child: CircularProgressIndicator(color: context.careSyncColors.primary),
      ),
    );
    Widget error(String what, Object error, VoidCallback retry) =>
        AppActionMessage(
          key: const ValueKey('relatorios-erro'),
          message: 'Não foi possível carregar $what. ${userMessageFor(error)}',
          actionLabel: 'Tentar novamente',
          actionIcon: 'refresh-cw',
          onAction: retry,
        );
    final empty = Column(
      children: [
        const AppEmptyState(
          icon: 'file-text',
          message: 'Nenhum relatório gerado ainda',
        ),
        AppButton(
          label: 'Gerar primeiro relatório',
          icon: 'plus',
          iconSize: 20,
          iconSpacing: 16,
          expand: false,
          onPressed: _openGerar,
        ),
      ],
    );

    final Widget content;
    if (pacienteId == null) {
      // Sem pessoa ativa: nada é pedido à API; gerar mostra o aviso padrão.
      content = switch (pacientes) {
        AsyncError(error: final e) when !pacientes.isLoading => error(
          'as pessoas cuidadas',
          e,
          () => ref.read(pacientesProvider.notifier).reload(),
        ),
        AsyncData() when !pacientes.isLoading => empty,
        _ => loading,
      };
    } else {
      content = switch (relatorios) {
        AsyncData(value: final lista?) when lista.isEmpty => empty,
        AsyncData(value: final lista?) => _list(
          pacienteId,
          lista,
          readOnly: ref.watch(pacienteAtivoProvider)?.isArchived ?? false,
        ),
        AsyncError(error: final e) when !relatorios.isLoading => error(
          'os relatórios',
          e,
          () => ref.read(relatoriosProvider.notifier).reload(),
        ),
        // Carregando (inclusive após trocar a pessoa: a lista da anterior
        // nunca é mostrada).
        _ => loading,
      };
    }

    return HeaderScreenLayout(
      header: AppHeader(
        userName: user.name,
        notificationCount: user.notificationCount,
        onAvatarTap: () => context.push(RoutePaths.perfil),
      ),
      body: Padding(
        // `px-4 md:px-6 py-6` + `pb-20` da tela menos os 68px do BottomNav.
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          24,
          horizontalPadding,
          24 + 80 - AppBottomNav.height,
        ),
        child: content,
      ),
    );
  }
}
