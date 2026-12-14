import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_providers.dart';
import '../../../core/notifications/time_zones.dart';
import '../../../core/session/current_user.dart';
import '../../../core/storage/active_care_recipient_store.dart';
import '../data/paciente_repository.dart';
import '../domain/paciente.dart';

/// Pessoas cuidadas e contatos de emergência pela API.
final pacienteRepositoryProvider = Provider<PacienteRepository>(
  (ref) => ApiPacienteRepository(ref.watch(apiClientProvider)),
);

/// Pessoas cuidadas ativas da conta logada, na ordem da API. Trocar de conta
/// (logout e login de outra) recarrega a lista; sem sessão, a lista é vazia
/// e nada é pedido à API.
final pacientesProvider =
    AsyncNotifierProvider<PacientesNotifier, List<Paciente>>(
      PacientesNotifier.new,
      retry: _semRepeticao,
    );

/// Falhas da API aparecem na hora, com "Tentar novamente" (sem as novas
/// tentativas automáticas do Riverpod, que manteriam a tela carregando).
Duration? _semRepeticao(int retryCount, Object error) => null;

class PacientesNotifier extends AsyncNotifier<List<Paciente>> {
  PacienteRepository get _repository => ref.read(pacienteRepositoryProvider);

  @override
  Future<List<Paciente>> build() async {
    if (ref.watch(sessionAccountIdProvider) == null) return const [];
    return ref.watch(pacienteRepositoryProvider).list();
  }

  List<Paciente> get _items => state.value ?? const [];

  /// Recarrega a lista (ex.: "Tentar novamente" depois de uma falha).
  void reload() => ref.invalidateSelf();

  /// Aplica [change] na lista só se a conta ainda for [accountId]: uma
  /// resposta que chega depois de logout ou troca de conta nunca entra na
  /// lista da conta nova.
  void _applyFor(String? accountId, List<Paciente> Function() change) {
    if (!ref.mounted || ref.read(sessionAccountIdProvider) != accountId) {
      return;
    }
    state = AsyncData(change());
  }

  /// Cadastra uma pessoa vinculada à conta atual e a devolve. Lança
  /// `ApiException` (a lista não muda).
  Future<Paciente> add(PacienteDraft draft) async {
    final accountId = ref.read(sessionAccountIdProvider);
    final paciente = await _repository.create(draft);
    _applyFor(accountId, () => [..._items, paciente]);
    return paciente;
  }

  /// Altera só a pessoa [id] (Perfil). Com erro, a lista não muda.
  Future<Paciente> save(String id, PacienteUpdate update) async {
    final accountId = ref.read(sessionAccountIdProvider);
    final updated = await _repository.update(id, update);
    _applyFor(
      accountId,
      () => [for (final p in _items) p.id == id ? updated : p],
    );
    return updated;
  }

  /// Altera só a meta diária de água da pessoa [id] (Hidratação). Com erro,
  /// a lista não muda. Quem mostra a hidratação dessa pessoa acompanha a
  /// meta nova pela lista.
  Future<Paciente> saveWaterGoal(String id, int goalMl) async {
    final accountId = ref.read(sessionAccountIdProvider);
    final updated = await _repository.updateWaterGoal(id, goalMl);
    _applyFor(
      accountId,
      () => [for (final p in _items) p.id == id ? updated : p],
    );
    return updated;
  }

  /// Arquiva a pessoa [id]: ela sai da lista (e, se era a ativa, outra
  /// pessoa passa a ser a ativa).
  Future<void> archive(String id) async {
    final accountId = ref.read(sessionAccountIdProvider);
    await _repository.archive(id);
    _applyFor(
      accountId,
      () => [
        for (final p in _items)
          if (p.id != id) p,
      ],
    );
  }
}

/// A pessoa que a conta [accountId] escolheu da última vez neste aparelho
/// (preferência local).
String? _escolhaSalva(Ref ref, String accountId) {
  try {
    return ref.read(activeCareRecipientStoreProvider).read(accountId);
  } on Object catch (error) {
    // Preferência indisponível: começa pela primeira pessoa da lista.
    debugPrint('Pessoa ativa: preferência não lida (${error.runtimeType}).');
    return null;
  }
}

/// A pessoa escolhida nesta sessão (nula até a primeira troca); volta a nula
/// ao trocar de conta.
final _escolhaNaSessaoProvider =
    NotifierProvider<_EscolhaNaSessaoNotifier, String?>(
      _EscolhaNaSessaoNotifier.new,
    );

class _EscolhaNaSessaoNotifier extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(sessionAccountIdProvider);
    return null;
  }

  /// Guarda a escolha e a salva no aparelho (sem esperar a gravação).
  void select(String pacienteId) {
    state = pacienteId;
    final accountId = ref.read(sessionAccountIdProvider);
    if (accountId == null) return;
    Future.sync(
      () => ref
          .read(activeCareRecipientStoreProvider)
          .write(accountId, pacienteId),
    ).catchError((Object error) {
      debugPrint('Pessoa ativa: preferência não salva (${error.runtimeType}).');
    });
  }
}

