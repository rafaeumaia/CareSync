import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/router/app_router.dart';
import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/features/auth/presentation/login_screen.dart';
import 'package:caresync/features/auth/presentation/onboarding_screen.dart';
import 'package:caresync/features/auth/presentation/splash_screen.dart';
import 'package:caresync/features/auth/state/auth_providers.dart';
import 'package:caresync/features/configuracoes/presentation/configuracoes_screen.dart';
import 'package:caresync/features/consultas/presentation/consultas_screen.dart';
import 'package:caresync/features/dashboard/presentation/dashboard_screen.dart';
import 'package:caresync/main.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_session.dart';

/// O app inteiro com a sessão real sobre uma API falsa.
Future<ProviderContainer> _pumpApp(
  WidgetTester tester,
  FakeAuthRepository repository,
) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(repository),
        ...demoPacientes(),
      ],
      child: const CareSyncApp(),
    ),
  );
  return ProviderScope.containerOf(tester.element(find.byType(CareSyncApp)));
}

void main() {
  testWidgets('34 abrir com sessão salva: só Splash e depois o Início', (
    tester,
  ) async {
    final gate = Completer<CurrentUser?>();
    final repo = FakeAuthRepository()..onRestore = () => gate.future;
    await _pumpApp(tester, repo);

    // Restaurando (mesmo depois dos 2s da Splash): nada de Login/Início.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(find.byType(LoginScreen), findsNothing);
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.byType(DashboardScreen), findsNothing);
    }

    gate.complete(testUser);
    await tester.pumpAndSettle();
    expect(find.byType(DashboardScreen), findsOneWidget);
    expect(find.text('Olá, Gustavo Werneck 👋'), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);
  });

  testWidgets('abrir sem sessão: Splash por 2s e depois o Onboarding', (
    tester,
  ) async {
    await _pumpApp(tester, FakeAuthRepository());
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.byType(SplashScreen), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingScreen), findsOneWidget);
  });

  testWidgets('35 sem login, rota privada leva ao Login', (tester) async {
    final c = await _pumpApp(tester, FakeAuthRepository());
    await tester.pump(const Duration(milliseconds: 2100));
    await tester.pumpAndSettle();

    for (final route in [
      RoutePaths.dashboard,
      RoutePaths.consultas,
      RoutePaths.configuracoes,
    ]) {
      c.read(appRouterProvider).go(route);
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget, reason: route);
    }
  });

  testWidgets('36 com login, Login e Cadastro levam ao Início', (tester) async {
    final c = await _pumpApp(tester, FakeAuthRepository(restored: testUser));
    await tester.pumpAndSettle();
    expect(find.byType(DashboardScreen), findsOneWidget);

    for (final route in [RoutePaths.login, RoutePaths.signup]) {
      c.read(appRouterProvider).go(route);
      await tester.pumpAndSettle();
      expect(find.byType(DashboardScreen), findsOneWidget, reason: route);
    }
  });

  testWidgets('37 Sair em Configurações encerra a sessão e vai ao Login', (
    tester,
  ) async {
    final repo = FakeAuthRepository(restored: testUser);
    final c = await _pumpApp(tester, repo);
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Configurações'));
    await tester.pumpAndSettle();
    expect(find.byType(ConfiguracoesScreen), findsOneWidget);
    final sair = find.byKey(const ValueKey('sair'));
    await tester.ensureVisible(sair);
    await tester.tap(sair);
    await tester.pumpAndSettle();
    expect(find.text('Deseja sair?'), findsOneWidget);
    await tester.tap(find.text('Sair').last); // botão de confirmação
    await tester.pumpAndSettle();

    expect(repo.logouts, 1);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(c.read(currentUserProvider).id, isEmpty);
    // Voltar ao Início sem login não é possível.
    c.read(appRouterProvider).go(RoutePaths.dashboard);
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('sessão expirada durante o uso leva ao Login', (tester) async {
    final c = await _pumpApp(tester, FakeAuthRepository(restored: testUser));
    await tester.pumpAndSettle();
    c.read(appRouterProvider).go(RoutePaths.consultas);
    await tester.pumpAndSettle();
    expect(find.byType(ConsultasScreen), findsOneWidget);

    c.read(authControllerProvider.notifier).sessionExpired();
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('46 login de verdade pela tela leva ao Início', (tester) async {
    final repo = FakeAuthRepository();
    final c = await _pumpApp(tester, repo);
    await tester.pump(const Duration(milliseconds: 2100));
    await tester.pumpAndSettle();
    c.read(appRouterProvider).go(RoutePaths.login);
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'gustavo.werneck@exemplo.com');
    await tester.enterText(fields.at(1), 'Cuidado!Seguro2026');
    await tester.ensureVisible(find.text('Entrar'));
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();

    expect(find.byType(DashboardScreen), findsOneWidget);
    expect(repo.logins.single.email, 'gustavo.werneck@exemplo.com');
  });
}
