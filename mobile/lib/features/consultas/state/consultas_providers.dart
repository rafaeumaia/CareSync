import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/paciente_scoped.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../data/consulta_repository.dart';
import '../domain/consulta.dart';

/// Consultas de cada pessoa cuidada. Trocar pela implementação HTTP quando
/// a API Django existir.
final consultaRepositoriesProvider =
    Provider<PacienteScoped<ConsultaRepository>>(
      (ref) => accountScopedStore(
        ref,

        (id) => InMemoryConsultaRepository(
          initial: InMemoryConsultaRepository.seedFor(id),
        ),
      ),
    );

/// Consultas da pessoa cuidada ativa.
final consultaRepositoryProvider = Provider<ConsultaRepository>(
  (ref) => ref
      .watch(consultaRepositoriesProvider)
      .of(ref.watch(pacienteAtivoIdProvider)),
);

/// Lista de consultas, na ordem de cadastro (o protótipo não ordena).
final consultasProvider =
    AsyncNotifierProvider<ConsultasNotifier, List<Consulta>>(
      ConsultasNotifier.new,
    );

class ConsultasNotifier extends AsyncNotifier<List<Consulta>> {
  ConsultaRepository get _repository => ref.read(consultaRepositoryProvider);

  @override
  Future<List<Consulta>> build() =>
      ref.watch(consultaRepositoryProvider).fetchAll();

  Future<void> add(ConsultaDraft draft) async {
    final consulta = await _repository.add(draft);
    state = AsyncData([...?state.value, consulta]);
  }

  Future<void> edit(int id, ConsultaDraft draft) async =>
      _replace(await _repository.update(id, draft));

  Future<void> setStatus(int id, ConsultaStatus status) async =>
      _replace(await _repository.setStatus(id, status));

  /// Troca a consulta na lista, mantendo a posição.
  void _replace(Consulta updated) {
    state = AsyncData([
      for (final c in state.value ?? const <Consulta>[])
        c.id == updated.id ? updated : c,
    ]);
  }

  Future<void> delete(int id) async {
    await _repository.delete(id);
    state = AsyncData([
      for (final c in state.value ?? const <Consulta>[])
        if (c.id != id) c,
    ]);
  }
}
