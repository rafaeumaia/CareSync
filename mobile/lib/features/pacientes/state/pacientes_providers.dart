import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/session/current_user.dart';
import '../data/paciente_repository.dart';
import '../domain/paciente.dart';

/// Repositório das pessoas cuidadas da conta logada (em memória, com as
/// pessoas de demonstração). Trocar pela implementação HTTP
/// (`/care-recipients/`) na integração das features.
final pacienteRepositoryProvider = Provider<PacienteRepository>(
  (ref) => InMemoryPacienteRepository.forAccount(
    ref.watch(sessionAccountIdProvider) ?? '',
  ),
);

/// Pessoas cuidadas da conta atual, na ordem do vínculo.
final pacientesProvider =
    AsyncNotifierProvider<PacientesNotifier, List<Paciente>>(
      PacientesNotifier.new,
    );

class PacientesNotifier extends AsyncNotifier<List<Paciente>> {
  PacienteRepository get _repository => ref.read(pacienteRepositoryProvider);

  @override
  Future<List<Paciente>> build() => ref
      .watch(pacienteRepositoryProvider)
      .fetchForUser(ref.watch(currentUserProvider).id);

  /// Cadastra uma pessoa vinculada à conta atual (com o papel do tipo da
  /// conta) e a devolve.
  Future<Paciente> add(PacienteDraft draft) async {
    final user = ref.read(currentUserProvider);
    final paciente = await _repository.add(
      userId: user.id,
      papel: PapelCuidado.values.byName(user.tipo.name),
      draft: draft,
    );
    state = AsyncData([...?state.value, paciente]);
    return paciente;
  }

  /// Altera só a pessoa [id] (Perfil).
  Future<Paciente> save(String id, PacienteUpdate update) async {
    final updated = await _repository.update(id, update);
    state = AsyncData([
      for (final p in state.value ?? const <Paciente>[])
        p.id == id ? updated : p,
    ]);
    return updated;
  }
}

/// Pessoa selecionada ao abrir o app. Enquanto não há API, a primeira pessoa
/// fictícia; depois, virá da conta (ex.: a última escolhida).
final pacienteInicialIdProvider = Provider<String>(
  (ref) => PacientesMock.mariaId,
);

/// Id da pessoa cuidada ativa: fonte única da seleção. Todas as features
/// (Consultas, Medicamentos, Indicadores, Alimentação, Relatórios, Início e
/// Perfil) mostram só os dados desta pessoa.
final pacienteAtivoIdProvider = NotifierProvider<PacienteAtivoNotifier, String>(
  PacienteAtivoNotifier.new,
);

class PacienteAtivoNotifier extends Notifier<String> {
  /// A seleção é preferência local e da conta: trocar de conta volta à
  /// pessoa inicial.
  @override
  String build() {
    ref.watch(sessionAccountIdProvider);
    return ref.watch(pacienteInicialIdProvider);
  }

  void select(String pacienteId) => state = pacienteId;
}

/// A pessoa cuidada ativa (nula enquanto a lista carrega).
final pacienteAtivoProvider = Provider<Paciente?>((ref) {
  final id = ref.watch(pacienteAtivoIdProvider);
  final pacientes = ref.watch(pacientesProvider).value;
  if (pacientes == null) return null;
  for (final p in pacientes) {
    if (p.id == id) return p;
  }
  return null;
});
