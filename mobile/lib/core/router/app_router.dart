import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/alimentacao/presentation/alimentacao_screen.dart';
import '../../features/auth/domain/auth_state.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/onboarding_screen.dart';
import '../../features/auth/presentation/signup_screen.dart';
import '../../features/auth/presentation/splash_screen.dart';
import '../../features/auth/state/auth_providers.dart';
import '../../features/configuracoes/presentation/configuracoes_screen.dart';
import '../../features/consultas/presentation/consultas_screen.dart';
import '../../features/dashboard/presentation/dashboard_screen.dart';
import '../../features/indicadores/presentation/indicadores_screen.dart';
import '../../features/medicacoes/presentation/medicacoes_screen.dart';
import '../../features/perfil/presentation/perfil_screen.dart';
import '../../features/relatorios/presentation/relatorios_screen.dart';
import '../widgets/bottom_nav_shell.dart';
import 'route_paths.dart';

/// Configuração central de navegação do CareSync via `go_router`
/// (PROJECT_SPEC.md, seção 3 — mapa de navegação, e seção 10).
///
/// - Telas iniciais/autenticação (`splash`, `onboarding`, `login`, `signup`)
///   ficam fora da casca de navegação.
/// - As 4 abas do BottomNav (`dashboard`, `consultas`, `indicadores`,
///   `relatorios`) usam `StatefulShellRoute.indexedStack`, preservando o
///   estado de cada aba.
/// - As telas secundárias (`medicacoes`, `alimentacao`, `perfil`,
///   `configuracoes`) são navegadas como rotas "push", fora do shell —
///   incluindo `configuracoes`, que no protótipo original não tinha ponto de
///   entrada na UI (problema #1 da seção 9 do PROJECT_SPEC.md) e aqui é
///   aberta pela engrenagem do header padrão.
/// - O Chat do protótipo foi removido do escopo (PROJECT_SPEC.md, seção 13)
///   e não tem rota.
/// - Guardas de sessão ([authRedirect]): o roteador reage ao estado da
///   sessão (login, logout, sessão expirada) sem navegação manual.
final appRouterProvider = Provider<GoRouter>((ref) {
  // O roteador não é recriado quando a sessão muda: só reavalia os guards.
  final session = ValueNotifier<AuthState>(ref.read(authControllerProvider));
  ref.listen(authControllerProvider, (_, next) => session.value = next);
  ref.onDispose(session.dispose);

  return GoRouter(
    initialLocation: RoutePaths.splash,
    refreshListenable: session,
    redirect: (context, state) =>
        authRedirect(session.value, state.matchedLocation),
    routes: [
      GoRoute(
        path: RoutePaths.splash,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: RoutePaths.onboarding,
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: RoutePaths.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: RoutePaths.signup,
        builder: (context, state) => const SignupScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            BottomNavShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.dashboard,
                builder: (context, state) => const DashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.consultas,
                builder: (context, state) => const ConsultasScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.indicadores,
                builder: (context, state) => const IndicadoresScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.relatorios,
                builder: (context, state) => const RelatoriosScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: RoutePaths.medicacoes,
        builder: (context, state) => const MedicacoesScreen(),
      ),
      GoRoute(
        path: RoutePaths.alimentacao,
        builder: (context, state) => const AlimentacaoScreen(),
      ),
      GoRoute(
        path: RoutePaths.perfil,
        builder: (context, state) => const PerfilScreen(),
      ),
      GoRoute(
        path: RoutePaths.configuracoes,
        builder: (context, state) => const ConfiguracoesScreen(),
      ),
    ],
  );
});

/// Telas abertas sem sessão.
const _publicRoutes = {
  RoutePaths.splash,
  RoutePaths.onboarding,
  RoutePaths.login,
  RoutePaths.signup,
};

/// Para onde ir em [location] dado o estado da sessão (`null` = fica):
/// - restaurando a sessão: só a Splash (nada de Login/Início piscando);
/// - com sessão: telas públicas levam ao Início;
/// - sem sessão: telas privadas levam ao Login.
@visibleForTesting
String? authRedirect(AuthState auth, String location) {
  final isPublic = _publicRoutes.contains(location);
  return switch (auth) {
    AuthRestoring() => location == RoutePaths.splash ? null : RoutePaths.splash,
    Authenticated() => isPublic ? RoutePaths.dashboard : null,
    Unauthenticated() => isPublic ? null : RoutePaths.login,
  };
}
