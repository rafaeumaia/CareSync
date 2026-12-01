import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/router/app_router.dart';
import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/theme/app_theme.dart';
import 'package:caresync/core/widgets/app_button.dart';
import 'package:caresync/features/auth/domain/auth_state.dart';
import 'package:caresync/features/auth/presentation/login_screen.dart';
import 'package:caresync/features/auth/state/auth_providers.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_session.dart';

/// Telas simplificadas, com os guards reais de sessão ([authRedirect]).
GoRouter _buildRouter(ProviderContainer container) {
  final session = ValueNotifier<AuthState>(
    container.read(authControllerProvider),
  );
  container.listen(authControllerProvider, (_, next) => session.value = next);
  return GoRouter(
    initialLocation: RoutePaths.login,
    refreshListenable: session,
    redirect: (context, state) =>
        authRedirect(session.value, state.matchedLocation),
    routes: [
      GoRoute(
        path: RoutePaths.splash,
        builder: (context, state) => const Scaffold(body: Text('Splash stub')),
      ),
      GoRoute(
        path: RoutePaths.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: RoutePaths.dashboard,
        builder: (context, state) =>
            const Scaffold(body: Text('Dashboard stub')),
      ),
      GoRoute(
        path: RoutePaths.signup,
        builder: (context, state) => const Scaffold(body: Text('Signup stub')),
      ),
    ],
  );
}

