import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/features/auth/domain/auth_state.dart';
import 'package:caresync/features/auth/state/auth_providers.dart';

/// Conta usada nos testes das telas (os dados de demonstração do app).
const testUser = CurrentUser(
  id: 'usuario-1',
  name: 'Gustavo Werneck',
  email: 'gustavo.werneck@exemplo.com',
  tipo: TipoUsuario.familiar,
  notificationCount: 3,
);

/// Sessão fixa, sem API nem armazenamento seguro: `logout` só encerra a
/// sessão local.
class FixedAuthController extends AuthController {
  FixedAuthController(this._initial);

  final AuthState _initial;

  @override
  AuthState build() => _initial;

  @override
  Future<void> logout() async => state = const Unauthenticated();
}

/// Override de sessão logada com [testUser] (ou [user]).
dynamic signedIn([CurrentUser user = testUser]) => authControllerProvider
    .overrideWith(() => FixedAuthController(Authenticated(user)));

/// Override de sessão sem login (restauração já concluída).
final signedOut = authControllerProvider.overrideWith(
  () => FixedAuthController(const Unauthenticated()),
);
