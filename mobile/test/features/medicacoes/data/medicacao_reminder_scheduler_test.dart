import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/notifications/local_notification_gateway.dart';
import 'package:caresync/features/medicacoes/data/medicacao_reminder_scheduler.dart';
import 'package:caresync/features/medicacoes/domain/medicacao.dart';

import '../../../helpers/fake_notification_gateway.dart';

MedicacaoDaConta _item(
  int id,
  List<HorarioMedicacao> schedules, {
  FrequenciaMedicacao frequency = FrequenciaMedicacao.diariamente,
  String pacienteId = 'maria',
}) => MedicacaoDaConta(
  pacienteId: pacienteId,
  pacienteName: pacienteId,
  medicacao: Medicacao(
    id: id,
    name: 'Med $id',
    dosage: '10mg',
    frequency: frequency,
    schedules: schedules,
  ),
);

void main() {
  late FakeNotificationGateway gateway;
  late MedicacaoReminderScheduler scheduler;

  setUp(() {
    gateway = FakeNotificationGateway();
    scheduler = MedicacaoReminderScheduler(
      gateway,
      clock: () => DateTime(2026, 10, 20, 10), // terça-feira
    );
  });

  test('sync agenda um lembrete por horário, com a repetição certa', () async {
    await scheduler.sync([
      _item(1, const [HorarioMedicacao(id: 11, time: '21:00')]),
      _item(2, const [
        HorarioMedicacao(id: 21, time: '08:00'),
        HorarioMedicacao(id: 22, time: '20:00'),
      ], frequency: FrequenciaMedicacao.duasVezesAoDia),
      _item(3, const [
        HorarioMedicacao(id: 31, weekday: 4, time: '08:00'),
      ], frequency: FrequenciaMedicacao.semanalmente),
      _item(4, const [], frequency: FrequenciaMedicacao.quandoNecessario),
    ]);

    expect(gateway.scheduled.keys, unorderedEquals([11, 21, 22, 31]));
    expect(gateway.scheduled[22]!.repeat, NotificationRepeat.daily);
    final weekly = gateway.scheduled[31]!;
    expect(weekly.repeat, NotificationRepeat.weekly);
    expect(weekly.firstOccurrence, DateTime(2026, 10, 22, 8)); // quinta
    expect(weekly.channel.id, MedicacaoReminderScheduler.channel.id);
    expect(weekly.payload, 'medicacao:3:31');
  });

  test('65 editar horários substitui os lembretes antigos', () async {
    await scheduler.sync([
      _item(2, const [
        HorarioMedicacao(id: 21, time: '08:00'),
        HorarioMedicacao(id: 22, time: '20:00'),
      ]),
    ]);
    // 20:00 removido; 22:00 adicionado (novo id na API).
    await scheduler.sync([
      _item(2, const [
        HorarioMedicacao(id: 21, time: '08:00'),
        HorarioMedicacao(id: 23, time: '22:00'),
      ]),
    ]);
    expect(gateway.scheduled.keys, unorderedEquals([21, 23]));
    expect(gateway.scheduled[23]!.firstOccurrence, DateTime(2026, 10, 20, 22));
    expect(gateway.cancelled, contains(22));
  });

  test('66 desativar cancela os lembretes do medicamento', () async {
    final med = _item(2, const [
      HorarioMedicacao(id: 21, time: '08:00'),
      HorarioMedicacao(id: 22, time: '20:00'),
    ]);
    final other = _item(3, const [HorarioMedicacao(id: 31, time: '09:00')]);
    await scheduler.sync([med, other]);

    await scheduler.cancelFor(med.medicacao);
    expect(gateway.scheduled.keys, [31]);

    // A sincronização seguinte (sem o desativado) mantém só o outro.
    await scheduler.sync([other]);
    expect(gateway.scheduled.keys, [31]);
  });

  test('66b cancelFor também acha lembretes pelo payload', () async {
    gateway.extraPending.add(
      const PendingNotification(id: 77, payload: 'medicacao:2:77'),
    );
    await scheduler.cancelFor(
      const Medicacao(
        id: 2,
        name: 'X',
        dosage: '1',
        frequency: FrequenciaMedicacao.diariamente,
      ),
    );
    expect(gateway.cancelled, contains(77));
  });

  test('67 trocar de conta deixa só os lembretes da conta atual', () async {
    // Conta A: Maria e José.
    await scheduler.sync([
      _item(1, const [HorarioMedicacao(id: 11, time: '08:00')]),
      _item(101, const [
        HorarioMedicacao(id: 1011, time: '12:00'),
      ], pacienteId: 'jose'),
    ]);
    expect(gateway.scheduled.keys, unorderedEquals([11, 1011]));

    // Conta B: só a Helena.
    await scheduler.sync([
      _item(500, const [
        HorarioMedicacao(id: 5001, time: '07:00'),
      ], pacienteId: 'helena'),
    ]);
    expect(gateway.scheduled.keys, [5001]);
    expect(gateway.scheduled[5001]!.body, contains('helena'));
  });

  test('69 sincronizar duas vezes não duplica; ids estáveis', () async {
    final items = [
      _item(2, const [
        HorarioMedicacao(id: 21, time: '08:00'),
        HorarioMedicacao(id: 22, time: '20:00'),
      ]),
    ];
    await scheduler.sync(items);
    final first = Map.of(gateway.scheduled);
    await scheduler.sync(items);
    expect(gateway.scheduled.keys, unorderedEquals(first.keys));
    expect(await gateway.pending(), hasLength(2));
  });

  test('sync cancela órfãos de medicação (inclusive do formato antigo) e '
      'não toca em outras notificações', () async {
    gateway.extraPending.addAll(const [
      // Formato antigo (um lembrete por medicação).
      PendingNotification(id: 3, payload: 'medicacao:3'),
      PendingNotification(id: 99, payload: 'medicacao:9:99'),
      // Notificação de outra feature.
      PendingNotification(id: 500, payload: 'consulta:1'),
    ]);

    await scheduler.sync([
      _item(1, const [HorarioMedicacao(id: 11, time: '21:00')]),
    ]);

    expect(gateway.cancelled, containsAll([3, 99]));
    expect(gateway.cancelled, isNot(contains(500)));
    expect(
      (await gateway.pending()).map((p) => p.id),
      unorderedEquals([11, 500]),
    );
  });

  test('Falhas do aparelho não propagam', () async {
    final failing = MedicacaoReminderScheduler(_FailingGateway());
    final item = _item(1, const [HorarioMedicacao(id: 11, time: '21:00')]);
    await failing.sync([item]);
    await failing.cancelFor(item.medicacao);
    await failing.requestPermissions();
    // A fila continua funcionando depois de uma falha.
    await scheduler.sync([item]);
    expect(gateway.scheduled.keys, [11]);
  });

  test('requestPermissions delega ao gateway', () async {
    await scheduler.requestPermissions();
    expect(gateway.permissionRequests, 1);
  });
}

class _FailingGateway implements LocalNotificationGateway {
  @override
  Future<void> cancel(int id) => Future.error(StateError('falhou'));
  @override
  Future<List<PendingNotification>> pending() =>
      Future.error(StateError('falhou'));
  @override
  Future<void> requestPermissions() => Future.error(StateError('falhou'));
  @override
  Future<void> schedule(ScheduledNotification notification) =>
      Future.error(StateError('falhou'));
}
