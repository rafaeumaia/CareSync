import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/router/route_paths.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_action_message.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_fab.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/bottom_nav_shell.dart';
import '../../../core/widgets/colored_back_header.dart';
import '../../../core/widgets/sub_screen_layout.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../domain/hidratacao.dart';
import '../domain/refeicao.dart';
import '../state/alimentacao_providers.dart';
import 'widgets/adicionar_refeicao_dialog.dart';
import 'widgets/alimentacao_cards.dart';
import 'widgets/historico_agua_dialog.dart';
import 'widgets/meta_agua_dialog.dart';
import 'widgets/plano_alimentar_dialog.dart';

/// Alimentação (PROJECT_SPEC.md, seção 2), fiel a `AlimentacaoScreen.tsx`
/// do protótipo Figma Make:
/// - header verde com voltar (para o Início), título e subtítulo;
/// - "Refeições do Dia": "Confirmar refeição" confirma a refeição e mostra
///   um toast (no protótipo não há como desfazer);
/// - "Hidratação": os botões somam água até a meta diária, com toast;
/// - "Recomendações" e "Planejamento Semanal", com conteúdo fixo;
/// - FAB verde (+) abre "Adicionar Refeição";
/// - BottomNav sem aba ativa.
///
/// Melhorias aprovadas além do protótipo: "Adicionar Refeição" registra de
/// verdade uma refeição avulsa de hoje, que aparece em "Refeições do Dia";
/// cada toque de água é um registro, e o toast tem "Desfazer", que remove
/// exatamente aquele registro.
///
/// Melhorias aprovadas depois: uma refeição confirmada pode ser desfeita
/// ("Refeição realizada" / "Desfazer": apaga só o registro de hoje, o plano
/// continua); refeições avulsas podem ser corrigidas e excluídas; a meta
/// diária de água é editada pelo lápis do card (quem gerencia a pessoa); e
/// a água tem "Desfazer último registro" e "Registros de hoje" (com
/// exclusão de um registro), além do "Desfazer" do toast.
///
/// Dados da API (`nutrition/today/`, no fuso da pessoa cuidada ativa):
/// carregando, indicador; falha, a mensagem com "Tentar novamente"; sem
/// pessoa ativa, "Refeições do Dia" vazio, sem hidratação nem semana, e o
/// FAB e "Gerenciar plano" avisam que falta a pessoa. "Recomendações" é conteúdo fixo do
/// protótipo e aparece sempre.
///
/// Cores hardcoded (`#27AE60`, `#F2994A`, `#EB5757`, `#2F80ED`,
/// `bg-white`) viram os tokens `success`, `warning`, `destructive`,
/// `primary` e `card`.
class AlimentacaoScreen extends ConsumerWidget {
  const AlimentacaoScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.careSyncColors;
    final pacienteId = ref.watch(pacienteAtivoIdProvider);
    final canManage = ref.watch(
      pacienteAtivoProvider.select((p) => p?.canManage ?? false),
    );
    final pacientes = ref.watch(pacientesProvider);
    final hoje = ref.watch(alimentacaoHojeProvider);
    final planejamento = ref.watch(planejamentoSemanalProvider);
    final isTablet =
        MediaQuery.sizeOf(context).width >= AppSpacing.tabletBreakpoint;
    final horizontalPadding = isTablet
        ? AppSpacing.screenPaddingTablet
        : AppSpacing.screenPaddingMobile;
    // `space-y-4 md:space-y-6`.
    final gap = isTablet ? 24.0 : 16.0;
    AlimentacaoHojeNotifier notifier() =>
        ref.read(alimentacaoHojeProvider.notifier);

