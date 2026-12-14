import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/storage/active_care_recipient_store.dart';
import 'package:caresync/features/alimentacao/data/alimentacao_repository.dart';
import 'package:caresync/features/alimentacao/state/alimentacao_providers.dart';
import 'package:caresync/features/consultas/data/consulta_repository.dart';
import 'package:caresync/features/consultas/state/consultas_providers.dart';
import 'package:caresync/features/dashboard/data/dashboard_repository.dart';
import 'package:caresync/features/dashboard/state/dashboard_providers.dart';
import 'package:caresync/features/indicadores/data/indicadores_repository.dart';
import 'package:caresync/features/indicadores/state/indicadores_providers.dart';
import 'package:caresync/features/medicacoes/data/medicacao_repository.dart';
import 'package:caresync/features/medicacoes/state/medicacoes_providers.dart';
import 'package:caresync/features/auth/domain/auth_state.dart';
import 'package:caresync/features/auth/state/auth_providers.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';
import 'package:caresync/features/relatorios/data/reports_repository.dart';
import 'package:caresync/features/relatorios/state/relatorios_providers.dart';

import 'fake_alimentacao_repository.dart';
import 'fake_consulta_repository.dart';
import 'fake_dashboard_repository.dart';
import 'fake_indicadores_repository.dart';
import 'fake_medicacao_repository.dart';
import 'fake_paciente_repository.dart';
import 'fake_reports_repository.dart';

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
]) => signedInWith(user: user, pacientes: pacientes, store: store);

/// Como [signedIn], com repositórios escolhidos pelo teste.
List<dynamic> signedInWith({
  CurrentUser user = testUser,
  FakePacienteRepository? pacientes,
  ConsultaRepository? consultas,
  MedicacaoRepository? medicacoes,
  IndicadoresRepository? indicadores,
  AlimentacaoRepository? alimentacao,
  DashboardRepository? dashboard,
  ReportsRepository? reports,
  ActiveCareRecipientStore? store,
}) => [
  authControllerProvider.overrideWith(
    () => FixedAuthController(Authenticated(user)),
  ),
  ...demoPacientes(
    repository: pacientes,
    consultas: consultas,
    medicacoes: medicacoes,
    indicadores: indicadores,
    alimentacao: alimentacao,
    dashboard: dashboard,
    reports: reports,
    store: store,
  ),
];

/// Sem API: as pessoas cuidadas de cada conta são a Maria e o José
/// ([FakePacienteRepository.demo], um armazenamento novo por conta, como o
/// backend), ou [repository]; as consultas delas são as de demonstração
/// ([FakeConsultaRepository.demo], com "hoje" = `currentDateProvider`), ou
/// [consultas]; os medicamentos são os de demonstração
/// ([FakeMedicacaoRepository.demo]), ou [medicacoes]; os indicadores são os
/// de demonstração ([FakeIndicadoresRepository.demo]), ou [indicadores]; a
/// alimentação é a de demonstração ([FakeAlimentacaoRepository.demo]), ou
/// [alimentacao]; o resumo do Início é o de demonstração
/// ([FakeDashboardRepository.demo]), ou [dashboard]; os relatórios são os
/// de demonstração ([FakeReportsRepository.demo]), ou [reports]; a pessoa
/// ativa fica numa preferência em memória
/// ([store]).
List<dynamic> demoPacientes({
  FakePacienteRepository? repository,
  ConsultaRepository? consultas,
  MedicacaoRepository? medicacoes,
  IndicadoresRepository? indicadores,
  AlimentacaoRepository? alimentacao,
  DashboardRepository? dashboard,
  ReportsRepository? reports,
  ActiveCareRecipientStore? store,
}) => [
  if (reports != null)
    reportsRepositoryProvider.overrideWithValue(reports)
  else
    reportsRepositoryProvider.overrideWith((ref) {
      ref.watch(sessionAccountIdProvider);
      return FakeReportsRepository.demo();
    }),
  if (dashboard != null)
    dashboardRepositoryProvider.overrideWithValue(dashboard)
  else
    dashboardRepositoryProvider.overrideWith((ref) {
      ref.watch(sessionAccountIdProvider);
      return FakeDashboardRepository.demo();
    }),
  if (alimentacao != null)
    alimentacaoRepositoryProvider.overrideWithValue(alimentacao)
  else
    alimentacaoRepositoryProvider.overrideWith((ref) {
      ref.watch(sessionAccountIdProvider);
      return FakeAlimentacaoRepository.demo(
        today: ref.watch(currentDateProvider),
      );
    }),
  if (indicadores != null)
    indicadoresRepositoryProvider.overrideWithValue(indicadores)
  else
    indicadoresRepositoryProvider.overrideWith((ref) {
      ref.watch(sessionAccountIdProvider);
      return FakeIndicadoresRepository.demo(
        today: ref.watch(currentDateProvider),
      );
    }),
  if (medicacoes != null)
    medicacaoRepositoryProvider.overrideWithValue(medicacoes)
  else
    medicacaoRepositoryProvider.overrideWith((ref) {
      ref.watch(sessionAccountIdProvider);
      final today = ref.watch(currentDateProvider);
      return FakeMedicacaoRepository.demo(today: () => today);
    }),
  if (consultas != null)
    consultaRepositoryProvider.overrideWithValue(consultas)
  else
    consultaRepositoryProvider.overrideWith((ref) {
      ref.watch(sessionAccountIdProvider);
      final today = ref.watch(currentDateProvider);
      return FakeConsultaRepository.demo(today: () => today);
    }),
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
