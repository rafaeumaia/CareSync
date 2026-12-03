import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/features/consultas/data/consulta_repository.dart';
import 'package:caresync/features/consultas/domain/consulta.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/domain/paciente.dart'
    show formatApiDate;

/// Consultas do protótipo (`ConsultasScreen.tsx`) para a Maria.
final demoConsultasMaria = [
  Consulta(
    id: 1,
    doctor: 'Dr. Carlos Silva',
    specialty: 'Cardiologia',
    date: DateTime(2025, 10, 25),
    time: '15:30',
    location: 'Clínica Saúde Total - Sala 203',
    notes: 'Levar exames anteriores',
  ),
  Consulta(
    id: 2,
    doctor: 'Dra. Maria Santos',
    specialty: 'Geriatria',
    date: DateTime(2025, 10, 28),
    time: '10:00',
    location: 'Hospital Central - 3º andar',
  ),
];

/// Uma consulta para o José.
final demoConsultasJose = [
  Consulta(
    id: 101,
    doctor: 'Dr. Paulo Mendes',
    specialty: 'Ortopedia',
    date: DateTime(2026, 12, 15),
    time: '09:00',
    location: 'Clínica Movimento - Sala 12',
    notes: 'Levar raio-x do joelho',
  ),
];

/// [ConsultaRepository] em memória para os testes, no lugar da API: separa
/// as consultas por pessoa, filtra `upcoming` pela data [today] (como a
/// API: o próprio dia é "próxima") e ordena como a API. Registra as
/// chamadas e permite simular falhas e esperas com os ganchos `on*`.
class FakeConsultaRepository implements ConsultaRepository {
  FakeConsultaRepository({
    Map<String, List<Consulta>>? consultas,
    DateTime Function()? today,
  }) : _today = today ?? DateTime.now,
       _consultas = {
         for (final MapEntry(:key, :value) in (consultas ?? const {}).entries)
           key: [...value],
       };

  /// Maria e José com as consultas de demonstração.
  factory FakeConsultaRepository.demo({DateTime Function()? today}) =>
      FakeConsultaRepository(
        today: today,
        consultas: {
          PacientesMock.mariaId: demoConsultasMaria,
          PacientesMock.joseId: demoConsultasJose,
        },
      );

  final DateTime Function() _today;
  final Map<String, List<Consulta>> _consultas;
  var _nextId = 1000;

  /// Chamadas feitas, ex.: `list paciente-maria true`, `delete paciente-maria 2`.
  final calls = <String>[];

  /// Antes de responder uma listagem (pode esperar ou lançar).
  Future<void> Function(String pacienteId, bool? upcoming)? onList;

  /// Antes de cada escrita (criar, editar, situação, excluir).
  Future<void> Function()? onWrite;

  /// Corpos de `PATCH` recebidos.
  final patches = <Map<String, dynamic>>[];

  List<Consulta> of(String pacienteId) =>
      List.unmodifiable(_consultas[pacienteId] ?? const <Consulta>[]);

  List<Consulta> _of(String pacienteId) =>
      _consultas.putIfAbsent(pacienteId, () => []);

  int _indexOf(String pacienteId, int id) {
    final index = _of(pacienteId).indexWhere((c) => c.id == id);
    if (index < 0) throw const NotFoundException();
    return index;
  }

  @override
  Future<List<Consulta>> list(String pacienteId, {bool? upcoming}) async {
    calls.add('list $pacienteId $upcoming');
    await onList?.call(pacienteId, upcoming);
    final today = _today();
    return [
      for (final c in _of(pacienteId))
        if (upcoming == null || c.isUpcoming(today) == upcoming) c,
    ]..sort(compareConsultas);
  }

  @override
  Future<Consulta> create(String pacienteId, ConsultaDraft draft) async {
    calls.add('create $pacienteId');
    await onWrite?.call();
    final consulta = Consulta.fromJson({
      ...draft.toJson(),
      'id': _nextId++,
      'status': 'agendada',
    });
    _of(pacienteId).add(consulta);
    return consulta;
  }

  @override
  Future<Consulta> update(
    String pacienteId,
    int id,
    ConsultaPatch patch,
  ) async {
    calls.add('update $pacienteId $id');
    patches.add(patch.fields);
    await onWrite?.call();
    final list = _of(pacienteId);
    final index = _indexOf(pacienteId, id);
    final c = list[index];
    return list[index] = Consulta.fromJson({
      'id': c.id,
      'doctor': c.doctor,
      'specialty': c.specialty,
      'date': formatApiDate(c.date),
      'time': c.time.isEmpty ? null : c.time,
      'location': c.location,
      'notes': c.notes ?? '',
      'status': c.status.apiValue,
      ...patch.fields,
    });
  }

  @override
  Future<Consulta> setStatus(
    String pacienteId,
    int id,
    ConsultaStatus status,
  ) => update(pacienteId, id, ConsultaPatch.status(status));

  @override
  Future<void> delete(String pacienteId, int id) async {
    calls.add('delete $pacienteId $id');
    await onWrite?.call();
    _of(pacienteId).removeAt(_indexOf(pacienteId, id));
  }
}
