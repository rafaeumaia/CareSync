import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/features/medicacoes/domain/medicacao.dart';
import 'package:caresync/features/medicacoes/domain/medicacao_reminder.dart';

MedicacaoDaConta _item({
  int id = 7,
  FrequenciaMedicacao frequency = FrequenciaMedicacao.diariamente,
  List<HorarioMedicacao> schedules = const [
    HorarioMedicacao(id: 70, time: '14:00'),
  ],
  bool isActive = true,
  String pessoa = 'Maria da Silva Santos',
}) => MedicacaoDaConta(
  pacienteId: 'maria',
  pacienteName: pessoa,
  medicacao: Medicacao(
    id: id,
    name: 'Metformina',
    dosage: '850mg',
    frequency: frequency,
    isActive: isActive,
    schedules: schedules,
  ),
);

void main() {
  // Terça-feira, 20/10/2026, 10:00.
  final now = DateTime(2026, 10, 20, 10);

  test('60 diário: hoje se o horário ainda não passou, senão amanhã', () {
    final [today, tomorrow, exact] = planMedicacaoReminders(
      _item(
        schedules: const [
          HorarioMedicacao(id: 1, time: '14:00'),
          HorarioMedicacao(id: 2, time: '08:00'),
          HorarioMedicacao(id: 3, time: '10:00'),
        ],
      ),
      now: now,
    );
    expect(today.recurrence, ReminderRecurrence.daily);
    expect(today.firstOccurrence, DateTime(2026, 10, 20, 14));
    expect(tomorrow.firstOccurrence, DateTime(2026, 10, 21, 8));
    // Exatamente agora também vai para amanhã.
    expect(exact.firstOccurrence, DateTime(2026, 10, 21, 10));
  });

  test('61-62 2x e 3x ao dia: um lembrete diário por horário', () {
    final twice = planMedicacaoReminders(
      _item(
        frequency: FrequenciaMedicacao.duasVezesAoDia,
        schedules: const [
          HorarioMedicacao(id: 21, time: '08:00'),
          HorarioMedicacao(id: 22, time: '20:00'),
        ],
      ),
      now: now,
    );
    expect(twice.map((r) => r.notificationId), [21, 22]);
    expect(twice.map((r) => r.recurrence).toSet(), {ReminderRecurrence.daily});
    expect(twice.map((r) => r.firstOccurrence), [
      DateTime(2026, 10, 21, 8),
      DateTime(2026, 10, 20, 20),
    ]);

    final thrice = planMedicacaoReminders(
      _item(
        frequency: FrequenciaMedicacao.tresVezesAoDia,
        schedules: const [
          HorarioMedicacao(id: 31, time: '08:00'),
          HorarioMedicacao(id: 32, time: '14:00'),
          HorarioMedicacao(id: 33, time: '20:00'),
        ],
      ),
      now: now,
    );
    expect(thrice.map((r) => r.notificationId), [31, 32, 33]);
  });

  test('63 semanal: no dia da semana do horário (API), não do cadastro', () {
    final reminders = planMedicacaoReminders(
      _item(
        frequency: FrequenciaMedicacao.semanalmente,
        schedules: const [
          // Segunda: próxima segunda, 26/10.
          HorarioMedicacao(id: 41, weekday: 1, time: '14:00'),
          // Terça (hoje), horário por vir: hoje.
          HorarioMedicacao(id: 42, weekday: 2, time: '14:00'),
          // Terça, horário já passou: terça que vem.
          HorarioMedicacao(id: 43, weekday: 2, time: '08:00'),
          // Domingo.
          HorarioMedicacao(id: 44, weekday: 7, time: '09:00'),
        ],
      ),
      now: now,
    );
    expect(reminders.map((r) => r.recurrence).toSet(), {
      ReminderRecurrence.weekly,
    });
    expect(reminders.map((r) => r.firstOccurrence), [
      DateTime(2026, 10, 26, 14),
      DateTime(2026, 10, 20, 14),
      DateTime(2026, 10, 27, 8),
      DateTime(2026, 10, 25, 9),
    ]);
    expect(reminders.last.firstOccurrence.weekday, DateTime.sunday);
  });

  test('64 quando necessário, desativado, sem horário e horário inválido', () {
    expect(
      planMedicacaoReminders(
        _item(frequency: FrequenciaMedicacao.quandoNecessario),
        now: now,
      ),
      isEmpty,
    );
    expect(
      planMedicacaoReminders(
        _item(frequency: FrequenciaMedicacao.quandoNecessario, schedules: []),
        now: now,
      ),
      isEmpty,
    );
    expect(planMedicacaoReminders(_item(isActive: false), now: now), isEmpty);
    expect(planMedicacaoReminders(_item(schedules: []), now: now), isEmpty);
    for (final t in ['', '25:00', '12:60', 'abc']) {
      expect(
        planMedicacaoReminders(
          _item(schedules: [HorarioMedicacao(id: 1, time: t)]),
          now: now,
        ),
        isEmpty,
        reason: t,
      );
    }
  });

  test('68 identifica medicamento, horário e pessoa; ids estáveis', () {
    final [r] = planMedicacaoReminders(_item(id: 7), now: now);
    expect(r.title, 'Hora de tomar Metformina');
    expect(
      r.body,
      'Metformina 850mg · 14:00 · Diariamente · Maria da Silva Santos',
    );
    expect(r.notificationId, 70); // id do horário na API
    expect(r.payload, 'medicacao:7:70');

    // Recalcular em outro momento dá o mesmo id.
    final [again] = planMedicacaoReminders(
      _item(id: 7),
      now: now.add(const Duration(days: 3)),
    );
    expect(again.notificationId, r.notificationId);

    // Ids grandes viram ids de 31 bits, de forma estável.
    const big = 0x1234567890;
    expect(medicacaoNotificationId(big), inInclusiveRange(0, 0x7FFFFFFF));
    expect(medicacaoNotificationId(big), medicacaoNotificationId(big));
  });
}
