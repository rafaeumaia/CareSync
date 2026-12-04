import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/notifications/local_notification_gateway.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/features/medicacoes/data/medicacao_repository.dart';
import 'package:caresync/features/medicacoes/domain/medicacao.dart';
import 'package:caresync/features/medicacoes/state/medicacoes_providers.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/domain/paciente.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_medicacao_repository.dart';
import '../../../helpers/fake_notification_gateway.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';

const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;

/// Lembrete de outra feature, que a sincronização nunca toca.
const _outraFeature = PendingNotification(id: 777, payload: 'consulta:1');

MedicacaoDaConta _med(
  int id,
  List<HorarioMedicacao> schedules, {
  FrequenciaMedicacao frequency = FrequenciaMedicacao.diariamente,
  String pacienteId = _maria,
  String timezone = 'America/Sao_Paulo',
  bool isActive = true,
}) => MedicacaoDaConta(
  pacienteId: pacienteId,
  pacienteName: pacienteId == _maria ? 'Maria' : 'José',
  pacienteTimezone: timezone,
  medicacao: Medicacao(
    id: id,
    name: 'Med $id',
    dosage: '10mg',
    frequency: frequency,
    isActive: isActive,
    schedules: schedules,
  ),
);

/// `me/medications/` da conta: a lista atual da "API".
class _ContaApi implements MedicacaoRepository {
  _ContaApi([List<MedicacaoDaConta> items = const []]) : items = [...items];

  List<MedicacaoDaConta> items;
  var calls = 0;
  Future<void> Function()? onList;

