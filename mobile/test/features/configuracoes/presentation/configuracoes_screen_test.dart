import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/notifications/local_notification_gateway.dart';
import 'package:caresync/core/router/app_router.dart';
import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/theme/app_colors.dart';
import 'package:caresync/core/theme/app_theme.dart';
import 'package:caresync/core/theme/theme_mode_provider.dart';
import 'package:caresync/core/widgets/app_switch.dart';
import 'package:caresync/core/widgets/bottom_nav_shell.dart';
import 'package:caresync/features/auth/presentation/login_screen.dart';
import 'package:caresync/features/configuracoes/presentation/configuracoes_screen.dart';
import 'package:caresync/features/dashboard/presentation/dashboard_screen.dart';
import 'package:caresync/features/dashboard/state/dashboard_providers.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';
import 'package:caresync/main.dart';

import '../../../helpers/fake_notification_gateway.dart';

import '../../../helpers/fake_session.dart';

final _today = DateTime(2026, 11, 30);

/// App real no Início, com Configurações aberta pela engrenagem do header.
Future<ProviderContainer> _openSettings(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  ThemeMode themeMode = ThemeMode.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...signedIn(),
        localNotificationGatewayProvider.overrideWithValue(
          FakeNotificationGateway(),
        ),
        currentDateProvider.overrideWithValue(_today),
        todayProvider.overrideWithValue(_today),
      ],
      child: const CareSyncApp(),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(CareSyncApp)),
  );
  container.read(themeModeProvider.notifier).setThemeMode(themeMode);
  container.read(appRouterProvider).go(RoutePaths.dashboard);
  await tester.pumpAndSettle();

  await tester.tap(find.bySemanticsLabel('Configurações'));
  await tester.pumpAndSettle();
  expect(find.byType(ConfiguracoesScreen), findsOneWidget);
  return container;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

AppSwitch _switch(WidgetTester tester, String key) =>
    tester.widget<AppSwitch>(find.byKey(ValueKey(key)));

Brightness _brightness(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(ConfiguracoesScreen))).brightness;

