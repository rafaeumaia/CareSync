import '../../../core/api/api_client.dart';
import '../domain/dashboard_summary.dart';

/// Resumo de hoje do Início de uma pessoa cuidada ([pacienteId] é o UUID
/// dela na API).
abstract interface class DashboardRepository {
  Future<DashboardSummary> today(String pacienteId);
}

/// [DashboardRepository] pela API Django:
/// `GET care-recipients/{uuid}/today/` (uma chamada para todas as áreas).
class ApiDashboardRepository implements DashboardRepository {
  const ApiDashboardRepository(this._client);

  final ApiClient _client;

  @override
  Future<DashboardSummary> today(String pacienteId) async =>
      DashboardSummary.fromJson(
        await _client.get('care-recipients/$pacienteId/today/')
            as Map<String, dynamic>,
      );
}
