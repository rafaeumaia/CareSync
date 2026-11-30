import '../../pacientes/data/paciente_repository.dart';
import '../domain/dashboard_summary.dart';

/// Contrato de acesso aos dados do Dashboard.
///
/// Hoje implementado em memória por [MockDashboardRepository]; a
/// implementação definitiva consumirá a API Django (CLAUDE.md), sem banco
/// local como fonte principal.
abstract interface class DashboardRepository {
  Future<DashboardSummary> fetchSummary();
}

/// Dados fixos do protótipo Figma Make (`Dashboard.tsx` e o `Header` que
/// ele usa), por pessoa cuidada: os do protótipo para a Maria, outros para o
/// José e nenhuma tarefa para pessoas novas.
class MockDashboardRepository implements DashboardRepository {
  const MockDashboardRepository({this.pacienteId = PacientesMock.mariaId});

  final String pacienteId;

  static const summaryJose = DashboardSummary(
    userName: 'Gustavo Werneck',
    notificationCount: 3,
    daysUntilNextAppointment: 15,
    medicationsToday: 2,
    tasks: [
      DashboardTask(
        id: 1,
        title: 'Cálcio + Vitamina D',
        timeLabel: '12:00',
        type: DashboardTaskType.medication,
        done: false,
      ),
      DashboardTask(
        id: 2,
        title: 'Medir pressão',
        timeLabel: 'Manhã',
        type: DashboardTaskType.health,
        done: true,
      ),
    ],
  );

  static const summaryVazio = DashboardSummary(
    userName: 'Gustavo Werneck',
    notificationCount: 3,
    daysUntilNextAppointment: null,
    medicationsToday: 0,
    tasks: [],
  );

  static const summary = DashboardSummary(
    userName: 'Gustavo Werneck',
    notificationCount: 3,
    daysUntilNextAppointment: 2,
    medicationsToday: 3,
    tasks: [
      DashboardTask(
        id: 1,
        title: 'Losartana 50mg',
        timeLabel: '14:00',
        type: DashboardTaskType.medication,
        done: true,
      ),
      DashboardTask(
        id: 2,
        title: 'Consulta – Dr. Silva',
        timeLabel: '15:30',
        type: DashboardTaskType.appointment,
        done: false,
      ),
      DashboardTask(
        id: 3,
        title: 'Medir pressão',
        timeLabel: 'Manhã',
        type: DashboardTaskType.health,
        done: false,
      ),
    ],
  );

  @override
  Future<DashboardSummary> fetchSummary() async => switch (pacienteId) {
    PacientesMock.mariaId => summary,
    PacientesMock.joseId => summaryJose,
    _ => summaryVazio,
  };
}
