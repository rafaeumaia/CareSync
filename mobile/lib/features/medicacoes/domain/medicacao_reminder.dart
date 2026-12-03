import 'medicacao.dart';

/// Recorrência de um lembrete de medicação.
enum ReminderRecurrence { daily, weekly }

/// Lembrete local de um horário de medicação, já calculado.
class MedicacaoReminder {
  const MedicacaoReminder({
    required this.notificationId,
    required this.title,
    required this.body,
    required this.firstOccurrence,
    required this.recurrence,
    required this.payload,
  });

  /// Identificador da notificação no aparelho (inteiro de 31 bits).
  final int notificationId;
  final String title;
  final String body;

  /// Próximo disparo, em horário local do aparelho.
  final DateTime firstOccurrence;
  final ReminderRecurrence recurrence;

  /// Identifica medicamento e horário de origem
  /// (`medicacao:{medicamento}:{horário}`).
  final String payload;
}

/// Prefixo do `payload` das notificações de medicação.
const medicacaoReminderPayloadPrefix = 'medicacao:';

/// Prefixo do `payload` dos lembretes do medicamento [medicacaoId].
String medicacaoReminderPayloadPrefixFor(int medicacaoId) =>
    '$medicacaoReminderPayloadPrefix$medicacaoId:';

/// Id da notificação de um horário: o id do horário na API (único no
/// servidor para todas as contas, pessoas e medicamentos), limitado a 31
/// bits (o Android exige um `int` de 32 bits com sinal). Estável entre
/// sincronizações e execuções do app.
int medicacaoNotificationId(int scheduleId) => scheduleId & 0x7FFFFFFF;

/// Lembretes de [item] a partir de [now], um por horário:
/// - horário sem dia da semana: todo dia (diariamente, 2x e 3x ao dia);
/// - horário com dia da semana (semanalmente): toda semana, naquele dia
///   (1 = segunda ... 7 = domingo, como na API);
/// - "Quando necessário", medicamento desativado ou horário inválido: sem
///   lembrete.
List<MedicacaoReminder> planMedicacaoReminders(
  MedicacaoDaConta item, {
  required DateTime now,
}) {
  final medicacao = item.medicacao;
  if (!medicacao.isActive || medicacao.frequency.isAsNeeded) return const [];
  return [
    for (final schedule in medicacao.schedules)
      ?_planSchedule(item, schedule, now),
  ];
}

MedicacaoReminder? _planSchedule(
  MedicacaoDaConta item,
  HorarioMedicacao schedule,
  DateTime now,
) {
  final scheduleId = schedule.id;
  final time = _parseTime(schedule.time);
  if (scheduleId == null || time == null) return null;
  final weekday = schedule.weekday;
  final recurrence = weekday == null
      ? ReminderRecurrence.daily
      : ReminderRecurrence.weekly;

  var next = DateTime(now.year, now.month, now.day, time.hour, time.minute);
  if (weekday != null) {
    final daysAhead = (weekday - next.weekday) % 7;
    next = DateTime(
      next.year,
      next.month,
      next.day + daysAhead,
      time.hour,
      time.minute,
    );
  }
  if (!next.isAfter(now)) {
    final step = weekday == null ? 1 : 7;
    next = DateTime(
      next.year,
      next.month,
      next.day + step,
      time.hour,
      time.minute,
    );
  }

  final medicacao = item.medicacao;
  final pessoa = item.pacienteName.trim();
  return MedicacaoReminder(
    notificationId: medicacaoNotificationId(scheduleId),
    title: 'Hora de tomar ${medicacao.name}',
    body: [
      '${medicacao.name} ${medicacao.dosage}',
      schedule.label,
      medicacao.frequency.label,
      if (pessoa.isNotEmpty) pessoa,
    ].join(' · '),
    firstOccurrence: next,
    recurrence: recurrence,
    payload: '${medicacaoReminderPayloadPrefixFor(medicacao.id)}$scheduleId',
  );
}

({int hour, int minute})? _parseTime(String value) {
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value.trim());
  if (match == null) return null;
  final hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  if (hour > 23 || minute > 59) return null;
  return (hour: hour, minute: minute);
}
