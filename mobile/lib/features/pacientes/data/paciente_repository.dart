import '../domain/paciente.dart';

/// Contrato de acesso às pessoas cuidadas e aos vínculos com as contas.
///
/// Fonte única desses dados no app (seletor do Início, Perfil e
/// identificação nos relatórios). Hoje implementado em memória por
/// [InMemoryPacienteRepository]; a implementação definitiva consumirá a API
/// Django (CLAUDE.md), sem banco local como fonte principal.
abstract interface class PacienteRepository {
  /// Pessoas cuidadas vinculadas à conta [userId], na ordem do vínculo.
  Future<List<Paciente>> fetchForUser(String userId);

  /// Uma pessoa cuidada; nula se não existir.
  Future<Paciente?> fetch(String id);

  /// Cadastra uma pessoa e a vincula à conta [userId] com o [papel].
  Future<Paciente> add({
    required String userId,
    required PapelCuidado papel,
    required PacienteDraft draft,
  });

  /// Altera só a pessoa [id].
  Future<Paciente> update(String id, PacienteUpdate update);
}

/// Pessoas cuidadas fictícias, enquanto não há API.
abstract final class PacientesMock {
  /// Do protótipo (`PerfilScreen.tsx`).
  static const mariaId = 'paciente-maria';

  /// Segunda pessoa, para testar a troca de contexto.
  static const joseId = 'paciente-jose';

  static final maria = Paciente(
    id: mariaId,
    name: 'Maria da Silva Santos',
    birthDate: DateTime(1947, 3, 15),
    address: 'Rua das Flores, 123 - Centro',
    conditions: const ['Hipertensão', 'Diabetes tipo 2'],
    emergencyContacts: const [
      ContatoEmergencia(name: 'João Silva (Filho)', phone: '(11) 98765-4321'),
      ContatoEmergencia(name: 'Ana Santos (Filha)', phone: '(11) 98765-1234'),
    ],
    observations: 'Alergia a dipirona. Prefere medicamentos pela manhã.',
  );

  static final jose = Paciente(
    id: joseId,
    name: 'José Pereira Lima',
    birthDate: DateTime(1944, 8, 2),
    address: 'Av. Brasil, 500 - Jardim América',
    conditions: const ['Artrose'],
    emergencyContacts: const [
      ContatoEmergencia(name: 'Carla Lima (Filha)', phone: '(21) 99876-5432'),
    ],
    observations: 'Usa bengala para caminhar.',
  );
}

/// Repositório em memória: as pessoas fictícias vinculadas à conta
/// fictícia do app. As alterações duram enquanto o app estiver aberto.
class InMemoryPacienteRepository implements PacienteRepository {
  InMemoryPacienteRepository({
    List<Paciente>? pacientes,
    List<VinculoCuidado>? vinculos,
  }) : _pacientes = {
         for (final p in pacientes ?? [PacientesMock.maria, PacientesMock.jose])
           p.id: p,
       },
       _vinculos = [
         ...vinculos ??
             const [
               VinculoCuidado(
                 userId: 'usuario-1',
                 pacienteId: PacientesMock.mariaId,
                 papel: PapelCuidado.familiar,
               ),
               VinculoCuidado(
                 userId: 'usuario-1',
                 pacienteId: PacientesMock.joseId,
                 papel: PapelCuidado.familiar,
               ),
             ],
       ];

  /// As pessoas de demonstração (Maria e José) vinculadas à conta
  /// [userId]. Enquanto as features não usam a API, toda conta logada as
  /// recebe, num armazenamento só dela.
  factory InMemoryPacienteRepository.forAccount(String userId) =>
      InMemoryPacienteRepository(
        vinculos: [
          VinculoCuidado(
            userId: userId,
            pacienteId: PacientesMock.mariaId,
            papel: PapelCuidado.familiar,
          ),
          VinculoCuidado(
            userId: userId,
            pacienteId: PacientesMock.joseId,
            papel: PapelCuidado.familiar,
          ),
        ],
      );

  final Map<String, Paciente> _pacientes;
  final List<VinculoCuidado> _vinculos;
  var _nextId = 1;

  @override
  Future<List<Paciente>> fetchForUser(String userId) async => [
    for (final v in _vinculos)
      if (v.userId == userId && _pacientes[v.pacienteId] != null)
        _pacientes[v.pacienteId]!,
  ];

  @override
  Future<Paciente?> fetch(String id) async => _pacientes[id];

  @override
  Future<Paciente> add({
    required String userId,
    required PapelCuidado papel,
    required PacienteDraft draft,
  }) async {
    final paciente = Paciente(
      id: 'paciente-novo-${_nextId++}',
      name: draft.name,
      birthDate: draft.birthDate,
      address: '',
      conditions: const [],
      emergencyContacts: const [],
      observations: '',
    );
    _pacientes[paciente.id] = paciente;
    _vinculos.add(
      VinculoCuidado(userId: userId, pacienteId: paciente.id, papel: papel),
    );
    return paciente;
  }

  @override
  Future<Paciente> update(String id, PacienteUpdate update) async {
    final current = _pacientes[id];
    if (current == null) throw StateError('Pessoa cuidada $id não encontrada');
    return _pacientes[id] = Paciente(
      id: id,
      name: update.name,
      birthDate: update.birthDate,
      address: update.address,
      conditions: current.conditions,
      emergencyContacts: current.emergencyContacts,
      observations: update.observations,
      photoUrl: current.photoUrl,
    );
  }
}
