import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/router/app_router.dart';
import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/features/auth/domain/auth_state.dart';
import 'package:caresync/features/auth/state/auth_providers.dart';
import 'package:caresync/features/consultas/domain/consulta.dart';
import 'package:caresync/features/consultas/state/consultas_providers.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_session.dart';

const _ana = CurrentUser(
  id: 'conta-ana',
  name: 'Ana Lima',
  email: 'ana@example.com',
  tipo: TipoUsuario.responsavel,
);
const _bruno = CurrentUser(
  id: 'conta-bruno',
  name: 'Bruno Costa',
  email: 'bruno@example.com',
  tipo: TipoUsuario.profissional,
);

ProviderContainer _container(FakeAuthRepository repository) {
  final container = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(repository),
      ...demoPacientes(),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Consultas da aba "Próximas" da pessoa ativa.
Future<List<Consulta>> _proximas(ProviderContainer c) {
  final provider = consultasProvider(ConsultasAba.proximas);
  final sub = c.listen(provider, (_, _) {});
  return c.read(provider.future).whenComplete(sub.close);
}

/// Espera a restauração da sessão (feita logo após criar o controlador).
Future<AuthState> _restored(ProviderContainer c) async {
  c.read(authControllerProvider);
  await pumpEventQueue();
  return c.read(authControllerProvider);
}

void main() {
  group('Restaurar sessão ao abrir', () {
    test('começa restaurando; sem sessão salva fica sem login', () async {
      final c = _container(FakeAuthRepository());
      expect(c.read(authControllerProvider), isA<AuthRestoring>());
      expect(await _restored(c), isA<Unauthenticated>());
      expect(c.read(currentUserProvider).id, isEmpty);
    });

    test('sessão salva válida: entra com a conta', () async {
      final c = _container(FakeAuthRepository(restored: _ana));
      final state = await _restored(c);
      expect((state as Authenticated).user.email, 'ana@example.com');
      expect(c.read(currentUserProvider).name, 'Ana Lima');
      expect(c.read(sessionAccountIdProvider), 'conta-ana');
    });

    test(
      'sem rede ao abrir: fica sem login (tokens mantidos pelo repositório)',
      () async {
        final repo = FakeAuthRepository()
          ..onRestore = () async => throw const NetworkException();
        expect(await _restored(_container(repo)), isA<Unauthenticated>());
      },
    );

    test(
      'falha inesperada (ex.: armazenamento seguro) não trava na Splash',
      () async {
        final repo = FakeAuthRepository()
          ..onRestore = () async => throw StateError('keystore');
        expect(await _restored(_container(repo)), isA<Unauthenticated>());
      },
    );
  });

  group('Login, logout e sessão expirada', () {
    test('login cria a sessão com a conta da API', () async {
      final repo = FakeAuthRepository(user: _ana);
      final c = _container(repo);
      await _restored(c);

      await c
          .read(authControllerProvider.notifier)
          .login(email: 'ana@example.com', password: 'segredo');

      expect(c.read(currentUserProvider).id, 'conta-ana');
      expect(repo.logins.single, (
        email: 'ana@example.com',
        password: 'segredo',
      ));
    });

    test('login com erro não cria sessão e repassa o erro', () async {
      final repo = FakeAuthRepository()
        ..onLogin = () async =>
            throw const UnauthorizedException('E-mail ou senha inválidos.');
      final c = _container(repo);
      await _restored(c);
      await expectLater(
        c
            .read(authControllerProvider.notifier)
            .login(email: 'a@b.com', password: 'x'),
        throwsA(isA<UnauthorizedException>()),
      );
      expect(c.read(authControllerProvider), isA<Unauthenticated>());
    });

    test('40 logout limpa a conta, mesmo se a API falhar', () async {
      final repo = FakeAuthRepository(restored: _ana);
      final c = _container(repo);
      await _restored(c);

      await c.read(authControllerProvider.notifier).logout();

      expect(repo.logouts, 1);
      expect(c.read(authControllerProvider), isA<Unauthenticated>());
      expect(c.read(currentUserProvider).id, isEmpty);
      expect(c.read(sessionAccountIdProvider), isNull);
    });

    test('sessão expirada (refresh recusado) volta para sem login', () async {
      final c = _container(FakeAuthRepository(restored: _ana));
      await _restored(c);
      c.read(authControllerProvider.notifier).sessionExpired();
      expect(c.read(authControllerProvider), isA<Unauthenticated>());
    });
  });

  group('Isolamento entre contas', () {
    test('42-43 a conta B não vê a conta nem os dados da conta A', () async {
      final repo = FakeAuthRepository(user: _ana);
      final c = _container(repo);
      await _restored(c);
      final auth = c.read(authControllerProvider.notifier);

      // Conta A: escolhe o José e cadastra uma consulta para ele.
      await auth.login(email: 'ana@example.com', password: 'x');
      expect((await c.read(pacientesProvider.future)).map((p) => p.id), [
        PacientesMock.mariaId,
        PacientesMock.joseId,
      ]);
      c.read(pacienteAtivoIdProvider.notifier).select(PacientesMock.joseId);
      await c
          .read(consultasActionsProvider)
          .create(
            ConsultaDraft(
              doctor: 'Dr. da Ana',
              specialty: 'Clínica',
              date: DateTime(2026, 12, 20),
              time: '10:00',
              location: '',
              notes: '',
            ),
          );
      expect((await _proximas(c)).map((x) => x.doctor), contains('Dr. da Ana'));

      // Sai e entra a conta B.
      await auth.logout();
      repo.user = _bruno;
      await auth.login(email: 'bruno@example.com', password: 'y');
      // Até a lista da conta B chegar, nada da conta A aparece.
      expect(c.read(pacienteAtivoIdProvider), isNull);
      await c.read(pacientesProvider.future);

      expect(c.read(currentUserProvider).name, 'Bruno Costa');
      // A pessoa ativa volta à inicial (não herda a escolha da Ana).
      expect(c.read(pacienteAtivoIdProvider), PacientesMock.mariaId);
      c.read(pacienteAtivoIdProvider.notifier).select(PacientesMock.joseId);
      final consultas = await _proximas(c);
      expect(consultas.map((x) => x.doctor), isNot(contains('Dr. da Ana')));
    });
  });

  group('Guards do roteador', () {
    const privateRoutes = [
      RoutePaths.dashboard,
      RoutePaths.consultas,
      RoutePaths.indicadores,
      RoutePaths.relatorios,
      RoutePaths.medicacoes,
      RoutePaths.alimentacao,
      RoutePaths.perfil,
      RoutePaths.configuracoes,
    ];
    const publicRoutes = [
      RoutePaths.splash,
      RoutePaths.onboarding,
      RoutePaths.login,
      RoutePaths.signup,
    ];

    test('34 restaurando: só a Splash', () {
      for (final route in [...privateRoutes, ...publicRoutes]) {
        expect(
          authRedirect(const AuthRestoring(), route),
          route == RoutePaths.splash ? isNull : RoutePaths.splash,
          reason: route,
        );
      }
    });

    test('35 sem login: rotas privadas levam ao Login', () {
      for (final route in privateRoutes) {
        expect(authRedirect(const Unauthenticated(), route), RoutePaths.login);
      }
      for (final route in publicRoutes) {
        expect(authRedirect(const Unauthenticated(), route), isNull);
      }
    });

    test('36 com login: telas públicas levam ao Início; privadas ficam', () {
      const state = Authenticated(_ana);
      for (final route in publicRoutes) {
        expect(authRedirect(state, route), RoutePaths.dashboard, reason: route);
      }
      for (final route in privateRoutes) {
        expect(authRedirect(state, route), isNull, reason: route);
      }
    });
  });

  test('a restauração demorada mantém o estado em "restaurando"', () async {
    final gate = Completer<CurrentUser?>();
    final repo = FakeAuthRepository()..onRestore = () => gate.future;
    final c = _container(repo);
    c.read(authControllerProvider);
    await pumpEventQueue();
    expect(c.read(authControllerProvider), isA<AuthRestoring>());
    gate.complete(_ana);
    await pumpEventQueue();
    expect(c.read(authControllerProvider), isA<Authenticated>());
  });
}
