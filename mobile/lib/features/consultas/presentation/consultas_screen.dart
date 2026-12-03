import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/router/route_paths.dart';
import '../../../core/session/current_user.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_action_message.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_fab.dart';
import '../../../core/widgets/app_header.dart';
import '../../../core/widgets/app_segmented_tabs.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/bottom_nav_shell.dart';
import '../../../core/widgets/header_screen_layout.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../domain/consulta.dart';
import '../state/consultas_providers.dart';
import 'widgets/consulta_cards.dart';
import 'widgets/consulta_status.dart';
import 'widgets/nova_consulta_dialog.dart';

/// Consultas / Agenda (PROJECT_SPEC.md, seção 2), fiel a
/// `ConsultasScreen.tsx` do protótipo Figma Make:
/// - header padrão; abas "Próximas" / "Passadas" filtradas pela data;
/// - "Próximas": cards com editar e excluir; estado vazio com estetoscópio;
///   excluir pede confirmação ("Excluir consulta?") antes do DELETE;
/// - "Passadas": cards esmaecidos, sem ações; estado vazio só com texto;
/// - FAB (+) abre o diálogo "Nova Consulta", que adiciona na lista.
///
/// Além do protótipo (aprovado): editar abre "Editar Consulta" (o mesmo
/// formulário, preenchido), e cada card mostra o selo da situação
/// (agendada, realizada, cancelada), que ao toque permite mudá-la. As abas
/// continuam separadas só pela data, como na API: uma consulta futura
/// cancelada fica em "Próximas" com o selo "Cancelada".
///
/// Dados pela API Django, da pessoa cuidada ativa: cada aba usa o filtro
/// `upcoming` (a API decide o que é "hoje", no fuso da pessoa; o próprio dia
/// fica em "Próximas") e mantém a ordem da API. Carregando mostra o
/// indicador; falha, a mensagem com "Tentar novamente"; sem pessoa ativa,
/// o estado vazio (nada é pedido à API e o FAB avisa que falta a pessoa).
///
/// Correções de inconsistências do protótipo (CLAUDE.md): o protótipo
/// interpreta `'aaaa-mm-dd'` em UTC, o que no Brasil exibia a data um dia
/// antes e mandava as consultas do próprio dia para "Passadas"; aqui a data
/// é tratada como dia local. Cores hardcoded viram tokens do tema.
class ConsultasScreen extends ConsumerStatefulWidget {
  const ConsultasScreen({super.key});

  @override
  ConsumerState<ConsultasScreen> createState() => _ConsultasScreenState();
}

class _ConsultasScreenState extends ConsumerState<ConsultasScreen> {
  static const _upcomingTab = 0;

  int _selectedTab = _upcomingTab;
  final _form = NovaConsultaForm();

  /// Abas já abertas nesta visita à tela: continuam carregadas (trocar de
  /// aba não busca de novo); a de "Passadas" só é buscada quando aberta.
  final _openedTabs = {ConsultasAba.proximas};

  /// Consultas com exclusão ou mudança de situação em andamento (toques
  /// repetidos são ignorados).
  final _pending = <int>{};

  ConsultasActions get _actions => ref.read(consultasActionsProvider);

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  void _selectTab(int index) => setState(() {
    _selectedTab = index;
    _openedTabs.add(ConsultasAba.values[index]);
  });

  void _openNovaConsulta() {
    if (ref.read(pacienteAtivoIdProvider) == null) {
      showAppErrorToast(context, SemPacienteAtivoException.message);
      return;
    }
    showNovaConsultaDialog(
      context: context,
      form: _form,
      today: ref.read(currentDateProvider),
      onAdd: _actions.create,
    );
  }

  void _openEditarConsulta(Consulta consulta) {
    showEditarConsultaDialog(
      context: context,
      consulta: consulta,
      today: ref.read(currentDateProvider),
      onSave: (draft) => _actions.edit(consulta, draft),
    );
  }

  /// Roda [action] para [consulta] (sem toques repetidos); com erro, a
  /// lista continua como estava e um aviso explica o que houve.
  Future<void> _run(Consulta consulta, Future<void> Function() action) async {
    if (!_pending.add(consulta.id)) return;
    try {
      await action();
    } on Object catch (error) {
      if (mounted) {
        showAppErrorToast(
          context,
          userMessageFor(error, notFound: consultaIndisponivelMessage),
        );
      }
    } finally {
      _pending.remove(consulta.id);
    }
  }

  Future<void> _changeStatus(Consulta consulta) async {
    if (_pending.contains(consulta.id)) return;
    final status = await showConsultaStatusDialog(
      context: context,
      consulta: consulta,
    );
    if (status == null || status == consulta.status || !mounted) return;
    await _run(consulta, () => _actions.setStatus(consulta, status));
  }

