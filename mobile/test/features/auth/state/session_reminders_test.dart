import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_client.dart';
import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/api/api_providers.dart';
import 'package:caresync/core/notifications/local_notification_gateway.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/storage/active_care_recipient_store.dart';
import 'package:caresync/core/storage/token_storage.dart';
import 'package:caresync/features/auth/domain/auth_state.dart';
import 'package:caresync/features/auth/state/auth_providers.dart';
import 'package:caresync/features/medicacoes/data/medicacao_repository.dart';
import 'package:caresync/features/medicacoes/domain/medicacao.dart';
import 'package:caresync/features/medicacoes/state/medicacoes_providers.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_http.dart';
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

const _outraFeature = PendingNotification(id: 777, payload: 'consulta:1');

MedicacaoDaConta _med(int id, int scheduleId, {int? weekday}) =>
    MedicacaoDaConta(
      pacienteId: PacientesMock.mariaId,
      pacienteName: 'Maria',
      pacienteTimezone: 'America/Sao_Paulo',
      medicacao: Medicacao(
        id: id,
        name: 'Med $id',
        dosage: '10mg',
        frequency: weekday == null
            ? FrequenciaMedicacao.diariamente
            : FrequenciaMedicacao.semanalmente,
        schedules: [
          HorarioMedicacao(id: scheduleId, weekday: weekday, time: '08:00'),
        ],
      ),
    );

/// `me/medications/` de cada conta (a API só mostra os da conta logada).
class _PorConta implements MedicacaoRepository {
  _PorConta(this.contas);

  final Map<String, List<MedicacaoDaConta>> contas;
  String? account;
  final calls = <String?>[];
  Future<void> Function()? onList;

  @override
  Future<List<MedicacaoDaConta>> listForAccount() async {
    final conta = account;
    calls.add(conta);
    await onList?.call();
    return [...?contas[conta]];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _Setup = ({
  ProviderContainer c,
  FakeAuthRepository auth,
  _PorConta api,
  FakeNotificationGateway gateway,
  InMemoryActiveCareRecipientStore store,
});

/// O app (sessão real com [FakeAuthRepository], sincronização automática
/// como no `CareSyncApp`): Ana tem 2 lembretes; Bruno, 1 semanal.
Future<_Setup> _setup({
  CurrentUser? restored,
  Future<void> Function()? onList,
}) async {
  final auth = FakeAuthRepository(user: _ana, restored: restored);
  final api = _PorConta({
    _ana.id: [_med(1, 11), _med(2, 21)],
    _bruno.id: [_med(9, 91, weekday: 3)],
  })..onList = onList;
  final gateway = FakeNotificationGateway()..extraPending.add(_outraFeature);
  final store = InMemoryActiveCareRecipientStore();
  final c = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(auth),
      localNotificationGatewayProvider.overrideWithValue(gateway),
      ...demoPacientes(medicacoes: api, store: store),
    ],
  );
  addTearDown(c.dispose);
  c.listen(
    sessionAccountIdProvider,
    (_, id) => api.account = id,
    fireImmediately: true,
  );
  c.listen(medicacaoReminderAutoSyncProvider, (_, _) {});
  c.read(authControllerProvider);
  await pumpEventQueue();
  return (c: c, auth: auth, api: api, gateway: gateway, store: store);
}

Future<Set<int>> _lembretes(FakeNotificationGateway g) async => {
  for (final p in await g.pending())
    if (p.payload?.startsWith('medicacao:') ?? false) p.id,
};

Future<Set<int>> _todos(FakeNotificationGateway g) async => {
  for (final p in await g.pending()) p.id,
};

AuthController _auth(ProviderContainer c) =>
    c.read(authControllerProvider.notifier);

Future<void> _login(
  ProviderContainer c,
  CurrentUser user,
  FakeAuthRepository auth,
) async {
  auth.user = user;
  await _auth(c).login(email: user.email, password: 'x');
  await pumpEventQueue();
}

