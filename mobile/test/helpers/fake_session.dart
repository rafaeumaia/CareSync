import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/storage/active_care_recipient_store.dart';
import 'package:caresync/features/auth/domain/auth_state.dart';
import 'package:caresync/features/auth/state/auth_providers.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import 'fake_paciente_repository.dart';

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

/// Overrides de sessão logada com [testUser] (ou [user]), com as pessoas
/// de demonstração ([demoPacientes]). Use com spread:
/// `overrides: [...signedIn()]`.
List<dynamic> signedIn([
  CurrentUser user = testUser,
  FakePacienteRepository? pacientes,
  ActiveCareRecipientStore? store,
]) => [
  authControllerProvider.overrideWith(
    () => FixedAuthController(Authenticated(user)),
  ),
  ...demoPacientes(repository: pacientes, store: store),
];

/// Sem API: as pessoas cuidadas de cada conta são a Maria e o José
/// ([FakePacienteRepository.demo], um armazenamento novo por conta, como o
/// backend), ou [repository]; a pessoa ativa fica numa preferência em
/// memória ([store]).
List<dynamic> demoPacientes({
  FakePacienteRepository? repository,
  ActiveCareRecipientStore? store,
}) => [
  if (repository != null)
    pacienteRepositoryProvider.overrideWithValue(repository)
  else
    pacienteRepositoryProvider.overrideWith((ref) {
      ref.watch(sessionAccountIdProvider);
      return FakePacienteRepository.demo();
    }),
  activeCareRecipientStoreProvider.overrideWithValue(
    store ?? InMemoryActiveCareRecipientStore(),
  ),
];

/// Override de sessão sem login (restauração já concluída).
final signedOut = authControllerProvider.overrideWith(
  () => FixedAuthController(const Unauthenticated()),
);
