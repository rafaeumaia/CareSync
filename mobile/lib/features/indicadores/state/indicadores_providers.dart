import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/paciente_scoped.dart';
import '../../../core/session/current_user.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../data/indicadores_repository.dart';
import '../domain/indicador.dart';

/// Indicadores de cada pessoa cuidada. Trocar pela implementação HTTP
/// quando a API Django existir.
final indicadoresRepositoriesProvider =
    Provider<PacienteScoped<IndicadoresRepository>>((ref) {
      final today = ref.watch(currentDateProvider);
      return accountScopedStore(
        ref,

        (id) => InMemoryIndicadoresRepository(
          today: today,
          initial: InMemoryIndicadoresRepository.seedFor(id, today),
        ),
      );
    });

/// Indicadores da pessoa cuidada ativa.
final indicadoresRepositoryProvider = Provider<IndicadoresRepository>(
  (ref) => ref
      .watch(indicadoresRepositoriesProvider)
      .of(ref.watch(pacienteAtivoIdProvider)),
);

/// Todas as medições de indicadores.
final indicadoresProvider =
    AsyncNotifierProvider<IndicadoresNotifier, List<IndicatorRecord>>(
      IndicadoresNotifier.new,
    );

class IndicadoresNotifier extends AsyncNotifier<List<IndicatorRecord>> {
  @override
  Future<List<IndicatorRecord>> build() =>
      ref.watch(indicadoresRepositoryProvider).fetchRecords();

  /// Registra uma medição; cards e gráficos são atualizados na hora.
  Future<IndicatorRecord> add(IndicatorRecordDraft draft) async {
    final record = await ref
        .read(indicadoresRepositoryProvider)
        .addRecord(draft);
    state = AsyncData([...?state.value, record]);
    return record;
  }

  /// Corrige uma medição (mesmo tipo); cards e gráficos são atualizados.
  Future<IndicatorRecord> edit(int id, IndicatorRecordDraft draft) async {
    final updated = await ref
        .read(indicadoresRepositoryProvider)
        .updateRecord(id, draft);
    state = AsyncData([
      for (final r in state.value ?? const <IndicatorRecord>[])
        r.id == id ? updated : r,
    ]);
    return updated;
  }

  /// Exclui uma medição; cards e gráficos são atualizados.
  Future<void> delete(int id) async {
    await ref.read(indicadoresRepositoryProvider).deleteRecord(id);
    state = AsyncData([
      for (final r in state.value ?? const <IndicatorRecord>[])
        if (r.id != id) r,
    ]);
  }
}
