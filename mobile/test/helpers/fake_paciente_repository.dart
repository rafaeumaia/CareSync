import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/domain/paciente.dart';

import 'pacientes_mock.dart';

/// Pessoas de demonstração do protótipo (`PerfilScreen.tsx`), com os ids que
/// os repositórios em memória das outras features ainda usam.
final demoMaria = Paciente(
  id: PacientesMock.mariaId,
  name: 'Maria da Silva Santos',
  birthDate: DateTime(1947, 3, 15),
  address: 'Rua das Flores, 123 - Centro',
  conditions: const ['Hipertensão', 'Diabetes tipo 2'],
  observations: 'Alergia a dipirona. Prefere medicamentos pela manhã.',
  myRole: PapelCuidado.familiar,
);

final demoJose = Paciente(
  id: PacientesMock.joseId,
  name: 'José Pereira Lima',
  birthDate: DateTime(1944, 8, 2),
  address: 'Av. Brasil, 500 - Jardim América',
  conditions: const ['Artrose'],
  observations: 'Usa bengala para caminhar.',
  myRole: PapelCuidado.familiar,
);

const demoContatosMaria = [
  ContatoEmergencia(
    id: 1,
    name: 'João Silva',
    relationship: 'Filho',
    phone: '11987654321',
  ),
  ContatoEmergencia(
    id: 2,
    name: 'Ana Santos',
    relationship: 'Filha',
    phone: '11987651234',
    position: 1,
  ),
];

const demoContatosJose = [
  ContatoEmergencia(
    id: 3,
    name: 'Carla Lima',
    relationship: 'Filha',
    phone: '21998765432',
  ),
];

/// [PacienteRepository] em memória para os testes, no lugar da API: guarda
/// as alterações, registra as chamadas e permite simular falhas e esperas
/// com os ganchos `on*`.
class FakePacienteRepository implements PacienteRepository {
  FakePacienteRepository({
    List<Paciente>? pacientes,
    Map<String, List<ContatoEmergencia>>? contatos,
  }) : _pacientes = [...?pacientes],
       _contatos = {
         for (final MapEntry(:key, :value) in (contatos ?? const {}).entries)
           key: [...value],
       };

  /// Maria e José com os contatos do protótipo.
  factory FakePacienteRepository.demo() => FakePacienteRepository(
    pacientes: [demoMaria, demoJose],
    contatos: {
      PacientesMock.mariaId: demoContatosMaria,
      PacientesMock.joseId: demoContatosJose,
    },
  );

  final List<Paciente> _pacientes;
  final Map<String, List<ContatoEmergencia>> _contatos;
  var _nextPaciente = 1;
  var _nextContato = 100;

  /// Chamadas feitas, ex.: `list`, `create`, `archive paciente-maria`.
  final calls = <String>[];

  Future<void> Function()? onList;
  Future<void> Function()? onCreate;
  Future<void> Function()? onUpdate;

  /// Corpo de cada `update`/`updateWaterGoal`, como iria para a API.
  final updateBodies = <Map<String, dynamic>>[];
  Future<void> Function()? onArchive;
  Future<void> Function()? onContacts;
  Future<void> Function()? onContactWrite;

  List<Paciente> get pacientes => List.unmodifiable(_pacientes);

  Paciente _find(String id) => _pacientes.firstWhere(
    (p) => p.id == id,
    orElse: () => throw const NotFoundException(),
  );

  @override
  Future<List<Paciente>> list() async {
    calls.add('list');
    await onList?.call();
    return [..._pacientes];
  }

  @override
  Future<Paciente> fetch(String id) async {
    calls.add('fetch $id');
    return _find(id);
  }

  @override
  Future<Paciente> create(PacienteDraft draft) async {
    calls.add('create');
    await onCreate?.call();
    final paciente = Paciente(
      id: 'paciente-novo-${_nextPaciente++}',
      name: draft.name,
      birthDate: draft.birthDate,
      dailyWaterGoalMl: draft.dailyWaterGoalMl,
      myRole: PapelCuidado.familiar,
    );
    _pacientes.add(paciente);
    return paciente;
  }

  @override
  Future<Paciente> update(String id, PacienteUpdate update) async {
    calls.add('update $id');
    updateBodies.add(update.toJson());
    await onUpdate?.call();
    final current = _find(id);
    final updated = Paciente(
      id: id,
      name: update.name,
      birthDate: update.birthDate,
      address: update.address,
      conditions: update.conditions ?? current.conditions,
      observations: update.observations,
      dailyWaterGoalMl: update.dailyWaterGoalMl ?? current.dailyWaterGoalMl,
      timezone: current.timezone,
      myRole: current.myRole,
      canManage: current.canManage,
    );
    _pacientes[_pacientes.indexOf(current)] = updated;
    return updated;
  }

  @override
  Future<Paciente> updateWaterGoal(String id, int goalMl) async {
    calls.add('update-water-goal $id $goalMl');
    updateBodies.add({'daily_water_goal_ml': goalMl});
    await onUpdate?.call();
    final current = _find(id);
    final updated = Paciente(
      id: id,
      name: current.name,
      birthDate: current.birthDate,
      address: current.address,
      conditions: current.conditions,
      observations: current.observations,
      dailyWaterGoalMl: goalMl,
      timezone: current.timezone,
      archivedAt: current.archivedAt,
      myRole: current.myRole,
      canManage: current.canManage,
    );
    _pacientes[_pacientes.indexOf(current)] = updated;
    return updated;
  }

  @override
  Future<Paciente> archive(String id) async {
    calls.add('archive $id');
    await onArchive?.call();
    final current = _find(id);
    _pacientes.remove(current);
    return current;
  }

  @override
  Future<List<ContatoEmergencia>> listContacts(String pacienteId) async {
    calls.add('contacts $pacienteId');
    await onContacts?.call();
    _find(pacienteId);
    return [...?_contatos[pacienteId]];
  }

  @override
  Future<ContatoEmergencia> addContact(
    String pacienteId,
    ContatoEmergenciaDraft draft,
  ) async {
    calls.add('add-contact $pacienteId');
    await onContactWrite?.call();
    final list = _contatos.putIfAbsent(pacienteId, () => []);
    final contato = ContatoEmergencia(
      id: _nextContato++,
      name: draft.name,
      relationship: draft.relationship,
      phone: draft.phone,
      position: list.length,
    );
    list.add(contato);
    return contato;
  }

  @override
  Future<ContatoEmergencia> updateContact(
    String pacienteId,
    int contactId,
    ContatoEmergenciaDraft draft,
  ) async {
    calls.add('update-contact $pacienteId $contactId');
    await onContactWrite?.call();
    final list = _contatos[pacienteId] ?? [];
    final index = list.indexWhere((c) => c.id == contactId);
    if (index < 0) throw const NotFoundException();
    return list[index] = ContatoEmergencia(
      id: contactId,
      name: draft.name,
      relationship: draft.relationship,
      phone: draft.phone,
      position: list[index].position,
    );
  }

  @override
  Future<void> deleteContact(String pacienteId, int contactId) async {
    calls.add('delete-contact $pacienteId $contactId');
    await onContactWrite?.call();
    final list = _contatos[pacienteId] ?? [];
    final index = list.indexWhere((c) => c.id == contactId);
    if (index < 0) throw const NotFoundException();
    list.removeAt(index);
  }
}