void main() {
  testWidgets('Mostra header, grupos, itens, Sair e versão do protótipo', (
    tester,
  ) async {
    await _openSettings(tester);

    for (final text in [
      'Configurações',
      'CONTA',
      'Alterar senha',
      'PREFERÊNCIAS',
      'Notificações',
      'Tema escuro',
      'Idioma',
      'Português',
      'SUPORTE',
      'Ajuda / FAQ',
      'Sair',
      'CareSync v1.0.0',
      '© 2025 CareSync. Todos os direitos reservados.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(
      tester.widget<AppBottomNav>(find.byType(AppBottomNav)).currentIndex,
      -1,
    );
  });

  testWidgets('Engrenagem do header abre Configurações; voltar ao Início', (
    tester,
  ) async {
    await _openSettings(tester);
    await _tap(tester, find.bySemanticsLabel('Voltar'));
    expect(find.byType(DashboardScreen), findsOneWidget);
    expect(find.byType(ConfiguracoesScreen), findsNothing);
  });

  testWidgets('Notificações: fixo ligado, como no protótipo', (tester) async {
    await _openSettings(tester);

    expect(_switch(tester, 'switch-notificacoes').value, isTrue);
    await _tap(tester, find.byKey(const ValueKey('switch-notificacoes')));
    expect(_switch(tester, 'switch-notificacoes').value, isTrue);
    // Tocar na linha também não muda.
    await _tap(tester, find.text('Notificações'));
    expect(_switch(tester, 'switch-notificacoes').value, isTrue);
  });

  testWidgets('Tema escuro: liga e desliga o tema do app inteiro na hora', (
    tester,
  ) async {
    final container = await _openSettings(tester);
    final dark = AppTheme.dark.extension<CareSyncColors>()!;
    final light = AppTheme.light.extension<CareSyncColors>()!;

    expect(_brightness(tester), Brightness.light);
    expect(_switch(tester, 'switch-tema-escuro').value, isFalse);

    await _tap(tester, find.byKey(const ValueKey('switch-tema-escuro')));
    expect(container.read(themeModeProvider), ThemeMode.dark);
    expect(_brightness(tester), Brightness.dark);
    expect(_switch(tester, 'switch-tema-escuro').value, isTrue);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold).last).backgroundColor,
      dark.background,
    );

    // O resto do app também fica escuro.
    await _tap(tester, find.bySemanticsLabel('Voltar'));
    expect(
      Theme.of(tester.element(find.byType(DashboardScreen))).brightness,
      Brightness.dark,
    );

    await _tap(tester, find.bySemanticsLabel('Configurações'));
    await _tap(tester, find.byKey(const ValueKey('switch-tema-escuro')));
    expect(container.read(themeModeProvider), ThemeMode.light);
    expect(_brightness(tester), Brightness.light);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold).last).backgroundColor,
      light.background,
    );
  });

  testWidgets('Tema segue o sistema até o usuário escolher', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await _openSettings(tester, themeMode: ThemeMode.system);
    expect(_switch(tester, 'switch-tema-escuro').value, isTrue);

    await _tap(tester, find.byKey(const ValueKey('switch-tema-escuro')));
    expect(_brightness(tester), Brightness.light);
  });

  testWidgets('Itens sem ação no protótipo não navegam nem quebram', (
    tester,
  ) async {
    await _openSettings(tester);
    for (final label in ['Alterar senha', 'Idioma', 'Ajuda / FAQ']) {
      await _tap(tester, find.text(label));
      expect(find.byType(ConfiguracoesScreen), findsOneWidget, reason: label);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Sair: Cancelar fica; Sair volta ao Login', (tester) async {
    await _openSettings(tester);

    await _tap(tester, find.byKey(const ValueKey('sair')));
    expect(find.text('Deseja sair?'), findsOneWidget);
    expect(
      find.text(
        'Você precisará fazer login novamente para acessar o aplicativo.',
      ),
      findsOneWidget,
    );
    await _tap(tester, find.text('Cancelar'));
    expect(find.text('Deseja sair?'), findsNothing);
    expect(find.byType(ConfiguracoesScreen), findsOneWidget);

    await _tap(tester, find.byKey(const ValueKey('sair')));
    await _tap(
      tester,
      find.descendant(
        of: find
            .ancestor(
              of: find.text('Deseja sair?'),
              matching: find.byType(Material),
            )
            .first,
        matching: find.text('Sair'),
      ),
    );
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(ConfiguracoesScreen), findsNothing);
  });

  testWidgets('Mudar configurações não altera a pessoa cuidada ativa', (
    tester,
  ) async {
    final container = await _openSettings(tester);
    await _tap(tester, find.bySemanticsLabel('Voltar'));

    container
        .read(pacienteAtivoIdProvider.notifier)
        .select(PacientesMock.joseId);
    await tester.pumpAndSettle();
    expect(find.text('José Pereira Lima'), findsOneWidget);

    await _tap(tester, find.bySemanticsLabel('Configurações'));
    await _tap(tester, find.byKey(const ValueKey('switch-tema-escuro')));
    await _tap(tester, find.byKey(const ValueKey('switch-notificacoes')));
    await _tap(tester, find.text('Idioma'));
    await _tap(tester, find.bySemanticsLabel('Voltar'));

    expect(container.read(pacienteAtivoIdProvider), PacientesMock.joseId);
    expect(find.text('José Pereira Lima'), findsOneWidget);
    expect(find.text('Cálcio + Vitamina D'), findsOneWidget);
  });

  for (final (name, mode) in [
    ('claro', ThemeMode.light),
    ('escuro', ThemeMode.dark),
  ]) {
    testWidgets('Tela pequena, tema $name: sem overflow e com rolagem', (
      tester,
    ) async {
      await _openSettings(tester, size: const Size(320, 568), themeMode: mode);
      final colors = (mode == ThemeMode.dark ? AppTheme.dark : AppTheme.light)
          .extension<CareSyncColors>()!;
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold).last).backgroundColor,
        colors.background,
      );
      await tester.scrollUntilVisible(
        find.text('CareSync v1.0.0'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('CareSync v1.0.0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
