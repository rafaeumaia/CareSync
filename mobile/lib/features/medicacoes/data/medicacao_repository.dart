import '../../../core/api/api_client.dart';
import '../domain/medicacao.dart';

/// Contrato de acesso aos medicamentos de uma pessoa cuidada e às doses.
///
/// [pacienteId] é sempre o id (UUID em texto) da pessoa ativa; ids de
/// medicamento, horário e tomada são inteiros. Falhas chegam como
/// `ApiException`.
abstract interface class MedicacaoRepository {
  /// Medicamentos ativos da pessoa, com os horários, na ordem da API.
  Future<List<Medicacao>> list(String pacienteId);

  /// Doses de hoje (no fuso da pessoa) dos medicamentos ativos.
  Future<DosesDeHoje> today(String pacienteId);

  /// Cadastra o medicamento já com os horários (uma transação na API).
  Future<Medicacao> create(String pacienteId, MedicacaoDraft draft);

  /// Altera só [fields] (`name`, `dosage`, `frequency`).
  Future<Medicacao> update(
    String pacienteId,
    int medicacaoId,
    Map<String, dynamic> fields,
  );

  Future<HorarioMedicacao> addSchedule(
    String pacienteId,
    int medicacaoId,
    HorarioMedicacao schedule,
  );

  /// Remove o horário (o histórico de tomadas dele é mantido pela API).
  Future<void> removeSchedule(String pacienteId, int medicacaoId, int id);

  /// Desativa: a API não apaga o medicamento (`is_active=false`), mantendo
  /// horários e histórico de tomadas.
  Future<void> deactivate(String pacienteId, int medicacaoId);

  /// Marca a dose de hoje como tomada: do horário [scheduleId], ou a dose
  /// sem horário (nulo). Repetir devolve a mesma tomada (idempotente).
  Future<TomadaMedicacao> markTaken(
    String pacienteId,
    int medicacaoId, {
    int? scheduleId,
  });

  /// Desfaz a tomada [intakeId] (a dose volta a pendente).
  Future<void> undoTaken(String pacienteId, int medicacaoId, int intakeId);

  /// Medicamentos ativos de todas as pessoas cuidadas da conta, para os
  /// lembretes locais.
  Future<List<MedicacaoDaConta>> listForAccount();
}

/// Medicamentos pela API Django
/// (`care-recipients/{pacienteId}/medications/` e `me/medications/`).
class ApiMedicacaoRepository implements MedicacaoRepository {
  const ApiMedicacaoRepository(this._client);

  final ApiClient _client;

  static String _list(String pacienteId) =>
      'care-recipients/$pacienteId/medications/';
  static String _detail(String pacienteId, int id) =>
      '${_list(pacienteId)}$id/';
  static String _schedules(String pacienteId, int id) =>
      '${_detail(pacienteId, id)}schedules/';
  static String _intakes(String pacienteId, int id) =>
      '${_detail(pacienteId, id)}intakes/';

  static Medicacao _medicacao(dynamic json) =>
      Medicacao.fromJson(json as Map<String, dynamic>);

  @override
  Future<List<Medicacao>> list(String pacienteId) async => [
    for (final item in await _client.get(_list(pacienteId)) as List)
      _medicacao(item),
  ];

  @override
  Future<DosesDeHoje> today(String pacienteId) async => DosesDeHoje.fromJson(
    await _client.get('${_list(pacienteId)}today/') as Map<String, dynamic>,
  );

  @override
  Future<Medicacao> create(String pacienteId, MedicacaoDraft draft) async =>
      _medicacao(await _client.post(_list(pacienteId), data: draft.toJson()));

  @override
  Future<Medicacao> update(
    String pacienteId,
    int medicacaoId,
    Map<String, dynamic> fields,
  ) async => _medicacao(
    await _client.patch(_detail(pacienteId, medicacaoId), data: fields),
  );

  @override
  Future<HorarioMedicacao> addSchedule(
    String pacienteId,
    int medicacaoId,
    HorarioMedicacao schedule,
  ) async => HorarioMedicacao.fromJson(
    await _client.post(
      _schedules(pacienteId, medicacaoId),
      data: schedule.toJson(),
    ) as Map<String, dynamic>,
  );

  @override
  Future<void> removeSchedule(String pacienteId, int medicacaoId, int id) =>
      _client.delete('${_schedules(pacienteId, medicacaoId)}$id/');

  @override
  Future<void> deactivate(String pacienteId, int medicacaoId) =>
      _client.delete(_detail(pacienteId, medicacaoId));

  @override
  Future<TomadaMedicacao> markTaken(
    String pacienteId,
    int medicacaoId, {
    int? scheduleId,
  }) async => TomadaMedicacao.fromJson(
    await _client.post(
      _intakes(pacienteId, medicacaoId),
      data: {'schedule': ?scheduleId},
    ) as Map<String, dynamic>,
  );

  @override
  Future<void> undoTaken(String pacienteId, int medicacaoId, int intakeId) =>
      _client.delete('${_intakes(pacienteId, medicacaoId)}$intakeId/');

  @override
  Future<List<MedicacaoDaConta>> listForAccount() async => [
    for (final item in await _client.get('me/medications/') as List)
      MedicacaoDaConta.fromJson(item as Map<String, dynamic>),
  ];
}
