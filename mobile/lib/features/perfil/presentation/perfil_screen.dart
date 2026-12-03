import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/platform/phone_dialer.dart';
import '../../../core/router/route_paths.dart';
import '../../../core/session/current_user.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_header.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/bottom_nav_shell.dart';
import '../../../core/widgets/colored_back_header.dart';
import '../../../core/widgets/sub_screen_layout.dart';
import '../../pacientes/domain/paciente.dart';
import '../../pacientes/presentation/widgets/paciente_selector.dart';
import '../../pacientes/state/pacientes_providers.dart';
import 'widgets/contato_emergencia_dialog.dart';
import 'widgets/editar_perfil_dialog.dart';
import 'widgets/perfil_cards.dart';

/// Perfil do Idoso (PROJECT_SPEC.md, seção 2) — o perfil da pessoa cuidada
/// ativa (escolhida no Início) —, fiel a `PerfilScreen.tsx`
/// do protótipo Figma Make:
/// - header em gradiente (`primary` → `accent`) com voltar (para o Início),
///   "Perfil do Idoso" e o avatar com as iniciais, sobreposto ao conteúdo;
/// - cards de nome/idade/nascimento, Endereço, Condições de Saúde, Contatos
///   de Emergência (o botão verde liga para o contato, como o `tel:` do
///   protótipo) e Observações Médicas;
/// - "Editar Informações" abre "Editar Perfil"; salvar mostra o toast e
///   atualiza a tela;
/// - BottomNav sem aba ativa.
///
/// Correções de inconsistências do protótipo (CLAUDE.md), sem mudar o
/// visual: a idade é calculada pela data de nascimento (no protótipo era
/// fixa); a data aparece no dia certo (o protótipo a lia em UTC e mostrava
/// o dia anterior no Brasil); as iniciais acompanham o nome; o diálogo só
/// aplica as alterações ao salvar; cores hardcoded viram tokens do tema.
///
/// Com a API (aprovado fora do protótipo): carregando, falha com "Tentar
/// novamente" e conta sem pessoas cuidadas têm estado próprio; para quem
/// gerencia a pessoa, os contatos podem ser adicionados, editados e
/// excluídos, e "Arquivar pessoa cuidada" (com confirmação) a tira da lista.
/// Quem não gerencia só vê (a API recusaria as alterações).
///
/// Os dados vêm de [pacienteAtivoProvider] (a mesma fonte da identificação
/// nos relatórios em PDF); salvar altera só a pessoa ativa.
class PerfilScreen extends ConsumerStatefulWidget {
  const PerfilScreen({super.key});

  @override
  ConsumerState<PerfilScreen> createState() => _PerfilScreenState();
}

class _PerfilScreenState extends ConsumerState<PerfilScreen> {
  var _archiving = false;

  /// Contatos com exclusão em andamento (toques repetidos não repetem).
  final _deleting = <int>{};

