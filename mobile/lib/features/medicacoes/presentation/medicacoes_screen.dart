import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/router/route_paths.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_action_message.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_fab.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/bottom_nav_shell.dart';
import '../../../core/widgets/colored_back_header.dart';
import '../../../core/widgets/sub_screen_layout.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../domain/medicacao.dart';
import '../state/medicacoes_providers.dart';
import 'widgets/adicionar_medicacao_dialog.dart';
import 'widgets/medicacao_cards.dart';

/// Minhas Medicações (PROJECT_SPEC.md, seção 2), fiel a
/// `MedicacoesScreen.tsx` do protótipo Figma Make:
/// - header verde com voltar (para o Início), título e subtítulo;
/// - cards de medicação com o estado tomado/não tomado; "Marcar como
///   tomado" marca a medicação e mostra um toast (no protótipo não há como
///   desmarcar nem excluir);
/// - estado vazio com a pílula; card informativo "Lembre-se";
/// - FAB verde (+) abre "Adicionar Medicação", que adiciona na lista e
///   mostra um toast;
/// - BottomNav sem aba ativa.
///
/// Melhorias aprovadas além do protótipo: editar (o mesmo formulário),
/// excluir (com confirmação e toast; na API é desativar, o histórico fica),
/// desmarcar "tomado" (com toast), vários horários por medicação (o
/// formulário segue a frequência) com o estado "tomado" por dose, e
/// lembretes locais reais, um por horário — a permissão de notificações é
/// pedida ao abrir a tela, onde o card "Lembre-se" explica os lembretes.
///
/// Dados pela API Django, da pessoa cuidada ativa: medicamentos ativos e as
/// doses de hoje (`today`, no fuso da pessoa). Carregando mostra o
/// indicador; falha, a mensagem com "Tentar novamente"; sem pessoa ativa,
/// o estado vazio (nada é pedido à API e o FAB avisa que falta a pessoa). Cores hardcoded (`#27AE60`, `#2F80ED`, `#56CCF2`,
/// `bg-white`) viram os tokens `success`, `primary`, `accent` e `card`.
class MedicacoesScreen extends ConsumerStatefulWidget {
  const MedicacoesScreen({super.key});

  @override
  ConsumerState<MedicacoesScreen> createState() => _MedicacoesScreenState();
}

class _MedicacoesScreenState extends ConsumerState<MedicacoesScreen> {
  final _form = AdicionarMedicacaoForm();

