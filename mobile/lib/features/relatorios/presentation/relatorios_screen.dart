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
import '../../../core/widgets/app_header.dart';
import '../../../core/widgets/app_segmented_tabs.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/bottom_nav_shell.dart';
import '../../../core/widgets/header_screen_layout.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../domain/relatorio.dart';
import '../state/relatorios_providers.dart';
import 'report_flow.dart';
import 'widgets/gerar_relatorio_dialog.dart';
import 'widgets/relatorio_card.dart';

/// Relatórios (PROJECT_SPEC.md, seção 2), no visual de
/// `RelatoriosScreen.tsx` do protótipo Figma Make (header padrão, abas
/// "Todos"/"Saúde"/"Alimentação", cards com "Baixar" e "Compartilhar",
/// BottomNav com "Relatórios" ativa), com os relatórios reais da API:
/// - a lista é o histórico do servidor da pessoa cuidada ativa, do mais
///   recente para o mais antigo;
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
  var _filtro = FiltroRelatorio.todos;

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
    final visible = [
      for (final r in relatorios)
        if (_filtro.inclui(r)) r,
    ];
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
        AppSegmentedTabs(
          labels: [for (final f in FiltroRelatorio.values) f.label],
          selectedIndex: _filtro.index,
          onChanged: (index) =>
              setState(() => _filtro = FiltroRelatorio.values[index]),
        ),
        const SizedBox(height: 24),
        if (visible.isEmpty)
          const AppEmptyState(message: 'Nenhum relatório nesta categoria')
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
