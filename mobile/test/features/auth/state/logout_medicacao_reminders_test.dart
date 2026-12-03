import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_client.dart';
import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/notifications/local_notification_gateway.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/storage/token_storage.dart';
import 'package:caresync/features/auth/data/auth_api.dart';
import 'package:caresync/features/auth/data/auth_repository.dart';
import 'package:caresync/features/auth/domain/auth_state.dart';
import 'package:caresync/features/auth/state/auth_providers.dart';
import 'package:caresync/features/medicacoes/data/medicacao_repository.dart';
import 'package:caresync/features/medicacoes/domain/medicacao.dart';
import 'package:caresync/features/medicacoes/domain/medicacao_reminder.dart';
import 'package:caresync/features/medicacoes/state/medicacoes_providers.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_http.dart';
import '../../../helpers/fake_medicacao_repository.dart';
import '../../../helpers/fake_notification_gateway.dart';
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

/// Horários (= ids dos lembretes) da conta da Ana: Maria (Losartana,
/// Metformina 2x, Sinvastatina) e José (Cálcio; Paracetamol não tem
/// lembrete).
const _anaReminderIds = [11, 21, 22, 31, 1011];

/// Medicamentos da conta do Bruno: a Helena, com um semanal em dois dias.
FakeMedicacaoRepository _brunoMedicacoes() => FakeMedicacaoRepository(
  pessoas: const {'helena': 'Helena Costa'},
  medicacoes: const {
    'helena': [
      Medicacao(
        id: 900,
        name: 'Alendronato',
        dosage: '70mg',
        frequency: FrequenciaMedicacao.semanalmente,
        schedules: [
          HorarioMedicacao(id: 9001, weekday: 1, time: '07:00'),
          HorarioMedicacao(id: 9002, weekday: 4, time: '07:00'),
        ],
      ),
    ],
  },
);

/// Lembrete de outra feature, que o logout não pode tocar.
const _outraFeature = PendingNotification(id: 777, payload: 'consulta:1');

typedef _Setup = ({
  ProviderContainer c,
  FakeNotificationGateway gateway,
  _PorConta medicacoes,
});

/// App com a sessão de [auth] e os lembretes sincronizados automaticamente
/// a cada conta (como faz o `CareSyncApp`).
Future<_Setup> _setup(AuthRepository auth) async {
  final gateway = FakeNotificationGateway()..extraPending.add(_outraFeature);
  final medicacoes = _PorConta({
    _ana.id: FakeMedicacaoRepository.demo(),
    _bruno.id: _brunoMedicacoes(),
  });
  final c = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(auth),
      localNotificationGatewayProvider.overrideWithValue(gateway),
      ...demoPacientes(medicacoes: medicacoes),
    ],
  );
  addTearDown(c.dispose);
  c.listen(
    sessionAccountIdProvider,
    (_, id) => medicacoes.account = id,
    fireImmediately: true,
  );
  c.listen(medicacaoReminderAutoSyncProvider, (_, _) {});
  await pumpEventQueue();
  return (c: c, gateway: gateway, medicacoes: medicacoes);
}

/// Ids dos lembretes de medicação pendentes no aparelho.
Future<Set<int>> _medicacaoReminders(FakeNotificationGateway gateway) async => {
  for (final p in await gateway.pending())
    if (p.payload?.startsWith(medicacaoReminderPayloadPrefix) ?? false) p.id,
};

Future<Set<int>> _allPending(FakeNotificationGateway gateway) async => {
  for (final p in await gateway.pending()) p.id,
};