  @override
  Future<List<MedicacaoDaConta>> listForAccount() async {
    calls++;
    await onList?.call();
    return [...items];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _Setup = ({
  ProviderContainer c,
  _ContaApi api,
  FakeNotificationGateway gateway,
});

_Setup _setup([List<MedicacaoDaConta> items = const []]) {
  final api = _ContaApi(items);
  final gateway = FakeNotificationGateway()..extraPending.add(_outraFeature);
  final c = ProviderContainer(
    overrides: [
      localNotificationGatewayProvider.overrideWithValue(gateway),
      ...signedInWith(medicacoes: api),
    ],
  );
  addTearDown(c.dispose);
  return (c: c, api: api, gateway: gateway);
}

Future<void> _sync(ProviderContainer c, {bool afterChange = false}) =>
    c.read(medicacaoReminderSyncProvider).sync(afterChange: afterChange);

/// Lembretes de medicação pendentes no aparelho, por id.
Future<Map<int, String?>> _lembretes(FakeNotificationGateway g) async => {
  for (final p in await g.pending())
    if (p.payload?.startsWith('medicacao:') ?? false) p.id: p.payload,
};

void main() {
  group('Sincronização', () {
    test('1 lista vazia cancela só os lembretes de medicação', () async {
      final s = _setup();
      s.gateway.extraPending.addAll(const [
        PendingNotification(id: 5, payload: 'medicacao:1:5'),
        PendingNotification(id: 6, payload: 'medicacao:2:6'),
      ]);
      await _sync(s.c);
      expect(await _lembretes(s.gateway), isEmpty);
      expect((await s.gateway.pending()).map((p) => p.id), [777]);
    });

    test('2 3 4 diariamente cria 1; 2x cria 2; 3x cria 3', () async {
      final s = _setup([
        _med(1, const [HorarioMedicacao(id: 11, time: '08:00')]),
        _med(2, const [
          HorarioMedicacao(id: 21, time: '08:00'),
          HorarioMedicacao(id: 22, time: '20:00'),
        ], frequency: FrequenciaMedicacao.duasVezesAoDia),
        _med(3, const [
          HorarioMedicacao(id: 31, time: '06:00'),
          HorarioMedicacao(id: 32, time: '14:00'),
          HorarioMedicacao(id: 33, time: '22:00'),
        ], frequency: FrequenciaMedicacao.tresVezesAoDia),
      ]);
      await _sync(s.c);
      expect(
        s.gateway.scheduled.keys,
        unorderedEquals([11, 21, 22, 31, 32, 33]),
      );
      expect(
        s.gateway.scheduled.values.map((n) => n.repeat),
        everyElement(NotificationRepeat.daily),
      );
      // Doses independentes: cada uma com o seu horário.
      expect(
        [
          for (final id in [31, 32, 33])
            s.gateway.scheduled[id]!.firstOccurrence.hour,
        ],
        [6, 14, 22],
      );
    });

    test('5 semanal: weekday da API, repetição semanal', () async {
      final s = _setup([
        _med(4, const [
          HorarioMedicacao(id: 41, weekday: 1, time: '07:00'),
          HorarioMedicacao(id: 47, weekday: 7, time: '07:00'),
        ], frequency: FrequenciaMedicacao.semanalmente),
      ]);
      await _sync(s.c);
      final seg = s.gateway.scheduled[41]!;
      final dom = s.gateway.scheduled[47]!;
      expect(seg.repeat, NotificationRepeat.weekly);
      expect(seg.firstOccurrence.weekday, DateTime.monday);
      expect(dom.firstOccurrence.weekday, DateTime.sunday);
      expect((seg.firstOccurrence.hour, seg.firstOccurrence.minute), (7, 0));
    });

    test('6 quando necessário: nenhum lembrete (com ou sem horário)', () async {
      final s = _setup([
        _med(5, const [], frequency: FrequenciaMedicacao.quandoNecessario),
        _med(6, const [
          HorarioMedicacao(id: 61, time: '09:00'),
        ], frequency: FrequenciaMedicacao.quandoNecessario),
      ]);
      await _sync(s.c);
      expect(await _lembretes(s.gateway), isEmpty);
    });

    test('7 sincronizar 2, 3 e 10 vezes dá o mesmo resultado', () async {
      final s = _setup([
        _med(1, const [HorarioMedicacao(id: 11, time: '08:00')]),
        _med(2, const [
          HorarioMedicacao(id: 21, time: '08:00'),
          HorarioMedicacao(id: 22, time: '20:00'),
        ], frequency: FrequenciaMedicacao.duasVezesAoDia),
      ]);
      await _sync(s.c);
      final first = await _lembretes(s.gateway);
      for (var i = 0; i < 10; i++) {
        await _sync(s.c);
      }
      expect(await _lembretes(s.gateway), first);
      expect((await s.gateway.pending()).length, 4); // 3 + outra feature
    });

    test('8 9 10 11 12 reconciliação: novo, removido, horário e dia '
        'alterados, medicamento desativado', () async {
      final s = _setup([
        _med(1, const [HorarioMedicacao(id: 11, time: '08:00')]),
        _med(2, const [
          HorarioMedicacao(id: 21, time: '08:00'),
          HorarioMedicacao(id: 22, time: '20:00'),
        ], frequency: FrequenciaMedicacao.duasVezesAoDia),
        _med(3, const [
          HorarioMedicacao(id: 31, weekday: 1, time: '07:00'),
        ], frequency: FrequenciaMedicacao.semanalmente),
        _med(4, const [HorarioMedicacao(id: 41, time: '12:00')]),
      ]);
      await _sync(s.c);
      expect(s.gateway.scheduled.keys, unorderedEquals([11, 21, 22, 31, 41]));

      s.api.items = [
        // 8: horário novo.
        _med(1, const [
          HorarioMedicacao(id: 11, time: '08:00'),
          HorarioMedicacao(id: 12, time: '21:00'),
        ]),
        // 9: horário 22 removido; 10: horário 21 alterado.
        _med(2, const [
          HorarioMedicacao(id: 21, time: '09:30'),
        ], frequency: FrequenciaMedicacao.diariamente),
        // 11: dia da semana alterado.
        _med(3, const [
          HorarioMedicacao(id: 31, weekday: 5, time: '07:00'),
        ], frequency: FrequenciaMedicacao.semanalmente),
        // 12: desativado (com ?active=false a API ainda o traria).
        _med(4, const [
          HorarioMedicacao(id: 41, time: '12:00'),
        ], isActive: false),
      ];
      await _sync(s.c);

      expect(s.gateway.scheduled.keys, unorderedEquals([11, 12, 21, 31]));
      final h21 = s.gateway.scheduled[21]!.firstOccurrence;
      expect((h21.hour, h21.minute), (9, 30));
      expect(s.gateway.scheduled[31]!.firstOccurrence.weekday, DateTime.friday);
      expect(await _lembretes(s.gateway), isNot(contains(22)));
      expect(await _lembretes(s.gateway), isNot(contains(41)));
      expect((await s.gateway.pending()).map((p) => p.id), contains(777));
    });

    test(
      '13 14 várias pessoas (fusos próprios) e vários medicamentos',
      () async {
        final s = _setup([
          _med(1, const [HorarioMedicacao(id: 11, time: '08:00')]),
          _med(2, const [HorarioMedicacao(id: 21, time: '22:00')]),
          _med(
            101,
            const [HorarioMedicacao(id: 1011, time: '08:00')],
            pacienteId: _jose,
            timezone: 'Europe/Lisbon',
          ),
        ]);
        await _sync(s.c);
        expect(s.gateway.scheduled.keys, unorderedEquals([11, 21, 1011]));
        expect(s.gateway.scheduled[11]!.timeZone, 'America/Sao_Paulo');
        expect(s.gateway.scheduled[1011]!.timeZone, 'Europe/Lisbon');
        expect(s.gateway.scheduled[1011]!.body, contains('José'));
      },
    );

    test('15 notificações de outras features nunca são canceladas', () async {
      final s = _setup([
        _med(1, const [HorarioMedicacao(id: 11, time: '08:00')]),
      ]);
      s.gateway.extraPending.add(
        const PendingNotification(id: 778, payload: null),
      );
      await _sync(s.c);
      s.api.items = [];
      await _sync(s.c);
      expect(s.gateway.cancelled, isNot(contains(777)));
      expect(s.gateway.cancelled, isNot(contains(778)));
      expect((await s.gateway.pending()).map((p) => p.id), [777, 778]);
    });

    test(
      '16 ids determinísticos: o id do horário, em qualquer execução',
      () async {
        final items = [
          _med(1, const [
            HorarioMedicacao(id: 11, time: '08:00'),
            HorarioMedicacao(id: 123456789, time: '20:00'),
          ], frequency: FrequenciaMedicacao.duasVezesAoDia),
        ];
        final a = _setup(items);
        final b = _setup(items); // "outra execução do app"
        await _sync(a.c);
        await _sync(b.c);
        expect(a.gateway.scheduled.keys, unorderedEquals([11, 123456789]));
        expect(b.gateway.scheduled.keys, a.gateway.scheduled.keys);
      },
    );

    test('17 payload: medicamento e horário, sem dados sensíveis', () async {
      final s = _setup([
        _med(9, const [HorarioMedicacao(id: 91, time: '08:00')]),
      ]);
      await _sync(s.c);
      final n = s.gateway.scheduled[91]!;
      expect(n.payload, 'medicacao:9:91');
      expect(n.channel.id, 'medicacoes_lembretes');
      expect(n.title, 'Hora de tomar Med 9');
    });
  });

  group('Falhas', () {
    for (final (nome, erro) in [
      ('26 sem rede', const NetworkException()),
      ('27 timeout', const TimeoutApiException()),
      ('sessão expirada', const SessionExpiredException()),
      ('erro do servidor', const ServerException()),
    ]) {
      test('$nome em me/medications mantém os lembretes atuais', () async {
        final s = _setup([
          _med(1, const [HorarioMedicacao(id: 11, time: '08:00')]),
        ]);
        await _sync(s.c);
        final before = await _lembretes(s.gateway);
        s.gateway.cancelled.clear();
        s.api.onList = () async => throw erro;
        await _sync(s.c);
        expect(await _lembretes(s.gateway), before);
        expect(s.gateway.cancelled, isEmpty);
      });
    }

    test('30 falha do agendador não quebra a sincronização nem o '
        'medicamento', () async {
      final repo = FakeMedicacaoRepository.demo();
      final c = ProviderContainer(
        overrides: [
          localNotificationGatewayProvider.overrideWithValue(_Quebrado()),
          ...signedInWith(medicacoes: repo),
        ],
      );
      addTearDown(c.dispose);
      await c.read(pacientesProvider.future);
      c.listen(medicacoesProvider, (_, _) {});
      await c.read(medicacoesProvider.future);

      await c.read(medicacaoReminderSyncProvider).sync(); // não lança
      final created = await c
          .read(medicacoesProvider.notifier)
          .add(
            const MedicacaoDraft(
              name: 'Vitamina C',
              dosage: '500mg',
              frequency: FrequenciaMedicacao.diariamente,
              schedules: [HorarioMedicacao(time: '09:00')],
            ),
          );
      await pumpEventQueue();
      expect(repo.of(_maria).map((m) => m.id), contains(created.id));
      expect(
        c.read(medicacoesProvider).value!.medicacoes.map((m) => m.id),
        contains(created.id),
      );
    });

    test(
      '29 permissão: pedida uma vez por execução; recusa não quebra',
      () async {
        final s = _setup();
        final scheduler = s.c.read(medicacaoReminderSchedulerProvider);
        await scheduler.requestPermissions();
        await scheduler.requestPermissions();
        expect(s.gateway.permissionRequests, 1);

        final c = ProviderContainer(
          overrides: [
            localNotificationGatewayProvider.overrideWithValue(_Quebrado()),
          ],
        );
        addTearDown(c.dispose);
        await c.read(medicacaoReminderSchedulerProvider).requestPermissions();
      },
    );
  });

  group('31 Single-flight', () {
    test('pedidos simultâneos: uma busca e uma reconciliação', () async {
      final s = _setup([
        _med(1, const [HorarioMedicacao(id: 11, time: '08:00')]),
      ]);
      final gate = Completer<void>();
      s.api.onList = () => gate.future;
      final pedidos = [_sync(s.c), _sync(s.c), _sync(s.c)];
      await pumpEventQueue();
      gate.complete();
      await Future.wait(pedidos);
      expect(s.api.calls, 1);
      expect(s.gateway.scheduleCalls, 1);
      expect(s.gateway.scheduled.keys, [11]);
    });

    test(
      'alteração durante a busca: mais uma rodada, com o dado novo',
      () async {
        final s = _setup([
          _med(1, const [HorarioMedicacao(id: 11, time: '08:00')]),
        ]);
        final gate = Completer<void>();
        s.api.onList = () => gate.future;
        final first = _sync(s.c);
        await pumpEventQueue();
        // A busca já saiu; o medicamento ganha um horário.
        s.api.items = [
          _med(1, const [
            HorarioMedicacao(id: 11, time: '08:00'),
            HorarioMedicacao(id: 12, time: '20:00'),
          ]),
        ];
        final second = _sync(s.c, afterChange: true);
        s.api.onList = null;
        gate.complete();
        await Future.wait([first, second]);
        expect(s.api.calls, 2);
        expect(s.gateway.scheduled.keys, unorderedEquals([11, 12]));
      },
    );
  });

  group('Pessoas e primeiro plano', () {
    test('pessoa arquivada: sincroniza e os lembretes dela saem', () async {
      final api = _ContaApi([
        _med(1, const [HorarioMedicacao(id: 11, time: '08:00')]),
        _med(101, const [
          HorarioMedicacao(id: 1011, time: '08:00'),
        ], pacienteId: _jose),
      ]);
      final gateway = FakeNotificationGateway();
      final c = ProviderContainer(
        overrides: [
          localNotificationGatewayProvider.overrideWithValue(gateway),
          ...signedInWith(medicacoes: api),
        ],
      );
      addTearDown(c.dispose);
      c.listen(medicacaoReminderAutoSyncProvider, (_, _) {});
      await c.read(pacientesProvider.future);
      await pumpEventQueue();
      expect(gateway.scheduled.keys, unorderedEquals([11, 1011]));
      final calls = api.calls;

      // A API deixa de trazer o José em me/medications (arquivado).
      api.items = [api.items.first];
      await c.read(pacientesProvider.notifier).archive(_jose);
      await pumpEventQueue();
      expect(api.calls, calls + 1);
      expect(gateway.scheduled.keys, [11]);
    });

    test(
      'fuso da pessoa alterado (lista recarregada): sincroniza de novo',
      () async {
        final pessoas = _Pessoas([
          const Paciente(id: _maria, name: 'Maria', birthDate: null),
        ]);
        final api = _ContaApi([
          _med(1, const [HorarioMedicacao(id: 11, time: '08:00')]),
        ]);
        final gateway = FakeNotificationGateway();
        final c = ProviderContainer(
          overrides: [
            localNotificationGatewayProvider.overrideWithValue(gateway),
            ...signedInWith(medicacoes: api, pacientes: pessoas),
          ],
        );
        addTearDown(c.dispose);
        c.listen(medicacaoReminderAutoSyncProvider, (_, _) {});
        await c.read(pacientesProvider.future);
        await pumpEventQueue();
        final calls = api.calls;

        // Recarregar sem mudança: nenhuma sincronização extra.
        c.read(pacientesProvider.notifier).reload();
        await pumpEventQueue();
        expect(api.calls, calls);

        pessoas.items = [
          const Paciente(
            id: _maria,
            name: 'Maria',
            birthDate: null,
            timezone: 'America/Manaus',
          ),
        ];
        api.items = [
          _med(1, const [
            HorarioMedicacao(id: 11, time: '08:00'),
          ], timezone: 'America/Manaus'),
        ];
        c.read(pacientesProvider.notifier).reload();
        await pumpEventQueue();
        expect(api.calls, calls + 1);
        expect(gateway.scheduled[11]!.timeZone, 'America/Manaus');
      },
    );

    test(
      'voltar ao primeiro plano: sincroniza, no máximo a cada 5 min',
      () async {
        var now = DateTime(2026, 10, 20, 10);
        final api = _ContaApi([
          _med(1, const [HorarioMedicacao(id: 11, time: '08:00')]),
        ]);
        final c = ProviderContainer(
          overrides: [
            clockProvider.overrideWithValue(() => now),
            localNotificationGatewayProvider.overrideWithValue(
              FakeNotificationGateway(),
            ),
            ...signedInWith(medicacoes: api),
          ],
        );
        addTearDown(c.dispose);
        await syncOnResume(c.read);
        expect(api.calls, 1);
        now = now.add(const Duration(minutes: 2));
        await syncOnResume(c.read);
        expect(api.calls, 1);
        now = now.add(const Duration(minutes: 4));
        await syncOnResume(c.read);
        expect(api.calls, 2);
        // Falha não conta como sincronizada: tenta no próximo retorno.
        api.onList = () async => throw const NetworkException();
        now = now.add(const Duration(minutes: 6));
        await syncOnResume(c.read);
        api.onList = null;
        await syncOnResume(c.read);
        expect(api.calls, 4);
      },
    );

    test('voltar ao primeiro plano sem sessão: nada', () async {
      final api = _ContaApi();
      final c = ProviderContainer(
        overrides: [...demoPacientes(medicacoes: api)],
      );
      addTearDown(c.dispose);
      await syncOnResume(c.read);
      expect(api.calls, 0);
    });
  });

  test('o primeiro disparo é no fuso da pessoa (TZDateTime)', () async {
    final s = _setup([
      _med(1, const [HorarioMedicacao(id: 11, time: '08:00')]),
    ]);
    await _sync(s.c);
    final first = s.gateway.scheduled[11]!.firstOccurrence;
    expect(first, isA<tz.TZDateTime>());
    expect((first as tz.TZDateTime).location.name, 'America/Sao_Paulo');
    expect((first.hour, first.minute), (8, 0));
  });
}

/// Agendador do aparelho que falha em tudo (ex.: permissão negada).
class _Quebrado implements LocalNotificationGateway {
  @override
  Future<void> requestPermissions() => Future.error(StateError('negada'));

  @override
  Future<void> schedule(ScheduledNotification n) =>
      Future.error(StateError('negada'));

  @override
  Future<void> cancel(int id) => Future.error(StateError('negada'));

  @override
  Future<List<PendingNotification>> pending() =>
      Future.error(StateError('negada'));
}

/// Pessoas da conta, trocáveis pelo teste (como outra edição na API).
class _Pessoas extends FakePacienteRepository {
  _Pessoas(this.items) : super(pacientes: items);

  List<Paciente> items;

  @override
  Future<List<Paciente>> list() async => [...items];
}
