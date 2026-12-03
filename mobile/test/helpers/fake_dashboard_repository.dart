import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/features/dashboard/data/dashboard_repository.dart';
import 'package:caresync/features/dashboard/domain/dashboard_summary.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';

/// Resposta de `care-recipients/{uuid}/today/`, com o formato exato da API.
Map<String, dynamic> dashboardJson({
  String id = PacientesMock.mariaId,
  String fullName = 'Maria da Silva Santos',
  String date = '2026-10-22',
  Map<String, dynamic>? next,
  List<Map<String, dynamic>> appointmentsToday = const [],
  int? count,
  List<Map<String, dynamic>> doses = const [],
  List<Map<String, dynamic>> meals = const [],
  List<Map<String, dynamic>> otherFoodRecords = const [],
  int goalMl = 2000,
  int consumedMl = 0,
  Map<String, dynamic>? pressure,
  Map<String, dynamic>? glucose,
  Map<String, dynamic>? temperature,
  Map<String, dynamic>? weight,
}) => {
  'date': date,
  'care_recipient': {
    'id': id,
    'full_name': fullName,
    'timezone': 'America/Sao_Paulo',
    'is_archived': false,
  },
  'appointments': {'next': next, 'today': appointmentsToday},
  'medications': {
    'count': count ?? {for (final d in doses) d['medication_id']}.length,
    'doses_total': doses.length,
    'doses_taken': doses.where((d) => d['taken'] == true).length,
    'doses': doses,
  },
  'nutrition': {
    'meals_total': meals.length,
    'meals_completed': meals.where((m) => m['completed'] == true).length,
    'meals': meals,
    'other_food_records': otherFoodRecords,
  },
  'hydration': {
    'goal_ml': goalMl,
    'consumed_ml': consumedMl,
    'remaining_ml': consumedMl >= goalMl ? 0 : goalMl - consumedMl,
    'progress_percent': goalMl <= 0
        ? 0
        : ((consumedMl * 200 + goalMl) ~/ (2 * goalMl)).clamp(0, 100),
  },
  'indicators': {
    'pressure': pressure,
    'glucose': glucose,
    'temperature': temperature,
    'weight': weight,
  },
};

Map<String, dynamic> appointmentJson({
  int id = 7,
  String date = '2026-10-22',
  String? time = '15:30',
  String doctor = 'Dr. Carlos Silva',
  String specialty = 'Cardiologia',
  String location = 'Clínica Saúde Total',
  String status = 'agendada',
  int? daysUntil,
}) => {
  'id': id,
  'date': date,
  'time': time,
  'doctor': doctor,
  'specialty': specialty,
  'location': location,
  'status': status,
  'days_until': ?daysUntil,
};

Map<String, dynamic> doseJson({
  int medicationId = 4,
  String name = 'Losartana',
  String dosage = '50mg',
  String frequency = '2x_dia',
  int? schedule = 10,
  String? time = '08:00',
  int? intakeId,
}) => {
  'medication_id': medicationId,
  'name': name,
  'dosage': dosage,
  'frequency': frequency,
  'schedule': schedule,
  'time': time,
  'taken': intakeId != null,
  'intake': intakeId == null
      ? null
      : {'id': intakeId, 'taken_at': '2026-10-22T08:05:00-03:00'},
};

Map<String, dynamic> indicatorJson({
  int id = 9,
  String measuredAt = '2026-10-22T08:30:00-03:00',
  num? value,
  num? systolic,
  num? diastolic,
  String unit = 'mmHg',
}) => {
  'id': id,
  'measured_at': measuredAt,
  'value': value,
  'systolic': systolic,
  'diastolic': diastolic,
  'unit': unit,
};

/// Maria: consulta em 2 dias, uma consulta hoje, Losartana (8h tomada, 20h
/// pendente) e Metformina (14h tomada); água e pressão registradas.
Map<String, dynamic> demoDashboardMaria() => dashboardJson(
  next: appointmentJson(
    id: 7,
    date: '2026-10-24',
    doctor: 'Dr. Silva',
    daysUntil: 2,
  ),
  appointmentsToday: [
    appointmentJson(
      id: 6,
      time: '10:00',
      doctor: 'Dra. Costa',
      status: 'realizada',
    ),
  ],
  doses: [
    doseJson(intakeId: 31),
    doseJson(
      medicationId: 5,
      name: 'Metformina',
      dosage: '850mg',
      frequency: 'diariamente',
      schedule: 12,
      time: '14:00',
      intakeId: 32,
    ),
    doseJson(schedule: 11, time: '20:00'),
  ],
  meals: [
    {
      'plan_item_id': 2,
      'name': 'Almoço',
      'meal_type': 'almoco',
      'time': '12:00',
      'completed': true,
      'food_record_id': 15,
    },
  ],
  consumedMl: 1200,
  pressure: indicatorJson(systolic: 126, diastolic: 80),
);

/// José: consulta em 15 dias, uma dose pendente de Cálcio.
Map<String, dynamic> demoDashboardJose() => dashboardJson(
  id: PacientesMock.joseId,
  fullName: 'José Pereira Lima',
  next: appointmentJson(
    id: 31,
    date: '2026-11-06',
    doctor: 'Dra. Ana Souza',
    specialty: 'Ortopedia',
    daysUntil: 15,
  ),
  doses: [
    doseJson(
      medicationId: 21,
      name: 'Cálcio + Vitamina D',
      dosage: '',
      frequency: 'diariamente',
      schedule: 40,
      time: '12:00',
    ),
  ],
  goalMl: 1500,
  consumedMl: 600,
);

/// [DashboardRepository] em memória: a resposta de `today/` de cada pessoa
/// ([pessoas], JSON da API, editável pelo teste). Pessoa ausente: 404.
class FakeDashboardRepository implements DashboardRepository {
  FakeDashboardRepository({Map<String, Map<String, dynamic>>? pessoas})
    : pessoas = pessoas ?? {};

  /// Maria e José de demonstração; outras pessoas: resumo vazio.
  FakeDashboardRepository.demo()
    : pessoas = {
        PacientesMock.mariaId: demoDashboardMaria(),
        PacientesMock.joseId: demoDashboardJose(),
      },
      _vazioParaOutras = true;

  final Map<String, Map<String, dynamic>> pessoas;
  bool _vazioParaOutras = false;

  /// Pedidos feitos, na ordem (`today <pessoa>`).
  final calls = <String>[];

  /// Chamado antes de responder (para atrasar ou falhar).
  Future<void> Function(String pacienteId)? onToday;

  @override
  Future<DashboardSummary> today(String pacienteId) async {
    calls.add('today $pacienteId');
    await onToday?.call(pacienteId);
    final json =
        pessoas[pacienteId] ??
        (_vazioParaOutras
            ? dashboardJson(id: pacienteId, fullName: 'Pessoa')
            : throw const NotFoundException());
    return DashboardSummary.fromJson(json);
  }
}