    void back() {
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(RoutePaths.dashboard);
      }
    }

    Future<void> confirm(Refeicao refeicao) async {
      try {
        final updated = await notifier().confirmar(refeicao);
        if (updated != null && context.mounted) {
          showAppSuccessToast(context, '${updated.name} confirmado!');
        }
      } on Object catch (error) {
        if (context.mounted) {
          showAppErrorToast(
            context,
            userMessageFor(error, notFound: refeicaoIndisponivelMessage),
          );
        }
      }
    }

    // O "Desfazer" pode ser tocado depois de sair da tela ou de trocar a
    // pessoa: usa o container (não o `ref` da tela) e leva consigo a pessoa
    // e o registro exatos.
    final container = ProviderScope.containerOf(context);

    Future<void> desfazer(AguaRegistrada agua) async {
      try {
        final result = await container
            .read(alimentacaoHojeProvider.notifier)
            .desfazerAgua(agua);
        if (result == DesfazerAgua.jaRemovido && context.mounted) {
          showAppErrorToast(context, aguaJaRemovidaMessage);
        }
      } on Object catch (error) {
        if (context.mounted) {
          showAppErrorToast(
            context,
            'Não foi possível desfazer. ${userMessageFor(error)}',
          );
        }
      }
    }

    Future<void> addAgua(int amountMl) async {
      final AguaRegistrada added;
      try {
        added = await notifier().adicionarAgua(amountMl);
      } on Object catch (error) {
        if (context.mounted) showAppErrorToast(context, userMessageFor(error));
        return;
      }
      if (!context.mounted) return;
      showAppSuccessToast(
        context,
        '+${amountMl}ml de água registrado!',
        actionLabel: 'Desfazer',
        onAction: () => desfazer(added),
      );
    }

    Future<void> undoRefeicao(Refeicao refeicao) async {
      try {
        final undone = await notifier().desfazerConfirmacao(refeicao);
        if (undone && context.mounted) {
          showAppSuccessToast(
            context,
            'Confirmação de ${refeicao.name} desfeita.',
          );
        }
      } on Object catch (error) {
        if (context.mounted) {
          showAppErrorToast(
            context,
            'Não foi possível desfazer. ${userMessageFor(error)}',
          );
        }
      }
    }

    void editAvulsa(RegistroRefeicao registro) {
      showAdicionarRefeicaoDialog(
        context: context,
        original: registro,
        onAdd: (draft) async {
          final changed = await notifier().editarRefeicaoAvulsa(
            registro,
            draft,
          );
          if (changed && context.mounted) {
            showAppSuccessToast(context, 'Refeição atualizada!');
          }
        },
      );
    }

    Future<void> deleteAvulsa(RegistroRefeicao registro) async {
      final confirmed = await showAppConfirmDialog(
        context: context,
        title: 'Excluir refeição?',
        description:
            '"${registro.name}" será excluída dos registros de hoje. Esta '
            'ação não poderá ser desfeita.',
        confirmLabel: 'Excluir',
        confirmColor: colors.destructive,
      );
      if (!confirmed || !context.mounted) return;
      try {
        final deleted = await notifier().excluirRefeicaoAvulsa(registro);
        if (deleted && context.mounted) {
          showAppSuccessToast(context, 'Refeição excluída.');
        }
      } on Object catch (error) {
        if (context.mounted) {
          showAppErrorToast(
            context,
            userMessageFor(error, notFound: refeicaoAvulsaIndisponivelMessage),
          );
        }
      }
    }

    Future<void> editGoal() async {
      final paciente = ref.read(pacienteAtivoProvider);
      if (paciente == null) return;
      final saved = await showMetaAguaDialog(
        context: context,
        currentGoalMl: paciente.dailyWaterGoalMl,
        onSave: (goal) => ref
            .read(pacientesProvider.notifier)
            .saveWaterGoal(paciente.id, goal),
      );
      if (saved && context.mounted) {
        showAppSuccessToast(context, 'Meta diária atualizada!');
      }
    }

    /// Exclui [registro] de água e avisa o resultado.
    Future<void> excluirAgua(RegistroAgua registro, String sucesso) async {
      try {
        final result = await notifier().excluirAgua(registro);
        if (!context.mounted) return;
        switch (result) {
          case DesfazerAgua.desfeito:
            showAppSuccessToast(context, sucesso);
          case DesfazerAgua.jaRemovido:
            showAppErrorToast(context, aguaJaRemovidaMessage);
          case DesfazerAgua.emAndamento:
            break;
        }
      } on Object catch (error) {
        if (context.mounted) {
          showAppErrorToast(
            context,
            'Não foi possível excluir o registro. ${userMessageFor(error)}',
          );
        }
      }
    }

    void undoLastAgua(Hidratacao hidratacao) {
      final ultimo = hidratacao.ultimoRegistro;
      if (ultimo == null) return;
      excluirAgua(ultimo, 'Registro de ${ultimo.amountMl}ml desfeito.');
    }

    void openHistoricoAgua() {
      final pacienteId = ref.read(pacienteAtivoIdProvider);
      if (pacienteId == null) return;
      showHistoricoAguaDialog(
        context: context,
        pacienteId: pacienteId,
        onDelete: (registro) =>
            excluirAgua(registro, 'Registro de água excluído.'),
      );
    }

    Future<void> addRefeicao(RefeicaoAvulsaDraft draft) async {
      await notifier().adicionarRefeicao(draft);
      if (context.mounted) {
        showAppSuccessToast(context, 'Refeição adicionada!');
      }
    }

    void openAdicionar() {
      if (ref.read(pacienteAtivoIdProvider) == null) {
        showAppErrorToast(context, SemPacienteAtivoException.message);
        return;
      }
      showAdicionarRefeicaoDialog(context: context, onAdd: addRefeicao);
    }

    void openPlano() {
      final pacienteId = ref.read(pacienteAtivoIdProvider);
      if (pacienteId == null) {
        showAppErrorToast(context, SemPacienteAtivoException.message);
        return;
      }
      showPlanoAlimentarDialog(context: context, pacienteId: pacienteId);
    }

    final loading = Padding(
      key: const ValueKey('alimentacao-carregando'),
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(child: CircularProgressIndicator(color: colors.success)),
    );
    AppActionMessage error(String what, Object error, VoidCallback retry) =>
        AppActionMessage(
          key: const ValueKey('alimentacao-erro'),
          message: 'Não foi possível carregar $what. ${userMessageFor(error)}',
          actionLabel: 'Tentar novamente',
          actionIcon: 'refresh-cw',
          onAction: retry,
        );
    final emptyMeals = RefeicoesDoDiaCard(
      refeicoes: const [],
      onConfirm: (_) {},
      onManagePlan: openPlano,
    );

    final List<Widget> content;
    if (pacienteId == null) {
      // Sem pessoa ativa: a lista de pessoas ainda carrega, falhou, ou a
      // conta não tem pessoas cuidadas. Nada de Alimentação é pedido.
      content = switch (pacientes) {
        AsyncError(error: final e) when !pacientes.isLoading => [
          error(
            'as pessoas cuidadas',
            e,
            () => ref.read(pacientesProvider.notifier).reload(),
          ),
        ],
        AsyncData() when !pacientes.isLoading => [emptyMeals],
        _ => [loading],
      };
    } else {
      content = switch (hoje) {
        AsyncData(value: final hoje?) => [
          RefeicoesDoDiaCard(
            refeicoes: hoje.refeicoes,
            avulsas: hoje.outrosRegistros,
            onConfirm: confirm,
            onUndo: undoRefeicao,
            onEditAvulsa: editAvulsa,
            onDeleteAvulsa: deleteAvulsa,
            onManagePlan: openPlano,
          ),
          HidratacaoCard(
            hidratacao: hoje.hidratacao,
            onAdd: addAgua,
            onEditGoal: canManage ? editGoal : null,
            onUndoLast: () => undoLastAgua(hoje.hidratacao),
            onOpenHistory: openHistoricoAgua,
          ),
        ],
        AsyncData() => [emptyMeals],
        AsyncError(error: final e) => [
          error('a alimentação', e, () => notifier().reload()),
        ],
        // Carregando (inclusive após trocar a pessoa: os dados da anterior
        // nunca são mostrados).
        AsyncLoading() => [loading],
      };
    }

    final items = <Widget>[
      ...content,
      const RecomendacoesCard(),
      if (pacienteId != null && planejamento != null)
        PlanejamentoSemanalCard(dias: planejamento),
    ];

    return SubScreenLayout(
      statusBarColor: colors.success,
      header: ColoredBackHeader(
        color: colors.success,
        title: 'Alimentação 🥗',
        subtitle: 'Mantenha uma alimentação equilibrada e saudável',
        onBack: back,
      ),
      fab: AppFab(
        semanticLabel: 'Adicionar refeição',
        color: colors.success,
        onPressed: openAdicionar,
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
