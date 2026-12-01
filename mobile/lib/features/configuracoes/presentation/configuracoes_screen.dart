import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/route_paths.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/theme/theme_mode_provider.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_switch.dart';
import '../../../core/widgets/bottom_nav_shell.dart';
import '../../../core/widgets/colored_back_header.dart';
import '../../../core/widgets/sub_screen_layout.dart';
import '../../../core/widgets/tinted_icon_circle.dart';
import 'widgets/settings_widgets.dart';
import '../../auth/state/auth_providers.dart';

/// Configurações (PROJECT_SPEC.md, seção 2), fiel a
/// `ConfiguracoesScreen.tsx` do protótipo Figma Make. São configurações da
/// conta de quem usa o app (cuidador/familiar), não da pessoa cuidada:
/// - header azul com voltar (para o Início) e o título;
/// - "Conta": "Alterar senha" (sem ação no protótipo);
/// - "Preferências": "Notificações" (switch fixo ligado no protótipo),
///   "Tema escuro" (funciona: muda o tema do app inteiro na hora) e
///   "Idioma — Português" (sem ação no protótipo);
/// - "Suporte": "Ajuda / FAQ" (sem ação no protótipo);
/// - "Sair" pede confirmação e volta ao Login;
/// - versão do app; BottomNav sem aba ativa.
///
/// No protótipo a tela não tinha ponto de entrada; aqui ela é aberta pela
/// engrenagem do header padrão. Cores hardcoded viram tokens do tema.
class ConfiguracoesScreen extends ConsumerWidget {
  const ConfiguracoesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.careSyncColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isTablet =
        MediaQuery.sizeOf(context).width >= AppSpacing.tabletBreakpoint;
    final horizontalPadding = isTablet
        ? AppSpacing.screenPaddingTablet
        : AppSpacing.screenPaddingMobile;
    // `space-y-4 md:space-y-6`.
    final gap = isTablet ? 24.0 : 16.0;

    void back() {
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(RoutePaths.dashboard);
      }
    }

    Future<void> logout() async {
      final confirmed = await showAppConfirmDialog(
        context: context,
        title: 'Deseja sair?',
        description:
            'Você precisará fazer login novamente para acessar o aplicativo.',
        confirmLabel: 'Sair',
        confirmColor: colors.destructive,
      );
      // Encerra a sessão; o roteador leva ao Login.
      if (confirmed) await ref.read(authControllerProvider.notifier).logout();
    }

    final muted = colors.mutedForeground;
    final sections = <Widget>[
      SettingsGroup(
        title: 'Conta',
        items: [
          SettingsTile(
            icon: 'lock',
            color: colors.primary,
            label: 'Alterar senha',
          ),
        ],
      ),
      SettingsGroup(
        title: 'Preferências',
        items: [
          SettingsTile(
            icon: 'bell',
            color: colors.success,
            label: 'Notificações',
            // Fixo ligado no protótipo (switch sem `onCheckedChange`).
            trailing: const AppSwitch(
              key: ValueKey('switch-notificacoes'),
              value: true,
              onChanged: null,
              semanticLabel: 'Notificações',
            ),
          ),
          SettingsTile(
            icon: 'moon',
            color: colors.accent,
            label: 'Tema escuro',
            trailing: AppSwitch(
              key: const ValueKey('switch-tema-escuro'),
              value: isDark,
              onChanged: (dark) =>
                  ref.read(themeModeProvider.notifier).toggleDark(dark),
              semanticLabel: 'Tema escuro',
            ),
          ),
          SettingsTile(
            icon: 'globe',
            color: colors.warning,
            label: 'Idioma',
            value: 'Português',
          ),
        ],
      ),
      SettingsGroup(
        title: 'Suporte',
        items: [
          SettingsTile(
            icon: 'circle-help',
            color: colors.primary,
            label: 'Ajuda / FAQ',
          ),
        ],
      ),
      // Card "Sair" (`p-4`, `hover:shadow-md`).
      AppCard(
        key: const ValueKey('sair'),
        padding: const EdgeInsets.all(16),
        onTap: logout,
        semanticLabel: 'Sair',
        child: Row(
          children: [
            TintedIconCircle(
              icon: 'log-out',
              color: colors.destructive,
              size: 40,
              iconSize: 20,
            ),
            const SizedBox(width: 12),
            Text(
              'Sair',
              style: AppTypography.inter(
                size: 16,
                lineHeight: 24,
                weight: FontWeight.w500,
                color: colors.destructive,
              ),
            ),
          ],
        ),
      ),
      // Versão (`text-center pt-4`).
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(
          children: [
            Text(
              'CareSync v1.0.0',
              textAlign: TextAlign.center,
              style: AppTypography.inter(
                size: 14,
                lineHeight: 20,
                color: muted,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '© 2025 CareSync. Todos os direitos reservados.',
              textAlign: TextAlign.center,
              style: AppTypography.inter(
                size: 12,
                lineHeight: 16,
                color: muted,
              ),
            ),
          ],
        ),
      ),
    ];

    return SubScreenLayout(
      statusBarColor: colors.primary,
      header: ColoredBackHeader(
        color: colors.primary,
        title: 'Configurações',
        onBack: back,
        // `pb-6` + o `mb-4` da linha do título.
        bottomPadding: 24 + 16,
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
