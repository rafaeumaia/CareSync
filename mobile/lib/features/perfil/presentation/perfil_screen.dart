import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/phone_dialer.dart';
import '../../../core/router/route_paths.dart';
import '../../../core/session/current_user.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_header.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/bottom_nav_shell.dart';
import '../../../core/widgets/colored_back_header.dart';
import '../../../core/widgets/sub_screen_layout.dart';
import '../../pacientes/domain/paciente.dart';
import '../../pacientes/state/pacientes_providers.dart';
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
///   atualiza a tela na hora;
/// - BottomNav sem aba ativa.
///
/// Correções de inconsistências do protótipo (CLAUDE.md), sem mudar o
/// visual: a idade é calculada pela data de nascimento (no protótipo era
/// fixa); a data aparece no dia certo (o protótipo a lia em UTC e mostrava
/// o dia anterior no Brasil); as iniciais acompanham o nome; o diálogo só
/// aplica as alterações ao salvar; cores hardcoded viram tokens do tema.
///
/// Os dados vêm de [pacienteAtivoProvider] (a mesma fonte da identificação
/// nos relatórios em PDF); salvar altera só a pessoa ativa.
class PerfilScreen extends ConsumerWidget {
  const PerfilScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.careSyncColors;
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

    void back() {
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(RoutePaths.dashboard);
      }
    }

    Future<void> call(ContatoEmergencia contato) async {
      var opened = false;
      try {
        opened = await ref.read(phoneDialerProvider).dial(contato.phoneDigits);
      } catch (error) {
        debugPrint('Falha ao abrir o discador: $error');
      }
      if (!opened && context.mounted) {
        showAppErrorToast(context, 'Não foi possível abrir o discador.');
      }
    }

    void edit(Paciente atual) => showEditarPerfilDialog(
      context: context,
      paciente: atual,
      today: today,
      onSave: (update) async {
        await ref.read(pacientesProvider.notifier).save(atual.id, update);
        if (context.mounted) {
          showAppSuccessToast(context, 'Perfil atualizado com sucesso!');
        }
      },
    );

    final items = paciente == null
        ? const <Widget>[]
        : <Widget>[
            PerfilInfoCard(paciente: paciente, today: today),
            PerfilEnderecoCard(address: paciente.address),
            PerfilCondicoesCard(conditions: paciente.conditions),
            PerfilContatosCard(
              contacts: paciente.emergencyContacts,
              onCall: call,
            ),
            PerfilObservacoesCard(observations: paciente.observations),
            AppButton(
              label: 'Editar Informações',
              icon: 'pen',
              iconSize: 20,
              // `gap-2` do botão + `mr-2` do ícone.
              iconSpacing: 16,
              onPressed: () => edit(paciente),
            ),
          ];

    return SubScreenLayout(
      statusBarColor: colors.primary,
      statusBarGradient: gradient,
      header: ColoredBackHeader(
        color: colors.primary,
        gradient: gradient,
        title: 'Perfil do Idoso',
        onBack: back,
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