void main() {
  test('logout cancela todos os lembretes de medicação (vários '
      'medicamentos, horários e pessoas)', () async {
    final s = await _setup(FakeAuthRepository(restored: _ana));
    expect(await _medicacaoReminders(s.gateway), _anaReminderIds.toSet());

    await s.c.read(authControllerProvider.notifier).logout();

    expect(await _medicacaoReminders(s.gateway), isEmpty);
    expect(s.gateway.cancelled, containsAll(_anaReminderIds));
    expect(s.c.read(authControllerProvider), isA<Unauthenticated>());
  });

  test('logout não cancela notificação de outra feature', () async {
    final s = await _setup(FakeAuthRepository(restored: _ana));
    await s.c.read(authControllerProvider.notifier).logout();
    expect(await _allPending(s.gateway), {_outraFeature.id});
    expect(s.gateway.cancelled, isNot(contains(_outraFeature.id)));
  });

  test('logout sem rede (API real offline) ainda cancela os lembretes e '
      'encerra a sessão', () async {
    final storage = InMemoryTokenStorage(
      const AuthTokens(access: 'access-1', refresh: 'refresh-1'),
    );
    final http = FakeHttpAdapter((r) async => offline(r));
    final auth = _SessaoRestaurada(
      ApiAuthRepository(
        api: AuthApi(
          ApiClient(
            tokenStorage: storage,
            onSessionExpired: () {},
            baseUrl: 'https://api.test/api/v1/',
            adapter: http,
          ),
        ),
        storage: storage,
      ),
    );
    final s = await _setup(auth);
    expect(await _medicacaoReminders(s.gateway), _anaReminderIds.toSet());

    await s.c.read(authControllerProvider.notifier).logout();

    expect(http.to('auth/logout/'), isNotEmpty); // tentou no servidor
    expect(await _medicacaoReminders(s.gateway), isEmpty);
    expect(await _allPending(s.gateway), {_outraFeature.id});
    expect(await storage.readRefreshToken(), isNull);
    expect(s.c.read(authControllerProvider), isA<Unauthenticated>());
    expect(s.c.read(sessionAccountIdProvider), isNull);
  });

  test('logout com falha no servidor: lembretes cancelados antes, sessão '
      'local encerrada', () async {
    final auth = FakeAuthRepository(restored: _ana)
      ..onLogout = () async => throw const NetworkException();
    final s = await _setup(auth);

    await expectLater(
      s.c.read(authControllerProvider.notifier).logout(),
      throwsA(isA<NetworkException>()),
    );
    expect(await _medicacaoReminders(s.gateway), isEmpty);
    expect(s.c.read(authControllerProvider), isA<Unauthenticated>());
  });

  test('logout e login em outra conta: nada da anterior fica; a nova conta '
      'sincroniza os lembretes dela', () async {
    final auth = FakeAuthRepository(restored: _ana);
    final s = await _setup(auth);
    expect(await _medicacaoReminders(s.gateway), _anaReminderIds.toSet());

    await s.c.read(authControllerProvider.notifier).logout();
    await pumpEventQueue();
    // Sem sessão: nenhum lembrete e nenhuma busca de medicamentos.
    expect(await _medicacaoReminders(s.gateway), isEmpty);
    final callsAfterLogout = s.medicacoes.calls.length;
    await pumpEventQueue();
    expect(s.medicacoes.calls.length, callsAfterLogout);

    auth.user = _bruno;
    await s.c
        .read(authControllerProvider.notifier)
        .login(email: 'bruno@example.com', password: 'x');
    await pumpEventQueue();

    expect(await _medicacaoReminders(s.gateway), {9001, 9002});
    expect(
      (await _medicacaoReminders(s.gateway))
          .intersection(_anaReminderIds.toSet()),
      isEmpty,
    );
    expect(s.gateway.scheduled[9001]!.repeat, NotificationRepeat.weekly);
    expect(s.gateway.scheduled[9001]!.body, contains('Helena Costa'));
    expect(await _allPending(s.gateway), contains(_outraFeature.id));
  });

  test(
    'cancelAll do scheduler cancela só os de medicação, sem a API',
    () async {
      final gateway = FakeNotificationGateway()
        ..extraPending.addAll(const [
          _outraFeature,
          PendingNotification(id: 3, payload: 'medicacao:3'), // formato antigo
          PendingNotification(id: 99, payload: 'medicacao:9:99'),
        ]);
      final c = ProviderContainer(
        overrides: [
          localNotificationGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(c.dispose);
      await c.read(medicacaoReminderSchedulerProvider).cancelAll();
      expect(await _allPending(gateway), {_outraFeature.id});
    },
  );
}

/// Sessão salva válida, com o logout real (API e armazenamento).
class _SessaoRestaurada implements AuthRepository {
  _SessaoRestaurada(this._real);

  final ApiAuthRepository _real;

  @override
  Future<CurrentUser?> restoreSession() async => _ana;

  @override
  Future<void> logout() => _real.logout();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A API de medicamentos da conta logada (cada conta vê só os seus).
class _PorConta implements MedicacaoRepository {
  _PorConta(this._byAccount);

  final Map<String, FakeMedicacaoRepository> _byAccount;
  String? account;

  /// Chamadas feitas em qualquer conta.
  final calls = <String>[];

  FakeMedicacaoRepository get _current {
    calls.add('$account');
    return _byAccount[account] ??
        (throw StateError('Medicamentos pedidos sem sessão.'));
  }

  @override
  Future<List<MedicacaoDaConta>> listForAccount() => _current.listForAccount();

  @override
  Future<List<Medicacao>> list(String p) => _current.list(p);

  @override
  Future<DosesDeHoje> today(String p) => _current.today(p);

  @override
  Future<Medicacao> create(String p, MedicacaoDraft d) => _current.create(p, d);

  @override
  Future<Medicacao> update(String p, int id, Map<String, dynamic> f) =>
      _current.update(p, id, f);

  @override
  Future<HorarioMedicacao> addSchedule(String p, int id, HorarioMedicacao s) =>
      _current.addSchedule(p, id, s);

  @override
  Future<void> removeSchedule(String p, int id, int sid) =>
      _current.removeSchedule(p, id, sid);

  @override
  Future<void> deactivate(String p, int id) => _current.deactivate(p, id);

  @override
  Future<TomadaMedicacao> markTaken(String p, int id, {int? scheduleId}) =>
      _current.markTaken(p, id, scheduleId: scheduleId);

  @override
  Future<void> undoTaken(String p, int id, int intakeId) =>
      _current.undoTaken(p, id, intakeId);
}
