/// Frequência de um medicamento, com os valores da API (`frequency`) e os
/// rótulos do campo "Frequência" do protótipo, na mesma ordem.
///
/// A frequência descreve a recorrência; os horários concretos estão sempre
/// em [Medicacao.schedules] (a API não impõe uma quantidade de horários).
enum FrequenciaMedicacao {
  diariamente('diariamente', 'Diariamente', timeSlots: 1),
  duasVezesAoDia('2x_dia', '2x ao dia', timeSlots: 2),
  tresVezesAoDia('3x_dia', '3x ao dia', timeSlots: 3),
  semanalmente('semanalmente', 'Semanalmente', timeSlots: 1),
  quandoNecessario('quando_necessario', 'Quando necessário', timeSlots: 1);

  const FrequenciaMedicacao(
    this.apiValue,
    this.label, {
    required this.timeSlots,
  });

  final String apiValue;
  final String label;

  /// Quantos campos "Horário" o formulário mostra para esta frequência.
  final int timeSlots;

  /// Horários com dia da semana (só "Semanalmente", como na API).
  bool get isWeekly => this == semanalmente;

  /// "Quando necessário": horário opcional e sem lembrete recorrente.
  bool get isAsNeeded => this == quandoNecessario;

  /// Frequência da API. Valor fora do contrato é erro (nunca vira uma
  /// frequência padrão).
  static FrequenciaMedicacao fromApi(String value) => values.firstWhere(
    (f) => f.apiValue == value,
    orElse: () =>
        throw const FormatException('Frequência de medicamento inválida.'),
  );

  /// Frequência do rótulo mostrado no formulário.
  static FrequenciaMedicacao fromLabel(String label) =>
      values.firstWhere((f) => f.label == label);
}

/// Rótulos curtos dos dias da semana (1 = segunda ... 7 = domingo, como o
/// `DateTime.weekday` e a API).
const diasDaSemanaCurtos = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
const diasDaSemana = [
  'Segunda-feira',
  'Terça-feira',
  'Quarta-feira',
  'Quinta-feira',
  'Sexta-feira',
  'Sábado',
  'Domingo',
];

/// Horário de um medicamento (`MedicationSchedule` da API). Sem [weekday],
/// todo dia; com [weekday] (1 = segunda ... 7 = domingo), só naquele dia
/// (medicamentos "Semanalmente").
class HorarioMedicacao {
  const HorarioMedicacao({this.id, this.weekday, required this.time});

  factory HorarioMedicacao.fromJson(Map<String, dynamic> json) {
    final weekday = json['weekday'] as int?;
    if (weekday != null && (weekday < 1 || weekday > 7)) {
      throw const FormatException('Dia da semana inválido.');
    }
    return HorarioMedicacao(
      id: json['id'] as int,
      weekday: weekday,
      time: json['time'] as String,
    );
  }

  /// Id na API (nulo antes de ser salvo).
  final int? id;
  final int? weekday;

  /// `HH:mm`.
  final String time;

  /// Identifica o horário dentro do medicamento (a API não deixa repetir).
  ({int? weekday, String time}) get key => (weekday: weekday, time: time);

  /// "08:00" ou, nos semanais, "Seg 08:00".
  String get label =>
      weekday == null ? time : '${diasDaSemanaCurtos[weekday! - 1]} $time';

  Map<String, dynamic> toJson() => {
    if (weekday != null) 'weekday': weekday,
    'time': time,
  };
}

/// Ordem da API: diários primeiro, depois por dia da semana e horário.
int compareHorarios(HorarioMedicacao a, HorarioMedicacao b) {
  final byDay = (a.weekday ?? 0).compareTo(b.weekday ?? 0);
  return byDay != 0 ? byDay : a.time.compareTo(b.time);
}

/// Medicamento (`Medication` da API) com os horários.
class Medicacao {
  const Medicacao({
    required this.id,
    required this.name,
    required this.dosage,
    required this.frequency,
    this.isActive = true,
    this.schedules = const [],
  });

  factory Medicacao.fromJson(Map<String, dynamic> json) => Medicacao(
    id: json['id'] as int,
    name: json['name'] as String,
    dosage: json['dosage'] as String,
    frequency: FrequenciaMedicacao.fromApi(json['frequency'] as String),
    isActive: json['is_active'] as bool? ?? true,
    schedules: [
      for (final s in json['schedules'] as List? ?? const [])
        HorarioMedicacao.fromJson(s as Map<String, dynamic>),
    ]..sort(compareHorarios),
  );

  final int id;
  final String name;
  final String dosage;
  final FrequenciaMedicacao frequency;
  final bool isActive;
  final List<HorarioMedicacao> schedules;
}

/// Uma dose tomada (`MedicationIntake` da API). Existir é "tomada";
/// desfazer apaga o registro.
class TomadaMedicacao {
  const TomadaMedicacao({
    required this.id,
    required this.medicationId,
    required this.date,
    this.scheduleId,
    this.scheduledTime,
    this.takenAt,
  });