Future<FakeAuthRepository> _pumpLogin(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  ThemeData? theme,
  FakeAuthRepository? repository,
}) async {
  final repo = repository ?? FakeAuthRepository();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [authRepositoryProvider.overrideWithValue(repo)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: theme ?? AppTheme.light,
        routerConfig: _buildRouter(container),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

Finder _field(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(Column)).first,
  matching: find.byType(TextField),
);

void main() {
  testWidgets('Mostra os textos, labels e placeholders do protótipo', (
    tester,
  ) async {
    await _pumpLogin(tester);

    for (final text in [
      'CareSync',
      'Cuidar com organização é cuidar melhor.',
      'E-mail',
      'Senha',
      'seu@email.com',
      '••••••••',
      'Esqueci minha senha',
      'Entrar',
      'Não tem uma conta? ',
      'Criar conta',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('Campos aceitam texto e a senha fica oculta', (tester) async {
    await _pumpLogin(tester);

    await tester.enterText(_field('E-mail'), 'ana@exemplo.com');
    await tester.enterText(_field('Senha'), 'segredo');
    await tester.pump();

    expect(find.text('ana@exemplo.com'), findsOneWidget);
    final password = tester.widget<TextField>(_field('Senha'));
    expect(password.obscureText, isTrue);
    expect(password.controller!.text, 'segredo');
    expect(
      tester.widget<TextField>(_field('E-mail')).keyboardType,
      TextInputType.emailAddress,
    );
  });

  testWidgets('Foco não herda a borda interna do inputDecorationTheme', (
    tester,
  ) async {
    await _pumpLogin(tester);

    await tester.tap(_field('E-mail'));
    await tester.pump();

    final decoration = tester
        .widget<InputDecorator>(
          find.descendant(
            of: _field('E-mail'),
            matching: find.byType(InputDecorator),
          ),
        )
        .decoration;
    expect(decoration.focusedBorder, InputBorder.none);
    expect(decoration.enabledBorder, InputBorder.none);
    expect(decoration.filled, isFalse);
  });

  testWidgets('Entrar com e-mail válido e senha vai para o Dashboard', (
    tester,
  ) async {
    await _pumpLogin(tester);

    await tester.enterText(_field('E-mail'), 'qualquer@coisa.com');
    await tester.enterText(_field('Senha'), 'x');
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();

    expect(find.text('Dashboard stub'), findsOneWidget);
  });

  testWidgets('Enviar pelo teclado (senha) também entra', (tester) async {
    await _pumpLogin(tester);

    await tester.enterText(_field('E-mail'), 'a@b');
    await tester.enterText(_field('Senha'), '123');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.text('Dashboard stub'), findsOneWidget);
  });

  testWidgets('Campos vazios ou e-mail inválido bloqueiam o envio (required)', (
    tester,
  ) async {
    await _pumpLogin(tester);

    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(
      tester.widget<TextField>(_field('E-mail')).focusNode!.hasFocus,
      isTrue,
    );

    await tester.enterText(_field('E-mail'), 'sem-arroba');
    await tester.enterText(_field('Senha'), '123');
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);

    await tester.enterText(_field('E-mail'), 'ok@exemplo.com');
    await tester.enterText(_field('Senha'), '');
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(
      tester.widget<TextField>(_field('Senha')).focusNode!.hasFocus,
      isTrue,
    );
  });

  testWidgets('"Esqueci minha senha" não navega (sem ação no protótipo)', (
    tester,
  ) async {
    await _pumpLogin(tester);

    await tester.tap(find.text('Esqueci minha senha'));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('"Criar conta" vai para o Signup', (tester) async {
    await _pumpLogin(tester);

    await tester.tap(find.text('Criar conta'));
    await tester.pumpAndSettle();

    expect(find.text('Signup stub'), findsOneWidget);
  });

  testWidgets('Tela pequena e teclado aberto: sem overflow', (tester) async {
    await _pumpLogin(tester, size: const Size(320, 568));
    expect(tester.takeException(), isNull);

    // Simula o teclado ocupando ~300px da tela.
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('Validação de e-mail segue a regra do HTML', () {
    expect(isValidHtmlEmail('a@b'), isTrue);
    expect(isValidHtmlEmail(' ana@exemplo.com '), isTrue);
    expect(isValidHtmlEmail(''), isFalse);
    expect(isValidHtmlEmail('ana'), isFalse);
    expect(isValidHtmlEmail('ana@'), isFalse);
    expect(isValidHtmlEmail('a b@c.com'), isFalse);
  });

  group('Autenticação real', () {
    Future<void> fillAndSubmit(WidgetTester tester) async {
      await tester.enterText(_field('E-mail'), 'ana@exemplo.com');
      await tester.enterText(_field('Senha'), 'Cuidado!Seguro2026');
      await tester.tap(find.text('Entrar'));
      await tester.pump();
    }

    testWidgets('44/11 mostra carregamento e ignora toques repetidos', (
      tester,
    ) async {
      final gate = Completer<CurrentUser>();
      final repo = FakeAuthRepository()..onLogin = () => gate.future;
      await _pumpLogin(tester, repository: repo);

      await fillAndSubmit(tester);
      expect(find.text('Entrando...'), findsOneWidget);
      expect(tester.widget<AppButton>(find.byType(AppButton)).loading, isTrue);
      // Toques e Enter durante o envio não repetem o login.
      await tester.tap(find.text('Entrando...'));
      await tester.showKeyboard(_field('Senha'));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(repo.logins, hasLength(1));
      expect(repo.logins.single.password, 'Cuidado!Seguro2026');

      gate.complete(testUser);
      await tester.pumpAndSettle();
      expect(find.text('Dashboard stub'), findsOneWidget);
    });

    testWidgets('45 credenciais inválidas: mensagem da API e campos mantidos', (
      tester,
    ) async {
      final repo = FakeAuthRepository()
        ..onLogin = () async =>
            throw const UnauthorizedException('E-mail ou senha inválidos.');
      await _pumpLogin(tester, repository: repo);

      await fillAndSubmit(tester);
      await tester.pumpAndSettle();

      expect(find.text('E-mail ou senha inválidos.'), findsOneWidget);
      expect(find.text('Entrar'), findsOneWidget);
      expect(find.text('Dashboard stub'), findsNothing);
      expect(
        tester.widget<TextField>(_field('E-mail')).controller!.text,
        'ana@exemplo.com',
      );

      // Nova tentativa limpa a mensagem e entra.
      repo.onLogin = null;
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(find.text('E-mail ou senha inválidos.'), findsNothing);
      expect(find.text('Dashboard stub'), findsOneWidget);
    });

    testWidgets('sem rede e erro inesperado: mensagens humanizadas', (
      tester,
    ) async {
      final repo = FakeAuthRepository()
        ..onLogin = () async => throw const NetworkException();
      await _pumpLogin(tester, repository: repo);
      await fillAndSubmit(tester);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Sem conexão com o servidor. Verifique a internet e tente novamente.',
        ),
        findsOneWidget,
      );

      repo.onLogin = () async => throw StateError('stack trace interno');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(find.text('Algo deu errado. Tente novamente.'), findsOneWidget);
      expect(find.textContaining('StateError'), findsNothing);
      expect(find.textContaining('stack'), findsNothing);
    });

    testWidgets('48-49 tema escuro em tela pequena com erro: sem overflow', (
      tester,
    ) async {
      final repo = FakeAuthRepository()
        ..onLogin = () async => throw const ThrottledException();
      await _pumpLogin(
        tester,
        repository: repo,
        size: const Size(320, 568),
        theme: AppTheme.dark,
      );
      await fillAndSubmit(tester);
      await tester.pumpAndSettle();
      expect(
        find.text('Muitas tentativas. Aguarde um pouco e tente novamente.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