void main() {
  group('Sessão', () {
    test('18 login sincroniza os lembretes da conta', () async {
      final s = await _setup();
      expect(s.api.calls, isEmpty);
      await _login(s.c, _ana, s.auth);
      expect(s.api.calls, [_ana.id]);
      expect(await _lembretes(s.gateway), {11, 21});
    });

    test('19 sessão restaurada ao abrir sincroniza', () async {
      final s = await _setup(restored: _ana);
      expect(s.api.calls, [_ana.id]);
      expect(await _lembretes(s.gateway), {11, 21});
    });

    test('20 logout cancela os lembretes e a pessoa ativa salva', () async {
      final s = await _setup(restored: _ana);
      await s.store.write(_ana.id, PacientesMock.joseId);
      await _auth(s.c).logout();
      expect(await _lembretes(s.gateway), isEmpty);
      expect(await _todos(s.gateway), {_outraFeature.id});
      expect(s.store.values, isEmpty);
    });

    test(
      '21 logout sem rede: cancela mesmo assim e encerra a sessão',
      () async {
        final s = await _setup(restored: _ana);
        s.auth.onLogout = () async => throw const NetworkException();
        await expectLater(
          _auth(s.c).logout(),
          throwsA(isA<NetworkException>()),
        );
        expect(await _lembretes(s.gateway), isEmpty);
        expect(s.c.read(authControllerProvider), isA<Unauthenticated>());
      },
    );

    test('22 sessão expirada automaticamente: mesma limpeza do logout, sem '
        'rede', () async {
      final s = await _setup(restored: _ana);
      await s.store.write(_ana.id, PacientesMock.joseId);
      final calls = s.api.calls.length;
      final logouts = s.auth.logouts;

      await _auth(s.c).sessionExpired();

      expect(s.c.read(authControllerProvider), isA<Unauthenticated>());
      expect(await _lembretes(s.gateway), isEmpty);
      expect(await _todos(s.gateway), {_outraFeature.id});
      expect(s.store.values, isEmpty);
      // Nenhuma chamada de rede: nem medicamentos nem logout no servidor.
      expect(s.api.calls.length, calls);
      expect(s.auth.logouts, logouts);
    });

    test('23 conta A → sessão encerrada → conta B: nada da A', () async {
      for (final encerrar in [
        (ProviderContainer c) => _auth(c).logout(),
        (ProviderContainer c) => _auth(c).sessionExpired(),
      ]) {
        final s = await _setup(restored: _ana);
        expect(await _lembretes(s.gateway), {11, 21});
        await encerrar(s.c);
        await pumpEventQueue();
        expect(await _lembretes(s.gateway), isEmpty);

        await _login(s.c, _bruno, s.auth);
        expect(await _lembretes(s.gateway), {91});
        expect(s.gateway.scheduled[91]!.repeat, NotificationRepeat.weekly);
        expect(s.gateway.scheduled[91]!.firstOccurrence.weekday, 3);
        expect(await _todos(s.gateway), contains(_outraFeature.id));
      }
    });

    test('login de outra conta, com a API de medicamentos falhando: os '
        'lembretes de antes não ficam', () async {
      final s = await _setup();
      // De uma sessão anterior (ex.: conta da Ana salva, aberta sem rede).
      s.gateway.extraPending.addAll(const [
        PendingNotification(id: 11, payload: 'medicacao:1:11'),
        PendingNotification(id: 21, payload: 'medicacao:2:21'),
      ]);
      s.api.onList = () async => throw const NetworkException();
      await _login(s.c, _bruno, s.auth);
      expect(await _lembretes(s.gateway), isEmpty);
      expect(await _todos(s.gateway), {_outraFeature.id});
    });

    test(
      'sem sessão salva ao abrir: lembretes órfãos são cancelados',
      () async {
        final gateway = FakeNotificationGateway()
          ..extraPending.addAll(const [
            _outraFeature,
            PendingNotification(id: 11, payload: 'medicacao:1:11'),
          ]);
        final c = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
            localNotificationGatewayProvider.overrideWithValue(gateway),
            ...demoPacientes(),
          ],
        );
        addTearDown(c.dispose);
        c.read(authControllerProvider);
        await pumpEventQueue();
        expect(c.read(authControllerProvider), isA<Unauthenticated>());
        expect(await _todos(gateway), {_outraFeature.id});
      },
    );

    test(
      'sem rede ao abrir (sessão salva mantida): os lembretes ficam',
      () async {
        final gateway = FakeNotificationGateway()
          ..extraPending.add(
            const PendingNotification(id: 11, payload: 'medicacao:1:11'),
          );
        final auth = FakeAuthRepository()
          ..onRestore = () async => throw const NetworkException();
        final c = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(auth),
            localNotificationGatewayProvider.overrideWithValue(gateway),
            ...demoPacientes(),
          ],
        );
        addTearDown(c.dispose);
        c.read(authControllerProvider);
        await pumpEventQueue();
        expect(await _lembretes(gateway), {11});
      },
    );

    for (final (nome, encerrar) in [
      ('logout', (ProviderContainer c) => _auth(c).logout()),
      ('sessão expirada', (ProviderContainer c) => _auth(c).sessionExpired()),
    ]) {
      test('$nome durante uma sincronização: a resposta atrasada não '
          'agenda nada', () async {
        final gate = Completer<void>();
        final s = await _setup(restored: _ana, onList: () => gate.future);
        expect(s.api.calls, [_ana.id]); // busca em andamento
        await encerrar(s.c);
        gate.complete();
        await pumpEventQueue();
        expect(await _lembretes(s.gateway), isEmpty);
        expect(s.gateway.scheduleCalls, 0);
      });
    }
  });

  group('24 25 Refresh do access token (ApiClient real)', () {
    const listaAna = [
      {
        'id': 1,
        'care_recipient': {
          'id': PacientesMock.mariaId,
          'full_name': 'Maria',
          'timezone': 'America/Sao_Paulo',
        },
        'name': 'Losartana',
        'dosage': '50mg',
        'frequency': 'diariamente',
        'is_active': true,
        'schedules': [
          {'id': 11, 'weekday': null, 'time': '08:00'},
        ],
      },
    ];

    Future<
      ({
        ProviderContainer c,
        FakeNotificationGateway gateway,
        InMemoryTokenStorage storage,
        InMemoryActiveCareRecipientStore store,
      })
    >
    setup({required int refreshStatus}) async {
      final storage = InMemoryTokenStorage(
        const AuthTokens(access: 'access-1', refresh: 'refresh-1'),
      );
      final http = FakeHttpAdapter((r) async {
        final bearer = r.headers['Authorization'];
        return switch (r.path) {
          'auth/refresh/' =>
            refreshStatus == 200
                ? jsonResponse(200, {
                    'access': 'access-2',
                    'refresh': 'refresh-2',
                  })
                : jsonResponse(refreshStatus, {'detail': 'Token inválido.'}),
          'me/medications/' =>
            bearer == 'Bearer access-2'
                ? jsonResponse(200, listaAna)
                : jsonResponse(401, {'detail': 'Token expirado.'}),
          _ => jsonResponse(200, <Object>[]),
        };
      });
      final gateway = FakeNotificationGateway()
        ..extraPending.addAll(const [
          _outraFeature,
          PendingNotification(id: 11, payload: 'medicacao:1:11'),
        ]);
      final store = InMemoryActiveCareRecipientStore({
        _ana.id: PacientesMock.mariaId,
      });
      final c = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(
            FakeAuthRepository(restored: _ana),
          ),
          activeCareRecipientStoreProvider.overrideWithValue(store),
          localNotificationGatewayProvider.overrideWithValue(gateway),
          apiClientProvider.overrideWith(
            (ref) => ApiClient(
              tokenStorage: storage,
              onSessionExpired: () => unawaited(
                ref.read(authControllerProvider.notifier).sessionExpired(),
              ),
              baseUrl: 'https://api.test/api/v1/',
              adapter: http,
            ),
          ),
        ],
      );
      addTearDown(c.dispose);
      c.read(authControllerProvider);
      await pumpEventQueue();
      return (c: c, gateway: gateway, storage: storage, store: store);
    }

    test('24 28 401 recuperado pelo refresh: sincroniza e nada é '
        'cancelado por isso', () async {
      final s = await setup(refreshStatus: 200);
      await s.c.read(medicacaoReminderSyncProvider).sync();
      expect(s.c.read(authControllerProvider), isA<Authenticated>());
      expect(await _lembretes(s.gateway), {11});
      expect(s.gateway.scheduled[11]!.timeZone, 'America/Sao_Paulo');
      expect(await s.storage.readAccessToken(), 'access-2');
      expect(s.store.values, isNotEmpty);
    });

    test(
      '25 refresh recusado: sessão expirada, lembretes cancelados',
      () async {
        final s = await setup(refreshStatus: 401);
        await s.c.read(medicacaoReminderSyncProvider).sync();
        await pumpEventQueue();
        expect(s.c.read(authControllerProvider), isA<Unauthenticated>());
        expect(await _lembretes(s.gateway), isEmpty);
        expect(await _todos(s.gateway), {_outraFeature.id});
        expect(await s.storage.readRefreshToken(), isNull);
        expect(s.store.values, isEmpty);
      },
    );
  });

  test('payload não leva tokens nem dados da sessão', () async {
    final s = await _setup(restored: _ana);
    for (final n in s.gateway.scheduled.values) {
      expect(n.payload, matches(RegExp(r'^medicacao:\d+:\d+$')));
    }
  });
}