  /// Medicamentos com exclusão em andamento (toques repetidos ignorados).
  final _deleting = <int>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(medicacaoReminderSchedulerProvider).requestPermissions();
      // Abrir a tela também confere os lembretes com a API.
      ref.read(medicacaoReminderSyncProvider).sync();
    });
  }

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  MedicacoesNotifier get _notifier => ref.read(medicacoesProvider.notifier);

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RoutePaths.dashboard);
    }
  }

  void _openAdicionar() {
    if (ref.read(pacienteAtivoIdProvider) == null) {
      showAppErrorToast(context, SemPacienteAtivoException.message);
      return;
    }
    final notifier = _notifier;
    showAdicionarMedicacaoDialog(
      context: context,
      form: _form,
      onAdd: (draft) async {
        await notifier.add(draft);
        if (mounted) {
          showAppSuccessToast(context, 'Medicação adicionada com sucesso!');
        }
      },
    );
  }

  void _openEditar(Medicacao medicacao) {
    final notifier = _notifier;
    showEditarMedicacaoDialog(
      context: context,
      medicacao: medicacao,
      onSave: (draft) async {
        final changed = await notifier.edit(medicacao, draft);
        if (changed && mounted) {
          showAppSuccessToast(context, 'Medicação atualizada com sucesso!');
        }
      },
    );
  }

  /// Nome do medicamento no aviso; com várias doses, também o horário.
  String _doseName(Medicacao medicacao, DoseMedicacao dose, int doseCount) =>
      doseCount > 1 && dose.time != null
      ? '${medicacao.name} (${dose.time})'
      : medicacao.name;

  Future<void> _setTaken(
    Medicacao medicacao,
    DoseMedicacao dose, {
    required bool taken,
  }) async {
    final notifier = _notifier;
    final doseCount =
        ref.read(medicacoesProvider).value?.dosesOf(medicacao.id)?.length ?? 1;
    final name = _doseName(medicacao, dose, doseCount);
    try {
      final changed = taken
          ? await notifier.markTaken(medicacao, dose)
          : await notifier.undoTaken(medicacao, dose);
      if (!changed || !mounted) return;
      showAppSuccessToast(
        context,
        taken ? '$name marcado como tomado!' : '$name desmarcado como tomado!',
      );
    } on Object catch (error) {
      if (!mounted) return;
      showAppErrorToast(
        context,
        userMessageFor(
          error,
          notFound: taken
              ? medicacaoIndisponivelMessage
              : doseJaDesmarcadaMessage,
        ),
      );
    }
  }

  Future<void> _confirmDelete(Medicacao medicacao) async {
    if (!_deleting.add(medicacao.id)) return;
    try {
      final confirmed = await showAppConfirmDialog(
        context: context,
        title: 'Deseja excluir ${medicacao.name}?',
        description:
            'A medicação será removida da lista e os lembretes '
            'dela serão cancelados.',
        confirmLabel: 'Excluir',
        confirmColor: context.careSyncColors.destructive,
      );
      if (!confirmed || !mounted) return;
      await _notifier.deactivate(medicacao);
      if (mounted) {
        showAppSuccessToast(context, 'Medicação excluída com sucesso!');
      }
    } on Object catch (error) {
      if (mounted) {
        showAppErrorToast(
          context,
          userMessageFor(error, notFound: medicacaoIndisponivelMessage),
        );
      }
    } finally {
      _deleting.remove(medicacao.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final pacienteId = ref.watch(pacienteAtivoIdProvider);
    final pacientes = ref.watch(pacientesProvider);
    final medicacoes = ref.watch(medicacoesProvider);
    final isTablet =
        MediaQuery.sizeOf(context).width >= AppSpacing.tabletBreakpoint;
    final horizontalPadding = isTablet
        ? AppSpacing.screenPaddingTablet
        : AppSpacing.screenPaddingMobile;
    final gap = isTablet
        ? AppSpacing.sectionGapTablet
        : AppSpacing.sectionGapMobile;

    final loading = Padding(
      key: const ValueKey('medicacoes-carregando'),
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(child: CircularProgressIndicator(color: colors.primary)),
    );
    const empty = AppEmptyState(
      icon: 'pill',
      message: 'Nenhuma medicação cadastrada',
    );
    AppActionMessage error(String what, Object error, VoidCallback retry) =>
        AppActionMessage(
          key: const ValueKey('medicacoes-erro'),
          message: 'Não foi possível carregar $what. ${userMessageFor(error)}',
          actionLabel: 'Tentar novamente',
          actionIcon: 'refresh-cw',
          onAction: retry,
        );

    final List<Widget> content;
    if (pacienteId == null) {
      // Sem pessoa ativa: a lista de pessoas ainda carrega, falhou, ou a
      // conta não tem pessoas cuidadas.
      content = switch (pacientes) {
        AsyncError(error: final e) when !pacientes.isLoading => [
          error(
            'as pessoas cuidadas',
            e,
            () => ref.read(pacientesProvider.notifier).reload(),
          ),
        ],
        AsyncData() when !pacientes.isLoading => const [empty],
        _ => [loading],
      };
    } else {
      content = switch (medicacoes) {
        AsyncData(:final value) when value.medicacoes.isEmpty => const [empty],
        AsyncData(:final value) => [
          for (final m in value.medicacoes)
            MedicacaoCard(
              key: ValueKey('medicacao-${m.id}'),
              medicacao: m,
              doses: value.dosesOf(m.id),
              onMarkTaken: (dose) => _setTaken(m, dose, taken: true),
              onUnmarkTaken: (dose) => _setTaken(m, dose, taken: false),
              onEdit: () => _openEditar(m),
              onDelete: () => _confirmDelete(m),
            ),
        ],
        AsyncError(error: final e) => [
          error('as medicações', e, () => _notifier.reload()),
        ],
        // Carregando (inclusive após trocar a pessoa: os dados da anterior
        // nunca são mostrados).
        AsyncLoading() => [loading],
      };
    }
    final items = [...content, const LembreteInfoCard()];

    return SubScreenLayout(
      statusBarColor: colors.success,
      header: ColoredBackHeader(
        color: colors.success,
        title: 'Minhas Medicações',
        subtitle: 'Gerencie os medicamentos diários',
        onBack: _back,
      ),
      fab: AppFab(
        semanticLabel: 'Adicionar medicação',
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
            // `space-y-3 md:space-y-4`.
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) SizedBox(height: gap),
              items[i],
            ],
          ],
        ),
      ),
    );
  }
}
