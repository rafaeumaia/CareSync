import '../../../core/api/api_client.dart';
import '../domain/paciente.dart';

/// Contrato de acesso às pessoas cuidadas da conta logada e aos contatos de
/// emergência delas.
///
/// Fonte única desses dados no app (seletor do Início, Perfil e
/// identificação nos relatórios). A API só devolve as pessoas com vínculo
/// com a conta autenticada; falhas chegam como `ApiException`.
abstract interface class PacienteRepository {
  /// Pessoas cuidadas ativas (não arquivadas) da conta, na ordem da API.
  Future<List<Paciente>> list();

  /// Uma pessoa cuidada.
  Future<Paciente> fetch(String id);

  /// Cadastra uma pessoa; a conta logada passa a gerenciá-la.
  Future<Paciente> create(PacienteDraft draft);

  /// Altera só a pessoa [id].
  Future<Paciente> update(String id, PacienteUpdate update);

  /// Arquiva a pessoa [id] (sai da lista; os dados são mantidos).
  Future<Paciente> archive(String id);

  /// Contatos de emergência da pessoa [pacienteId], na ordem da API.
  Future<List<ContatoEmergencia>> listContacts(String pacienteId);

  Future<ContatoEmergencia> addContact(
    String pacienteId,
    ContatoEmergenciaDraft draft,
  );

  Future<ContatoEmergencia> updateContact(
    String pacienteId,
    int contactId,
    ContatoEmergenciaDraft draft,
  );

  Future<void> deleteContact(String pacienteId, int contactId);
}

/// Pessoas cuidadas e contatos pela API Django (`/care-recipients/`).
class ApiPacienteRepository implements PacienteRepository {
  const ApiPacienteRepository(this._client);

  final ApiClient _client;

  static String _recipient(String id) => 'care-recipients/$id/';
  static String _contacts(String id) => '${_recipient(id)}emergency-contacts/';

  static Paciente _paciente(dynamic json) =>
      Paciente.fromJson(json as Map<String, dynamic>);

  static ContatoEmergencia _contato(dynamic json) =>
      ContatoEmergencia.fromJson(json as Map<String, dynamic>);

  @override
  Future<List<Paciente>> list() async => [
    for (final item in await _client.get('care-recipients/') as List)
      _paciente(item),
  ];

  @override
  Future<Paciente> fetch(String id) async =>
      _paciente(await _client.get(_recipient(id)));

  @override
  Future<Paciente> create(PacienteDraft draft) async =>
      _paciente(await _client.post('care-recipients/', data: draft.toJson()));

  @override
  Future<Paciente> update(String id, PacienteUpdate update) async =>
      _paciente(await _client.patch(_recipient(id), data: update.toJson()));

  @override
  Future<Paciente> archive(String id) async =>
      _paciente(await _client.post('${_recipient(id)}archive/'));

  @override
  Future<List<ContatoEmergencia>> listContacts(String pacienteId) async => [
    for (final item in await _client.get(_contacts(pacienteId)) as List)
      _contato(item),
  ];

  @override
  Future<ContatoEmergencia> addContact(
    String pacienteId,
    ContatoEmergenciaDraft draft,
  ) async =>
      _contato(await _client.post(_contacts(pacienteId), data: draft.toJson()));

  @override
  Future<ContatoEmergencia> updateContact(
    String pacienteId,
    int contactId,
    ContatoEmergenciaDraft draft,
  ) async => _contato(
    await _client.patch(
      '${_contacts(pacienteId)}$contactId/',
      data: draft.toJson(),
    ),
  );

  @override
  Future<void> deleteContact(String pacienteId, int contactId) =>
      _client.delete('${_contacts(pacienteId)}$contactId/');
}

/// Ids das pessoas de demonstração do protótipo (Maria e José). Os
/// repositórios em memória das outras features (Consultas, Medicamentos,
/// Indicadores, Alimentação e Início) ainda guardam os dados iniciais do
/// protótipo sob estes ids; as pessoas reais (UUIDs da API) começam sem
/// dados nessas features até cada uma ser conectada à API.
abstract final class PacientesMock {
  static const mariaId = 'paciente-maria';
  static const joseId = 'paciente-jose';
}