  factory TomadaMedicacao.fromJson(Map<String, dynamic> json) =>
      TomadaMedicacao(
        id: json['id'] as int,
        medicationId: json['medication'] as int,
        scheduleId: json['schedule'] as int?,
        date: _parseApiDate(json['date'] as String),
        scheduledTime: json['scheduled_time'] as String?,
        takenAt: switch (json['taken_at']) {
          final String value => DateTime.parse(value),
          _ => null,
        },
      );

  final int id;
  final int medicationId;

  /// Horário de origem (nulo se removido ou se a dose é sem horário).
  final int? scheduleId;

  /// Dia da dose, no fuso da pessoa cuidada.
  final DateTime date;

  /// Cópia do horário previsto (`HH:mm`; nula = dose sem horário).
  final String? scheduledTime;
  final DateTime? takenAt;
}

/// Uma dose de hoje (endpoint `today` da API): o horário e, se tomada, o
/// registro. Cada dose tem o próprio estado; um medicamento 2x ao dia tem
/// duas doses independentes.
class DoseMedicacao {
  const DoseMedicacao({this.scheduleId, this.time, this.intake});

  factory DoseMedicacao.fromJson(Map<String, dynamic> json) {
    final intake = json['intake'];
    return DoseMedicacao(
      scheduleId: json['schedule'] as int?,
      time: json['time'] as String?,
      intake: intake == null
          ? null
          : TomadaMedicacao.fromJson(intake as Map<String, dynamic>),
    );
  }

  /// Horário de origem (nulo: dose sem horário).
  final int? scheduleId;

  /// `HH:mm` (nulo: dose sem horário).
  final String? time;
  final TomadaMedicacao? intake;

  bool get taken => intake != null;

  /// Identifica a dose no dia (horário previsto, como a API).
  String get key => time ?? 'sem-horario';

  bool sameDose(DoseMedicacao other) => key == other.key;

  DoseMedicacao withIntake(TomadaMedicacao? intake) =>
      DoseMedicacao(scheduleId: scheduleId, time: time, intake: intake);
}

/// Doses de hoje dos medicamentos ativos (endpoint `today`). [date] é
/// "hoje" no fuso da pessoa cuidada, decidido pela API.
class DosesDeHoje {
  const DosesDeHoje({required this.date, required this.byMedication});

  factory DosesDeHoje.fromJson(Map<String, dynamic> json) => DosesDeHoje(
    date: _parseApiDate(json['date'] as String),
    byMedication: {
      for (final m in json['medications'] as List)
        (m as Map<String, dynamic>)['id'] as int: [
          for (final d in m['doses'] as List)
            DoseMedicacao.fromJson(d as Map<String, dynamic>),
        ],
    },
  );

  final DateTime date;
  final Map<int, List<DoseMedicacao>> byMedication;
}

/// Medicamento de qualquer pessoa cuidada da conta (`me/medications/`), para
/// sincronizar os lembretes locais.
class MedicacaoDaConta {
  const MedicacaoDaConta({
    required this.pacienteId,
    required this.pacienteName,
    required this.medicacao,
    this.pacienteTimezone,
  });

  factory MedicacaoDaConta.fromJson(Map<String, dynamic> json) {
    final recipient = json['care_recipient'] as Map<String, dynamic>;
    return MedicacaoDaConta(
      pacienteId: recipient['id'] as String,
      pacienteName: recipient['full_name'] as String? ?? '',
      pacienteTimezone: recipient['timezone'] as String?,
      medicacao: Medicacao.fromJson(json),
    );
  }

  final String pacienteId;
  final String pacienteName;

  /// Fuso IANA da pessoa (`care_recipient.timezone`): os horários dos
  /// medicamentos são nesse fuso.
  final String? pacienteTimezone;
  final Medicacao medicacao;
}

/// Dados do formulário "Adicionar Medicação" / "Editar Medicação".
class MedicacaoDraft {
  const MedicacaoDraft({
    required this.name,
    required this.dosage,
    required this.frequency,
    this.schedules = const [],
  });

  final String name;
  final String dosage;
  final FrequenciaMedicacao frequency;

  /// Horários desejados (sem id).
  final List<HorarioMedicacao> schedules;

  /// Corpo do `POST` (horários aninhados: a API cria tudo numa transação).
  Map<String, dynamic> toJson() => {
    'name': name,
    'dosage': dosage,
    'frequency': frequency.apiValue,
    'schedules': [for (final s in schedules) s.toJson()],
  };
}

/// Opções do campo "Frequência", na ordem do protótipo.
final frequenciasMedicacao = [
  for (final f in FrequenciaMedicacao.values) f.label,
];

DateTime _parseApiDate(String value) {
  final parts = value.split('-').map(int.parse).toList();
  return DateTime(parts[0], parts[1], parts[2]);
}