  static const _contactGone = 'Este contato não está mais disponível.';

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RoutePaths.dashboard);
    }
  }

  Future<void> _call(ContatoEmergencia contato) async {
    var opened = false;
    try {
      opened = await ref.read(phoneDialerProvider).dial(contato.phoneDigits);
    } catch (error) {
      debugPrint('Falha ao abrir o discador: $error');
    }
    if (!opened && mounted) {
      showAppErrorToast(context, 'Não foi possível abrir o discador.');
    }
  }

  Future<void> _edit(Paciente atual) async {
    final saved = await showEditarPerfilDialog(
      context: context,
      paciente: atual,
      today: ref.read(currentDateProvider),
      onSave: (update) =>
          ref.read(pacientesProvider.notifier).save(atual.id, update),
    );
    if (saved && mounted) {
      showAppSuccessToast(context, 'Perfil atualizado com sucesso!');
    }
  }

  Future<void> _archive(Paciente atual) async {
    if (_archiving) return;
    final confirmed = await showAppConfirmDialog(
      context: context,
      title: 'Arquivar ${atual.name}?',
      description:
          'A pessoa sairá da lista de pessoas cuidadas de todos que cuidam '
          'dela. Os dados registrados são mantidos.',
      confirmLabel: 'Arquivar',
      confirmColor: context.careSyncColors.destructive,
    );
    if (!confirmed || !mounted) return;
    setState(() => _archiving = true);
    try {
      await ref.read(pacientesProvider.notifier).archive(atual.id);
      if (!mounted) return;
      showAppSuccessToast(context, 'Pessoa cuidada arquivada.');
      context.go(RoutePaths.dashboard);
    } on Object catch (error) {
      if (!mounted) return;
      showAppErrorToast(
        context,
        userMessageFor(
          error,
          notFound: 'Esta pessoa cuidada não está mais disponível.',
        ),
      );
    } finally {
      if (mounted) setState(() => _archiving = false);
    }
  }

  ContatosEmergenciaNotifier _contatos(String pacienteId) =>
      ref.read(contatosEmergenciaProvider(pacienteId).notifier);

  Future<void> _addContact(String pacienteId) async {
    final saved = await showContatoEmergenciaDialog(
      context: context,
      onSave: (draft) => _contatos(pacienteId).add(draft),
    );
    if (saved && mounted) showAppSuccessToast(context, 'Contato adicionado!');
  }

  Future<void> _editContact(String pacienteId, ContatoEmergencia c) async {
    final saved = await showContatoEmergenciaDialog(
      context: context,
      contato: c,
      onSave: (draft) => _contatos(pacienteId).save(c.id, draft),
    );
    if (saved && mounted) showAppSuccessToast(context, 'Contato atualizado!');
  }

  Future<void> _deleteContact(String pacienteId, ContatoEmergencia c) async {
    if (_deleting.contains(c.id)) return;
    final confirmed = await showAppConfirmDialog(
      context: context,
      title: 'Excluir ${c.name}?',
      description: 'O contato será removido dos contatos de emergência.',
      confirmLabel: 'Excluir',
      confirmColor: context.careSyncColors.destructive,
    );
    if (!confirmed || !mounted || !_deleting.add(c.id)) return;
    try {
      await _contatos(pacienteId).delete(c.id);
      if (mounted) showAppSuccessToast(context, 'Contato excluído.');
    } on Object catch (error) {
      if (!mounted) return;
      showAppErrorToast(context, userMessageFor(error, notFound: _contactGone));
      // Já excluído por outra pessoa: a lista volta a refletir a API.
      if (error is NotFoundException) _contatos(pacienteId).reload();
    } finally {
      _deleting.remove(c.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final pacientes = ref.watch(pacientesProvider);
    final paciente = ref.watch(pacienteAtivoProvider);
    final today = ref.watch(currentDateProvider);
    final isTablet =
        MediaQuery.sizeOf(context).width >= AppSpacing.tabletBreakpoint;
    final horizontalPadding = isTablet
        ? AppSpacing.screenPaddingTablet
        : AppSpacing.screenPaddingMobile;
    final gap = isTablet
        ? AppSpacing.sectionGapTablet
        : AppSpacing.sectionGapMobile;
    // `bg-gradient-to-r from-[#2F80ED] to-[#56CCF2]`.
    final gradient = LinearGradient(colors: [colors.primary, colors.accent]);

    final List<Widget> items;
    if (paciente != null) {
      final id = paciente.id;
      final contatos = ref.watch(contatosEmergenciaProvider(id));
      final contatosLoading = contatos.isLoading && !contatos.hasValue;
      final manage = paciente.canManage;
      items = [
        PerfilInfoCard(paciente: paciente, today: today),
        PerfilEnderecoCard(address: paciente.address),
        PerfilCondicoesCard(conditions: paciente.conditions),
        PerfilContatosCard(
          contacts: contatos.value ?? const [],
          loading: contatosLoading,
          errorMessage: !contatosLoading && contatos.hasError
              ? 'Não foi possível carregar os contatos. '
                    '${userMessageFor(contatos.error!)}'
              : null,
          onRetry: () => _contatos(id).reload(),
          onCall: _call,
          onAdd: manage ? () => _addContact(id) : null,
          onEdit: manage ? (c) => _editContact(id, c) : null,
          onDelete: manage ? (c) => _deleteContact(id, c) : null,
        ),
        PerfilObservacoesCard(observations: paciente.observations),
        if (manage) ...[
          AppButton(
            label: 'Editar Informações',
            icon: 'pen',
            iconSize: 20,
            // `gap-2` do botão + `mr-2` do ícone.
            iconSpacing: 16,
            onPressed: _archiving ? null : () => _edit(paciente),
          ),
          AppButton(
            key: const ValueKey('arquivar-paciente'),
            label: _archiving ? 'Arquivando...' : 'Arquivar pessoa cuidada',
            icon: 'archive',
            iconSize: 20,
            iconSpacing: 16,
            variant: AppButtonVariant.outline,
            color: colors.destructive,
            loading: _archiving,
            onPressed: () => _archive(paciente),
          ),
        ],
      ];
    } else if (pacientes.isLoading || !pacientes.hasValue) {
      final failed = !pacientes.isLoading && pacientes.hasError;
      items = [
        if (failed)
          _PerfilMessage(
            key: const ValueKey('perfil-erro'),
            message:
                'Não foi possível carregar as pessoas cuidadas. '
                '${userMessageFor(pacientes.error!)}',
            actionLabel: 'Tentar novamente',
            actionIcon: 'refresh-cw',
            onAction: () => ref.read(pacientesProvider.notifier).reload(),
          )
        else
          Padding(
            key: const ValueKey('perfil-carregando'),
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: CircularProgressIndicator(color: colors.primary),
            ),
          ),
      ];
    } else {
      items = [
        _PerfilMessage(
          key: const ValueKey('perfil-vazio'),
          icon: 'users',
          message: 'Nenhuma pessoa cuidada cadastrada.',
          actionLabel: 'Adicionar pessoa cuidada',
          actionIcon: 'plus',
          onAction: () =>
              showAdicionarPacienteDialog(context: context, ref: ref),
        ),
      ];
    }

    return SubScreenLayout(
      statusBarColor: colors.primary,
      statusBarGradient: gradient,
      header: ColoredBackHeader(
        color: colors.primary,
        gradient: gradient,
        title: 'Perfil do Idoso',
        onBack: _back,
        // `pb-12`.
        bottomPadding: 48,
        bottom: PerfilAvatar(initials: initialsOf(paciente?.name ?? '')),
      ),
      body: Padding(
        // `px-4 md:px-6 pt-20 pb-6` + `pb-20` da tela menos os 68px do
        // BottomNav.
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          80,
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

/// Perfil sem pessoa para mostrar (falha ao carregar ou conta sem pessoas):
/// o estado vazio padrão das listas e um botão outline de 36px.
class _PerfilMessage extends StatelessWidget {
  const _PerfilMessage({
    super.key,
    required this.message,
    required this.actionLabel,
    required this.actionIcon,
    required this.onAction,
    this.icon,
  });

  final String message;
  final String actionLabel;
  final String actionIcon;
  final VoidCallback onAction;
  final String? icon;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null)
          AppEmptyState(message: message, icon: icon)
        else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: AppTypography.inter(
                size: 16,
                lineHeight: 24,
                color: context.careSyncColors.mutedForeground,
              ),
            ),
          ),
        AppButton(
          label: actionLabel,
          icon: actionIcon,
          height: 36,
          variant: AppButtonVariant.outline,
          onPressed: onAction,
        ),
      ],
    );
  }
}
