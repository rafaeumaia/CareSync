import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

import 'package:caresync/core/notifications/local_notification_gateway.dart';
import 'package:caresync/core/notifications/time_zones.dart';
import 'package:caresync/features/medicacoes/domain/medicacao.dart';
import 'package:caresync/features/medicacoes/domain/medicacao_reminder.dart';

MedicacaoDaConta _item(
  String? timezone,
  List<HorarioMedicacao> schedules, {
  FrequenciaMedicacao frequency = FrequenciaMedicacao.diariamente,
}) => MedicacaoDaConta(
  pacienteId: 'p',
  pacienteName: 'Maria',
  pacienteTimezone: timezone,
  medicacao: Medicacao(
    id: 7,
    name: 'Losartana',
    dosage: '50mg',
    frequency: frequency,
    schedules: schedules,
  ),
);

tz.Location _zone(String name) => timeZoneLocation(name)!;

void main() {
  test('32 me/medications: o fuso da pessoa é lido de care_recipient', () {
    final item = MedicacaoDaConta.fromJson({
      'id': 7,
      'care_recipient': {
        'id': 'p-1',
        'full_name': 'Maria',
        'timezone': 'America/Manaus',
      },
      'name': 'Losartana',
      'dosage': '50mg',
      'frequency': 'diariamente',
      'is_active': true,
      'schedules': [
        {'id': 70, 'weekday': null, 'time': '08:00'},
      ],
    });
    expect(item.pacienteTimezone, 'America/Manaus');
  });

  test('33 diário: 08:00 no fuso da pessoa', () {
    // 10:00Z = 07:00 em São Paulo: ainda hoje, às 08:00 de lá.
    final [r] = planMedicacaoReminders(
      _item('America/Sao_Paulo', const [
        HorarioMedicacao(id: 1, time: '08:00'),
      ]),
      now: DateTime.utc(2026, 10, 20, 10),
    );
    final sp = _zone('America/Sao_Paulo');
    expect(r.firstOccurrence, tz.TZDateTime(sp, 2026, 10, 20, 8));
    expect(r.firstOccurrence, isA<tz.TZDateTime>());
    expect(r.firstOccurrence.toUtc(), DateTime.utc(2026, 10, 20, 11));
    expect(r.recurrence, ReminderRecurrence.daily);

    // 12:00Z = 09:00 lá: amanhã.
    final [amanha] = planMedicacaoReminders(
      _item('America/Sao_Paulo', const [
        HorarioMedicacao(id: 1, time: '08:00'),
      ]),
      now: DateTime.utc(2026, 10, 20, 12),
    );
    expect(amanha.firstOccurrence, tz.TZDateTime(sp, 2026, 10, 21, 8));
  });

  test('34 semanal: o weekday da API (1 = segunda ... 7 = domingo) no fuso '
      'da pessoa, sem deslocar o dia', () {
    final sp = _zone('America/Sao_Paulo');
    final reminders = planMedicacaoReminders(
      _item('America/Sao_Paulo', const [
        HorarioMedicacao(id: 1, weekday: 1, time: '07:00'),
        HorarioMedicacao(id: 4, weekday: 4, time: '07:00'),
        HorarioMedicacao(id: 7, weekday: 7, time: '07:00'),
      ], frequency: FrequenciaMedicacao.semanalmente),
      // Terça, 20/10/2026, 07:00 em São Paulo.
      now: DateTime.utc(2026, 10, 20, 10),
    );
    expect(reminders.map((r) => r.firstOccurrence), [
      tz.TZDateTime(sp, 2026, 10, 26, 7), // segunda
      tz.TZDateTime(sp, 2026, 10, 22, 7), // quinta
      tz.TZDateTime(sp, 2026, 10, 25, 7), // domingo
    ]);
    expect(reminders.map((r) => r.firstOccurrence.weekday), [1, 4, 7]);
    expect(
      reminders.map((r) => r.recurrence),
      everyElement(ReminderRecurrence.weekly),
    );
  });

  test('35 fuso da pessoa diferente do aparelho: dia e hora de lá', () {
    final tokyo = _zone('Asia/Tokyo');
    // 16:00Z de terça = 01:00 de quarta em Tóquio.
    final now = DateTime.utc(2026, 10, 20, 16);
    final [diario] = planMedicacaoReminders(
      _item('Asia/Tokyo', const [HorarioMedicacao(id: 1, time: '08:00')]),
      now: now,
    );
    expect(diario.firstOccurrence, tz.TZDateTime(tokyo, 2026, 10, 21, 8));
    final [semanal] = planMedicacaoReminders(
      _item('Asia/Tokyo', const [
        HorarioMedicacao(id: 2, weekday: 3, time: '08:00'),
      ], frequency: FrequenciaMedicacao.semanalmente),
      now: now,
    );
    // Quarta em Tóquio (ainda terça em UTC e no Brasil).
    expect(semanal.firstOccurrence, tz.TZDateTime(tokyo, 2026, 10, 21, 8));

    // O fuso vai até a notificação agendada no aparelho.
    final n = ScheduledNotification(
      id: 1,
      channel: const NotificationChannel(id: 'c', name: 'c', description: ''),
      title: '',
      body: '',
      firstOccurrence: diario.firstOccurrence,
      repeat: NotificationRepeat.daily,
    );
    expect(n.timeZone, 'Asia/Tokyo');
  });

  group('36 sem deslocamento fixo (regras IANA)', () {
    test('mesmo 08:00, offsets diferentes antes e depois do horário de '
        'verão', () {
      final ny = _zone('America/New_York');
      final item = _item('America/New_York', const [
        HorarioMedicacao(id: 1, time: '08:00'),
      ]);
      final [verao] = planMedicacaoReminders(
        item,
        now: DateTime.utc(2026, 10, 30, 16),
      );
      final [inverno] = planMedicacaoReminders(
        item,
        now: DateTime.utc(2026, 11, 2, 14),
      );
      expect(verao.firstOccurrence, tz.TZDateTime(ny, 2026, 10, 31, 8));
      expect(verao.firstOccurrence.toUtc().hour, 12); // EDT, -04:00
      expect(inverno.firstOccurrence, tz.TZDateTime(ny, 2026, 11, 3, 8));
      expect(inverno.firstOccurrence.toUtc().hour, 13); // EST, -05:00
    });

    test('horário pulado pelo horário de verão: começa no dia seguinte, '
        'na hora certa', () {
      final ny = _zone('America/New_York');
      // 14/03/2027: 02:00 → 03:00 em Nova York; 02:30 não existe.
      final [r] = planMedicacaoReminders(
        _item('America/New_York', const [
          HorarioMedicacao(id: 1, time: '02:30'),
        ]),
        now: DateTime.utc(2027, 3, 14, 5), // 00:00 EST
      );
      expect(r.firstOccurrence, tz.TZDateTime(ny, 2027, 3, 15, 2, 30));
      expect((r.firstOccurrence.hour, r.firstOccurrence.minute), (2, 30));
    });

    test('São Paulo sem horário de verão: sempre -03:00 pelas regras', () {
      final [r] = planMedicacaoReminders(
        _item('America/Sao_Paulo', const [
          HorarioMedicacao(id: 1, time: '08:00'),
        ]),
        now: DateTime.utc(2027, 1, 10, 20),
      );
      expect(r.firstOccurrence.toUtc(), DateTime.utc(2027, 1, 11, 11));
    });
  });

  test('fuso ausente ou desconhecido: horário do aparelho', () {
    for (final timezone in [null, '', 'Marte/Olympus']) {
      final now = DateTime(2026, 10, 20, 10);
      final [r] = planMedicacaoReminders(
        _item(timezone, const [HorarioMedicacao(id: 1, time: '14:00')]),
        now: now,
      );
      expect(r.firstOccurrence, isNot(isA<tz.TZDateTime>()));
      expect(r.firstOccurrence, DateTime(2026, 10, 20, 14));
    }
  });
}
