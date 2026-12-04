import 'package:timezone/timezone.dart' as tz;

import '../../../core/notifications/time_zones.dart';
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

  /// Próximo disparo: um `tz.TZDateTime` no fuso da pessoa cuidada; sem
  /// fuso válido, um `DateTime` no horário local do aparelho.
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

/// Lembretes de [item] a partir do instante [now], um por horário:
/// - horário sem dia da semana: todo dia (diariamente, 2x e 3x ao dia);
/// - horário com dia da semana (semanalmente): toda semana, naquele dia
///   (1 = segunda ... 7 = domingo, como na API);
/// - "Quando necessário", medicamento desativado ou horário inválido: sem
///   lembrete.
///
/// Os horários são do fuso da pessoa ([MedicacaoDaConta.pacienteTimezone],
/// regras IANA com horário de verão, nunca um deslocamento fixo): 08:00 em
/// `America/Sao_Paulo` é 08:00 lá, mesmo com o aparelho em outro fuso. Sem
/// fuso conhecido, vale o horário do aparelho.
List<MedicacaoReminder> planMedicacaoReminders(
  MedicacaoDaConta item, {
  required DateTime now,
}) {
  final medicacao = item.medicacao;
  if (!medicacao.isActive || medicacao.frequency.isAsNeeded) return const [];
  final zone = _Zone(timeZoneLocation(item.pacienteTimezone));
  return [
    for (final schedule in medicacao.schedules)
      ?_planSchedule(item, schedule, now, zone),
  ];
}

/// Datas e horários de parede num fuso (ou no do aparelho, sem fuso).
class _Zone {
  const _Zone(this.location);

  final tz.Location? location;

  DateTime wallClockOf(DateTime instant) => switch (location) {
    final l? => tz.TZDateTime.from(instant, l),
    null => instant.toLocal(),
  };

  DateTime at(DateTime day, int hour, int minute) => switch (location) {
    final l? => tz.TZDateTime(l, day.year, day.month, day.day, hour, minute),
    null => DateTime(day.year, day.month, day.day, hour, minute),
  };
}

MedicacaoReminder? _planSchedule(
  MedicacaoDaConta item,
  HorarioMedicacao schedule,
  DateTime now,
  _Zone zone,
) {
  final scheduleId = schedule.id;
  final time = _parseTime(schedule.time);
  if (scheduleId == null || time == null) return null;
  final weekday = schedule.weekday;
  final recurrence = weekday == null
      ? ReminderRecurrence.daily
      : ReminderRecurrence.weekly;
  final step = weekday == null ? 1 : 7;

  // Contas de calendário em UTC (sem horário de verão no meio): só o dia.
  final local = zone.wallClockOf(now);
  var day = DateTime.utc(local.year, local.month, local.day);
  if (weekday != null) {
    day = day.add(Duration(days: (weekday - day.weekday) % 7));
  }
  DateTime next() => zone.at(day, time.hour, time.minute);
  // Já passou, ou o horário não existe nesse dia (pulado pelo horário de
  // verão): o próximo dia/semana — a repetição usa a hora do primeiro.
  for (var i = 0; i < 3; i++) {
    final candidate = next();
    final exists =
        candidate.hour == time.hour && candidate.minute == time.minute;
    if (exists && candidate.isAfter(now)) break;
    day = day.add(Duration(days: step));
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
    firstOccurrence: next(),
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
