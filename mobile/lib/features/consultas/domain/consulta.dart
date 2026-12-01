/// Situação de uma consulta (a mesma da API: `agendada`, `realizada`,
/// `cancelada`). É independente da data: uma consulta futura cancelada
/// continua em "Próximas", com o selo "Cancelada".
enum ConsultaStatus {
  agendada('Agendada'),
  realizada('Realizada'),
  cancelada('Cancelada');

  const ConsultaStatus(this.label);

  final String label;
}

/// Consulta médica (PROJECT_SPEC.md, seção 12 — entidade `Consulta`), com
/// os campos do formulário "Nova Consulta" do protótipo.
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
  final String time;
  final String location;
  final String notes;
}