/// Id (UUID) da pessoa cuidada ativa: fonte única da seleção. Todas as
/// features (Consultas, Medicamentos, Indicadores, Alimentação, Relatórios,
/// Início e Perfil) mostram só os dados desta pessoa.
///
/// É a escolha salva no aparelho, se a pessoa ainda estiver na lista da
/// API; senão, a primeira da lista. Nula enquanto a lista carrega ou se a
/// conta não tem pessoas cuidadas.
final pacienteAtivoIdProvider =
    NotifierProvider<PacienteAtivoNotifier, String?>(PacienteAtivoNotifier.new);

class PacienteAtivoNotifier extends Notifier<String?> {
  @override
  String? build() {
    final pacientes = _daContaAtual(ref.watch(pacientesProvider))?.value;
    if (pacientes == null) return null;
    final accountId = ref.watch(sessionAccountIdProvider);
    final wanted =
        ref.watch(_escolhaNaSessaoProvider) ??
        (accountId == null ? null : _escolhaSalva(ref, accountId));
    if (wanted != null && pacientes.any((p) => p.id == wanted)) return wanted;
    return pacientes.isEmpty ? null : pacientes.first.id;
  }

  /// Torna [pacienteId] a pessoa ativa e salva a escolha no aparelho.
  void select(String pacienteId) {
    state = pacienteId;
    ref.read(_escolhaNaSessaoProvider.notifier).select(pacienteId);
  }
}

/// A pessoa cuidada ativa (nula enquanto a lista carrega ou sem pessoas).
final pacienteAtivoProvider = Provider<Paciente?>((ref) {
  final id = ref.watch(pacienteAtivoIdProvider);
  final pacientes = _daContaAtual(ref.watch(pacientesProvider))?.value;
  if (pacientes == null) return null;
  for (final p in pacientes) {
    if (p.id == id) return p;
  }
  return null;
});

/// "Hoje" da pessoa cuidada ativa: a data local no fuso IANA dela
/// (`timezone` da API), a partir do relógio do app ([clockProvider]). É o
/// dia de referência dos períodos de dados clínicos (Indicadores 7/30/90
/// dias, período padrão dos Relatórios), como o `date` que a API devolve
/// no Início, Medicamentos e Alimentação.
///
/// Fallback técnico (o mesmo dos lembretes): sem pessoa ativa, ou com fuso
/// vazio/desconhecido, usa o dia do aparelho ([currentDateProvider]).
/// Recalculado ao trocar a pessoa e sempre que volta a ser lido sem
/// ouvintes (ex.: ao reabrir a tela).
final pacienteHojeProvider = Provider.autoDispose<DateTime>((ref) {
  final timezone = ref.watch(
    pacienteAtivoProvider.select((paciente) => paciente?.timezone),
  );
  return localDayIn(timezone, ref.watch(clockProvider)()) ??
      ref.watch(currentDateProvider);
});

/// [value] se ele for da conta atual. Trocar de conta recarrega a lista
/// (`isReloading`) mantendo o valor anterior, que é da outra conta: até a
/// recarga terminar, nada é mostrado. "Tentar novamente" (`isRefreshing`)
/// não é troca de conta.
AsyncData<T>? _daContaAtual<T>(AsyncValue<T> value) =>
    !value.hasValue || value.isReloading ? null : AsyncData(value.requireValue);

/// Contatos de emergência da pessoa [pacienteId], na ordem da API. Liberados
/// ao sair do Perfil (a próxima abertura busca de novo).
final contatosEmergenciaProvider = AsyncNotifierProvider.autoDispose
    .family<ContatosEmergenciaNotifier, List<ContatoEmergencia>, String>(
      ContatosEmergenciaNotifier.new,
      retry: _semRepeticao,
    );

class ContatosEmergenciaNotifier
    extends AsyncNotifier<List<ContatoEmergencia>> {
  ContatosEmergenciaNotifier(this.pacienteId);

  final String pacienteId;

  PacienteRepository get _repository => ref.read(pacienteRepositoryProvider);

  @override
  Future<List<ContatoEmergencia>> build() {
    ref.watch(sessionAccountIdProvider);
    return ref.watch(pacienteRepositoryProvider).listContacts(pacienteId);
  }

  List<ContatoEmergencia> get _items => state.value ?? const [];

  void reload() => ref.invalidateSelf();

  /// Como em [PacientesNotifier]: resposta de antes de uma troca de conta
  /// não entra na lista.
  void _applyFor(String? accountId, List<ContatoEmergencia> Function() change) {
    if (!ref.mounted || ref.read(sessionAccountIdProvider) != accountId) {
      return;
    }
    state = AsyncData(change());
  }

  /// Os métodos abaixo lançam `ApiException`; com erro, a lista não muda.
  Future<void> add(ContatoEmergenciaDraft draft) async {
    final accountId = ref.read(sessionAccountIdProvider);
    final contato = await _repository.addContact(pacienteId, draft);
    _applyFor(accountId, () => [..._items, contato]);
  }

  Future<void> save(int contactId, ContatoEmergenciaDraft draft) async {
    final accountId = ref.read(sessionAccountIdProvider);
    final updated = await _repository.updateContact(
      pacienteId,
      contactId,
      draft,
    );
    _applyFor(
      accountId,
      () => [for (final c in _items) c.id == contactId ? updated : c],
    );
  }

  Future<void> delete(int contactId) async {
    final accountId = ref.read(sessionAccountIdProvider);
    await _repository.deleteContact(pacienteId, contactId);
    _applyFor(
      accountId,
      () => [
        for (final c in _items)
          if (c.id != contactId) c,
      ],
    );
  }
}