  /// Pede confirmação e exclui. "Voltar" não faz nada; enquanto a
  /// confirmação está aberta ou a exclusão está em andamento, novos toques
  /// em excluir são ignorados.
  Future<void> _delete(Consulta consulta) async {
    if (!_pending.add(consulta.id)) return;
    final bool confirmed;
    try {
      confirmed = await showAppConfirmDialog(
        context: context,
        title: 'Excluir consulta?',
        description:
            'A consulta será removida da agenda desta pessoa cuidada, '
            'para todos que a acompanham.',
        confirmLabel: 'Excluir',
        cancelLabel: 'Voltar',
        confirmColor: context.careSyncColors.destructive,
      );
    } finally {
      _pending.remove(consulta.id);
    }
    if (!confirmed || !mounted) return;
    await _run(consulta, () => _actions.delete(consulta));
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final pacienteId = ref.watch(pacienteAtivoIdProvider);
    final pacientes = ref.watch(pacientesProvider);
    final aba = ConsultasAba.values[_selectedTab];
    // Mantém carregadas as abas já abertas.
    for (final opened in _openedTabs) {
      ref.watch(consultasProvider(opened));
    }
    final consultas = ref.watch(consultasProvider(aba));
    final isTablet =
        MediaQuery.sizeOf(context).width >= AppSpacing.tabletBreakpoint;
    final horizontalPadding = isTablet
        ? AppSpacing.screenPaddingTablet
        : AppSpacing.screenPaddingMobile;
    final showingUpcoming = aba == ConsultasAba.proximas;
    final colors = context.careSyncColors;

    final loading = Padding(
      key: const ValueKey('consultas-carregando'),
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(child: CircularProgressIndicator(color: colors.primary)),
    );
    Widget emptyState() => showingUpcoming
        ? const ConsultasEmptyState(
            icon: 'stethoscope',
            message: 'Nenhuma consulta agendada',
          )
        : const ConsultasEmptyState(message: 'Nenhuma consulta passada');

    final List<Widget> items;
    if (pacienteId == null) {
      // Sem pessoa ativa: a lista de pessoas ainda carrega, falhou, ou a
      // conta não tem pessoas cuidadas (nenhuma consulta para mostrar).
      items = switch (pacientes) {
        AsyncError(:final error) when !pacientes.isLoading => [
          AppActionMessage(
            key: const ValueKey('consultas-erro'),
            message:
                'Não foi possível carregar as pessoas cuidadas. '
                '${userMessageFor(error)}',
            actionLabel: 'Tentar novamente',
            actionIcon: 'refresh-cw',
            onAction: () => ref.read(pacientesProvider.notifier).reload(),
          ),
        ],
        AsyncData() when !pacientes.isLoading => [emptyState()],
        _ => [loading],
      };
    } else {
      items = switch (consultas) {
        AsyncData(:final value) when value.isEmpty => [emptyState()],
        AsyncData(:final value) when showingUpcoming => [
          for (final c in value)
            UpcomingConsultaCard(
              key: ValueKey('consulta-${c.id}'),
              consulta: c,
              onEdit: () => _openEditarConsulta(c),
              onDelete: () => _delete(c),
              onStatusTap: () => _changeStatus(c),
            ),
        ],
        AsyncData(:final value) => [
          for (final c in value)
            PastConsultaCard(
              key: ValueKey('consulta-${c.id}'),
              consulta: c,
              onStatusTap: () => _changeStatus(c),
            ),
        ],
        AsyncError(:final error) => [
          AppActionMessage(
            key: const ValueKey('consultas-erro'),
            message:
                'Não foi possível carregar as consultas. '
                '${userMessageFor(error)}',
            actionLabel: 'Tentar novamente',
            actionIcon: 'refresh-cw',
            onAction: () => ref.read(consultasProvider(aba).notifier).reload(),
          ),
        ],
        // Carregando (inclusive depois de trocar a pessoa: a lista da
        // pessoa anterior nunca é mostrada).
        AsyncLoading() => [loading],
      };
    }

    return HeaderScreenLayout(
      header: AppHeader(
        userName: user.name,
        notificationCount: user.notificationCount,
        onAvatarTap: () => context.push(RoutePaths.perfil),
      ),
      fab: AppFab(semanticLabel: 'Nova consulta', onPressed: _openNovaConsulta),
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
            AppSegmentedTabs(
              labels: const ['Próximas', 'Passadas'],
              selectedIndex: _selectedTab,
              onChanged: _selectTab,
            ),
            // `gap-2` do Tabs + `mb-6` da lista de abas.
            const SizedBox(height: 32),
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(height: 16),
              items[i],
            ],
          ],
        ),
      ),
    );
  }
}
