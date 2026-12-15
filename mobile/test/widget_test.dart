import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/main.dart';
import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/theme/app_scroll_behavior.dart';
import 'package:caresync/features/auth/presentation/login_screen.dart';
import 'package:caresync/features/auth/presentation/onboarding_screen.dart';
import 'package:caresync/features/consultas/presentation/consultas_screen.dart';
import 'package:caresync/features/dashboard/presentation/dashboard_screen.dart';

import 'package:caresync/features/auth/state/auth_providers.dart';

import 'helpers/fake_auth_repository.dart';
import 'helpers/fake_session.dart';

void main() {
  testWidgets('App inicia na Splash e aplica o tema do CareSync', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(overrides: [signedOut], child: const CareSyncApp()),
    );
    // A Splash tem uma animação de pulso infinita (`repeat`), então usamos
    // `pump` com uma duração limitada em vez de `pumpAndSettle`.
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('CareSync'), findsWidgets);

    final materialApp = tester.widget<MaterialApp>(
      find.byType(MaterialApp).first,
    );
    expect(materialApp.title, 'CareSync');
    // Rolagem do app inteiro sem o efeito de esticar nos limites.
    expect(materialApp.scrollBehavior, isA<AppScrollBehavior>());
  });

  testWidgets('Fluxo real do app: Splash -> Onboarding -> Login -> Início', (
    WidgetTester tester,
  ) async {
    // Sessão real (controlador do app) sobre uma API falsa: sem sessão
    // salva, o login entra com a conta de teste.
    final auth = FakeAuthRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          ...demoPacientes(),
        ],
        child: const CareSyncApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 2100));
    await tester.pumpAndSettle();

    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(find.text('Organize a rotina com facilidade'), findsOneWidget);

    await tester.tap(find.text('Próximo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Próximo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Começar'));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'ana@exemplo.com');
    await tester.enterText(fields.at(1), 'segredo');
    await tester.ensureVisible(find.text('Entrar'));
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();

    expect(find.byType(DashboardScreen), findsOneWidget);
    expect(find.text('Olá, Gustavo Werneck 👋'), findsOneWidget);
    expect(auth.logins.single.email, 'ana@exemplo.com');

    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();
    expect(find.byType(ConsultasScreen), findsOneWidget);
    expect(find.text('Próximas'), findsOneWidget);
  });

  testWidgets('RoutePaths.splash é a rota inicial esperada', (
    WidgetTester tester,
  ) async {
    expect(RoutePaths.splash, '/splash');
  });
}
