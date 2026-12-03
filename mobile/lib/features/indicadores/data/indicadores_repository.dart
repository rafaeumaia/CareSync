import '../../../core/api/api_client.dart';
import '../../pacientes/domain/paciente.dart' show formatApiDate;
import '../domain/indicador.dart';

/// Medições de indicadores de saúde de uma pessoa cuidada ([pacienteId] é o
/// UUID dela na API).
abstract interface class IndicadoresRepository {
  /// Medições da pessoa, das mais recentes para as mais antigas. [from] e
  /// [to] são dias (inclusivos) no fuso da pessoa; [type] filtra o tipo.
  Future<List<IndicatorRecord>> list(
    String pacienteId, {
    IndicatorType? type,
    DateTime? from,
    DateTime? to,
  });

  Future<IndicatorRecord> create(String pacienteId, IndicatorRecordDraft draft);

  /// Corrige data/hora e valores ([fields] já no formato da API; o tipo não
  /// muda).
  Future<IndicatorRecord> update(
    String pacienteId,
    int id,
    Map<String, dynamic> fields,
  );

  Future<void> delete(String pacienteId, int id);
}

/// [IndicadoresRepository] pela API Django:
/// `care-recipients/{uuid}/indicators/` e `.../indicators/{id}/`.
class ApiIndicadoresRepository implements IndicadoresRepository {
  const ApiIndicadoresRepository(this._client);

  final ApiClient _client;

  static String _list(String pacienteId) =>
      'care-recipients/$pacienteId/indicators/';
  static String _detail(String pacienteId, int id) =>
      '${_list(pacienteId)}$id/';

  static IndicatorRecord _record(dynamic json) =>
      IndicatorRecord.fromJson(json as Map<String, dynamic>);

  @override
  Future<List<IndicatorRecord>> list(
    String pacienteId, {
    IndicatorType? type,
    DateTime? from,
    DateTime? to,
  }) async => [
    for (final item in await _client.get(
      _list(pacienteId),
      query: {
        if (type != null) 'type': type.apiValue,
        if (from != null) 'from': formatApiDate(from),
        if (to != null) 'to': formatApiDate(to),
      },
    ) as List)
      _record(item),
  ];

  @override
  Future<IndicatorRecord> create(
    String pacienteId,
    IndicatorRecordDraft draft,
  ) async =>
      _record(await _client.post(_list(pacienteId), data: draft.toJson()));

  @override
  Future<IndicatorRecord> update(
    String pacienteId,
    int id,
    Map<String, dynamic> fields,
  ) async =>
      _record(await _client.patch(_detail(pacienteId, id), data: fields));

  @override
  Future<void> delete(String pacienteId, int id) =>
      _client.delete(_detail(pacienteId, id));
}
