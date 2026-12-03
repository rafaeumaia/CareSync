import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/features/indicadores/data/indicadores_repository.dart';
import 'package:caresync/features/indicadores/domain/indicador.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';

/// Medições de demonstração da Maria (as do protótipo), com datas relativas
/// a [today]:
/// - pressão e glicemia: os 7 valores do protótipo, um por dia, de 6 dias
///   atrás até hoje, às 08:00 (o último é o do card: "126/80", "109");
/// - temperatura e peso: só hoje ("36.5", "72.5");
/// - e uma pressão e um peso antigos (20 e 60 dias atrás), que só entram
///   nos períodos de 30 e 90 dias.
List<IndicatorRecord> demoIndicadoresMaria(DateTime today) {
  DateTime day(int daysAgo, [int hour = 8]) =>
      DateTime(today.year, today.month, today.day - daysAgo, hour);
  const pressure = [
    (130, 85),
    (125, 80),
    (128, 82),
    (132, 86),
    (127, 81),
    (129, 83),
    (126, 80),
  ];
  const glucose = [110, 105, 115, 108, 112, 107, 109];
  var id = 0;
  return [
    for (var i = 0; i < 7; i++)
      IndicatorRecord(
        id: ++id,
        type: IndicatorType.pressure,
        measuredAt: day(6 - i),
        systolic: pressure[i].$1.toDouble(),
        diastolic: pressure[i].$2.toDouble(),
      ),
    for (var i = 0; i < 7; i++)
      IndicatorRecord(
        id: ++id,
        type: IndicatorType.glucose,
        measuredAt: day(6 - i),
        value: glucose[i].toDouble(),
      ),
    IndicatorRecord(
      id: ++id,
      type: IndicatorType.temperature,
      measuredAt: day(0),
      value: 36.5,
    ),
    IndicatorRecord(
      id: ++id,
      type: IndicatorType.weight,
      measuredAt: day(0),
      value: 72.5,
    ),
    IndicatorRecord(
      id: ++id, // 17
      type: IndicatorType.pressure,
      measuredAt: day(20),
      systolic: 140,
      diastolic: 90,
    ),
    IndicatorRecord(
      id: ++id, // 18
      type: IndicatorType.weight,
      measuredAt: day(60),
      value: 74.25,
    ),
  ];
}

/// Medições de demonstração do José: pressão em 4 dias e peso hoje.
List<IndicatorRecord> demoIndicadoresJose(DateTime today) {
  DateTime day(int daysAgo) =>
      DateTime(today.year, today.month, today.day - daysAgo, 9);
  const pressure = [(118, 76), (122, 78), (119, 75), (121, 77)];
  var id = 100;
  return [
    for (var i = 0; i < pressure.length; i++)
      IndicatorRecord(
        id: ++id,
        type: IndicatorType.pressure,
        measuredAt: day(pressure.length - 1 - i),
        systolic: pressure[i].$1.toDouble(),
        diastolic: pressure[i].$2.toDouble(),
      ),
    IndicatorRecord(
      id: ++id,
      type: IndicatorType.weight,
      measuredAt: day(0),
      value: 81,
    ),
  ];
}

/// [IndicadoresRepository] em memória no lugar da API, com as mesmas
/// regras: filtros `type`/`from`/`to` (dias inclusivos), mais recentes
/// primeiro, tipo fixo na edição e campos de acordo com o tipo. Registra as
/// chamadas e permite simular falhas e esperas (`on*`).
class FakeIndicadoresRepository implements IndicadoresRepository {
  FakeIndicadoresRepository({Map<String, List<IndicatorRecord>>? records})
    : _records = {
        for (final MapEntry(:key, :value) in (records ?? const {}).entries)
          key: [...value],
      };

  /// Maria e José com as medições de demonstração.
  factory FakeIndicadoresRepository.demo({required DateTime today}) =>
      FakeIndicadoresRepository(
        records: {
          PacientesMock.mariaId: demoIndicadoresMaria(today),
          PacientesMock.joseId: demoIndicadoresJose(today),
        },
      );

