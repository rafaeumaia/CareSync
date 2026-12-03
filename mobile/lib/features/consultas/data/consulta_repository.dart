import '../../../core/api/api_client.dart';
import '../domain/consulta.dart';

/// Contrato de acesso às consultas de uma pessoa cuidada.
///
/// [pacienteId] é sempre o id (UUID em texto) da pessoa, vindo da pessoa
/// ativa; o id da consulta é inteiro. Falhas chegam como `ApiException`.
abstract interface class ConsultaRepository {
  /// Consultas da pessoa, na ordem da API (data e horário). [upcoming]
  /// `true`: de hoje em diante (aba "Próximas"); `false`: anteriores a hoje
  /// (aba "Passadas"); nulo: todas. "Hoje" é decidido pela API.
  Future<List<Consulta>> list(String pacienteId, {bool? upcoming});

  /// Cadastra uma consulta (começa "agendada").
  Future<Consulta> create(String pacienteId, ConsultaDraft draft);

  /// Altera só os campos de [patch]; o resto (inclusive a situação) é
  /// mantido.
  Future<Consulta> update(String pacienteId, int id, ConsultaPatch patch);

  /// Muda só a situação.
  Future<Consulta> setStatus(String pacienteId, int id, ConsultaStatus status);

  Future<void> delete(String pacienteId, int id);
}

/// Consultas pela API Django
/// (`care-recipients/{pacienteId}/appointments/`).
class ApiConsultaRepository implements ConsultaRepository {
  const ApiConsultaRepository(this._client);

  final ApiClient _client;

  static String _list(String pacienteId) =>
      'care-recipients/$pacienteId/appointments/';
  static String _detail(String pacienteId, int id) =>
      '${_list(pacienteId)}$id/';

  static Consulta _consulta(dynamic json) =>
      Consulta.fromJson(json as Map<String, dynamic>);

  @override
  Future<List<Consulta>> list(String pacienteId, {bool? upcoming}) async => [
    for (final item in await _client.get(
      _list(pacienteId),
      query: {if (upcoming != null) 'upcoming': '$upcoming'},
    ) as List)
      _consulta(item),
  ];

  @override
  Future<Consulta> create(String pacienteId, ConsultaDraft draft) async =>
      _consulta(await _client.post(_list(pacienteId), data: draft.toJson()));

  @override
  Future<Consulta> update(
    String pacienteId,
    int id,
    ConsultaPatch patch,
  ) async => _consulta(
    await _client.patch(_detail(pacienteId, id), data: patch.fields),
  );

  @override
  Future<Consulta> setStatus(
    String pacienteId,
    int id,
    ConsultaStatus status,
  ) => update(pacienteId, id, ConsultaPatch.status(status));

  @override
  Future<void> delete(String pacienteId, int id) =>
      _client.delete(_detail(pacienteId, id));
}
