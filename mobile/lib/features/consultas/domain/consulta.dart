import '../../pacientes/domain/paciente.dart' show formatApiDate;

/// Situação de uma consulta (a mesma da API: `agendada`, `realizada`,
/// `cancelada`). É independente da data: uma consulta futura cancelada
/// continua em "Próximas", com o selo "Cancelada".
enum ConsultaStatus {
  agendada('Agendada'),
  realizada('Realizada'),
  cancelada('Cancelada');

  const ConsultaStatus(this.label);

  final String label;

  /// Valor na API (o próprio nome: `agendada`, `realizada`, `cancelada`).
  String get apiValue => name;

  /// Situação vinda da API. Valor fora do contrato é erro (não há situação
  /// "padrão" inventada pelo app).
  static ConsultaStatus fromApi(String value) => values.firstWhere(
    (s) => s.apiValue == value,
    orElse: () => throw const FormatException('Situação de consulta inválida.'),
  );
}

/// Consulta médica (`Appointment` da API Django), com os campos do
/// formulário "Nova Consulta" do protótipo.
class Consulta {
  const Consulta({
    required this.id,
    required this.doctor,
    required this.specialty,
    required this.date,
    required this.time,
    required this.location,
    this.notes,
    this.status = ConsultaStatus.agendada,
  });

  /// Consulta da API. `time` nulo vira `''` (sem horário) e `notes` vazio
  /// vira nulo (o card não mostra o quadro "💡"), como no protótipo.
  factory Consulta.fromJson(Map<String, dynamic> json) {
    final notes = json['notes'] as String? ?? '';
    return Consulta(
      id: json['id'] as int,
      doctor: json['doctor'] as String? ?? '',
      specialty: json['specialty'] as String? ?? '',
      date: _parseApiDate(json['date'] as String),
      time: json['time'] as String? ?? '',
      location: json['location'] as String? ?? '',
      notes: notes.isEmpty ? null : notes,
      status: ConsultaStatus.fromApi(json['status'] as String),
    );
  }

  final int id;
  final String doctor;
  final String specialty;

  /// Dia da consulta (sem horário).
  final DateTime date;

  /// Horário no formato `HH:mm`; pode ser vazio, como no protótipo.
  final String time;
  final String location;
  final String? notes;
  final ConsultaStatus status;

  /// A consulta é "próxima" a partir do próprio dia: consultas de hoje
  /// ainda aparecem em "Próximas". Só a data conta, não a situação.
  ///
  /// É a regra do filtro `upcoming` da API; o app só a usa para posicionar
  /// na hora uma consulta recém-salva (a lista é confirmada pela API logo
  /// depois) e nos relatórios.
  bool isUpcoming(DateTime today) => !DateTime(
    date.year,
    date.month,
    date.day,
  ).isBefore(DateTime(today.year, today.month, today.day));

  Consulta copyWith({ConsultaStatus? status}) => Consulta(
    id: id,
    doctor: doctor,
    specialty: specialty,
    date: date,
    time: time,
    location: location,
    notes: notes,
    status: status ?? this.status,
  );
}

/// Ordem da API: data, horário (sem horário por último) e id.
int compareConsultas(Consulta a, Consulta b) {
  final byDate = a.date.compareTo(b.date);
  if (byDate != 0) return byDate;
  if (a.time != b.time) {
    if (a.time.isEmpty) return 1;
    if (b.time.isEmpty) return -1;
    return a.time.compareTo(b.time);
  }
  return a.id.compareTo(b.id);
}

/// Dados preenchidos no formulário de consulta, tanto em "Nova Consulta"
/// quanto em "Editar Consulta".
class ConsultaDraft {
  const ConsultaDraft({
    required this.doctor,
    required this.specialty,
    required this.date,
    required this.time,
    required this.location,
    required this.notes,
  });

  final String doctor;
  final String specialty;
  final DateTime date;

  /// `HH:mm`, ou vazio (sem horário).
  final String time;
  final String location;
  final String notes;

  /// Corpo do `POST`: só os campos do formulário (a situação começa
  /// "agendada" no servidor; pessoa, autor e datas de controle também são
  /// do servidor). Sem horário, o campo não é enviado.
  Map<String, dynamic> toJson() => {
    'doctor': doctor,
    'specialty': specialty,
    'date': formatApiDate(date),
    if (time.isNotEmpty) 'time': time,
    'location': location,
    'notes': notes,
  };
}

/// Alteração parcial de uma consulta (corpo do `PATCH`): só os campos que
/// mudaram.
class ConsultaPatch {
  const ConsultaPatch._(this.fields);

  /// Os campos do formulário que diferem de [original]. Horário removido é
  /// enviado como `null`. A situação nunca entra (é mantida pelo servidor).
  factory ConsultaPatch.between(Consulta original, ConsultaDraft draft) {
    final originalNotes = original.notes ?? '';
    return ConsultaPatch._({
      if (draft.doctor != original.doctor) 'doctor': draft.doctor,
      if (draft.specialty != original.specialty) 'specialty': draft.specialty,
      if (formatApiDate(draft.date) != formatApiDate(original.date))
        'date': formatApiDate(draft.date),
      if (draft.time != original.time)
        'time': draft.time.isEmpty ? null : draft.time,
      if (draft.location != original.location) 'location': draft.location,
      if (draft.notes != originalNotes) 'notes': draft.notes,
    });
  }

  /// Só a situação.
  factory ConsultaPatch.status(ConsultaStatus status) =>
      ConsultaPatch._({'status': status.apiValue});

  final Map<String, dynamic> fields;

  bool get isEmpty => fields.isEmpty;
}

DateTime _parseApiDate(String value) {
  final parts = value.split('-').map(int.parse).toList();
  return DateTime(parts[0], parts[1], parts[2]);
}