  final Map<String, List<IndicatorRecord>> _records;
  var _nextId = 1000;

  /// Ex.: `list p from=2026-10-14 to=2026-10-20`, `create p pressure`,
  /// `update p 3 measured_at,value`, `delete p 3`.
  final calls = <String>[];

  /// Filtros de cada `list`.
  final lists =
      <
        ({String pacienteId, IndicatorType? type, DateTime? from, DateTime? to})
      >[];

  /// Corpo de cada `create`/`update`.
  final bodies = <Map<String, dynamic>>[];

  Future<void> Function(String pacienteId, DateTime? from)? onList;
  Future<void> Function()? onWrite;

  List<IndicatorRecord> _of(String id) => _records.putIfAbsent(id, () => []);

  /// Todas as medições da pessoa (sem filtro).
  List<IndicatorRecord> of(String pacienteId) =>
      List.unmodifiable(_of(pacienteId));

  /// Remove sem passar pela API ("outro cuidador excluiu").
  void removeDirectly(String pacienteId, int id) =>
      _of(pacienteId).removeWhere((r) => r.id == id);

  static String _day(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  @override
  Future<List<IndicatorRecord>> list(
    String pacienteId, {
    IndicatorType? type,
    DateTime? from,
    DateTime? to,
  }) async {
    calls.add(
      [
        'list $pacienteId',
        if (type != null) 'type=${type.apiValue}',
        if (from != null) 'from=${_day(from)}',
        if (to != null) 'to=${_day(to)}',
      ].join(' '),
    );
    lists.add((pacienteId: pacienteId, type: type, from: from, to: to));
    await onList?.call(pacienteId, from);
    final start = from == null
        ? null
        : DateTime(from.year, from.month, from.day);
    final end = to == null ? null : DateTime(to.year, to.month, to.day + 1);
    return [
      for (final r in _of(pacienteId))
        if ((type == null || r.type == type) &&
            (start == null || !r.measuredAt.isBefore(start)) &&
            (end == null || r.measuredAt.isBefore(end)))
          r,
    ]..sort((a, b) => compareByMeasuredAt(b, a));
  }

  @override
  Future<IndicatorRecord> create(
    String pacienteId,
    IndicatorRecordDraft draft,
  ) async {
    calls.add('create $pacienteId ${draft.type.apiValue}');
    bodies.add(draft.toJson());
    await onWrite?.call();
    final record = IndicatorRecord(
      id: _nextId++,
      type: draft.type,
      measuredAt: draft.measuredAt,
      value: draft.value,
      systolic: draft.systolic,
      diastolic: draft.diastolic,
    );
    _of(pacienteId).add(record);
    return record;
  }

  @override
  Future<IndicatorRecord> update(
    String pacienteId,
    int id,
    Map<String, dynamic> fields,
  ) async {
    calls.add('update $pacienteId $id ${fields.keys.join(',')}');
    bodies.add(fields);
    await onWrite?.call();
    final list = _of(pacienteId);
    final index = list.indexWhere((r) => r.id == id);
    if (index < 0) throw const NotFoundException();
    final old = list[index];
    if (fields.containsKey('type')) {
      throw const ValidationException(
        fieldErrors: {
          'type': ['O tipo não pode ser alterado.'],
        },
      );
    }
    double? number(String key, double? current) =>
        fields.containsKey(key) ? (fields[key] as num?)?.toDouble() : current;
    final updated = IndicatorRecord(
      id: id,
      type: old.type,
      measuredAt: fields.containsKey('measured_at')
          ? DateTime.parse(fields['measured_at'] as String).toLocal()
          : old.measuredAt,
      value: number('value', old.value),
      systolic: number('systolic', old.systolic),
      diastolic: number('diastolic', old.diastolic),
    );
    list[index] = updated;
    return updated;
  }

  @override
  Future<void> delete(String pacienteId, int id) async {
    calls.add('delete $pacienteId $id');
    await onWrite?.call();
    final list = _of(pacienteId);
    final before = list.length;
    list.removeWhere((r) => r.id == id);
    if (list.length == before) throw const NotFoundException();
  }
}
