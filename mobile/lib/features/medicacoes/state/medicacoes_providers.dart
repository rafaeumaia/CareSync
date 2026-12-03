import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/paciente_scoped.dart';
import '../../../core/notifications/local_notification_gateway.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../data/medicacao_reminder_scheduler.dart';
import '../data/medicacao_repository.dart';
import '../domain/medicacao.dart';

/// Medicações de cada pessoa cuidada. Trocar pela implementação HTTP
/// quando a API Django existir.
final medicacaoRepositoriesProvider =
    Provider<PacienteScoped<MedicacaoRepository>>(
      (ref) => accountScopedStore(
        ref,

        (id) => InMemoryMedicacaoRepository(
          initial: InMemoryMedicacaoRepository.seedFor(id),
        ),
      ),
    );

/// Medicações da pessoa cuidada ativa.
final medicacaoRepositoryProvider = Provider<MedicacaoRepository>(
  (ref) => ref
      .watch(medicacaoRepositoriesProvider)
      .of(ref.watch(pacienteAtivoIdProvider)),
);

/// Lembretes locais das medicações.
final medicacaoReminderSchedulerProvider = Provider<MedicacaoReminderScheduler>(
  (ref) =>
      MedicacaoReminderScheduler(ref.watch(localNotificationGatewayProvider)),
);

/// Lista de medicações, na ordem de cadastro (o protótipo não ordena).
final medicacoesProvider =
    AsyncNotifierProvider<MedicacoesNotifier, List<Medicacao>>(
      MedicacoesNotifier.new,
    );

class MedicacoesNotifier extends AsyncNotifier<List<Medicacao>> {
  MedicacaoRepository get _repository => ref.read(medicacaoRepositoryProvider);
  MedicacaoReminderScheduler get _reminders =>
      ref.read(medicacaoReminderSchedulerProvider);

  /// Medicações com uma alteração de "tomado" em andamento: toques repetidos
  /// não geram alterações duplicadas.
  final _updating = <int>{};

  @override
  Future<List<Medicacao>> build() async {
    final medicacoes = await ref.watch(medicacaoRepositoryProvider).fetchAll();
    unawaited(_syncReminders(medicacoes));
    return medicacoes;
  }

  /// Os lembretes do aparelho passam a refletir as medicações de todas as
  /// pessoas cuidadas da conta (não só da ativa): trocar de pessoa nunca
  /// cancela os lembretes da outra.
  Future<void> _syncReminders(List<Medicacao> ativas) async {
    final activeId = ref.read(pacienteAtivoIdProvider);
    final store = ref.read(medicacaoRepositoriesProvider);
    final scheduler = ref.read(medicacaoReminderSchedulerProvider);
    final pacientesFuture = ref.read(pacientesProvider.future);
    final outras = <Medicacao>[];
    try {
      for (final p in await pacientesFuture) {
        if (p.id != activeId) outras.addAll(await store.of(p.id).fetchAll());
      }
    } on Object catch (error) {
      // Lista de pessoas indisponível (ex.: sem conexão): mantém os
      // lembretes das outras pessoas como estão.
      debugPrint(
        'Lembretes de medicação: pessoas indisponíveis (${error.runtimeType})',
      );
      return;
    }
    await scheduler.sync([...ativas, ...outras]);
  }

  List<Medicacao> get _items => state.value ?? const [];

  Future<void> add(MedicacaoDraft draft) async {
    final medicacao = await _repository.add(draft);
    state = AsyncData([..._items, medicacao]);
    await _reminders.schedule(medicacao);
  }

  /// Marca ([taken] `true`) ou desmarca a medicação como tomada.
  ///
  /// Retorna `true` se o estado mudou; `false` se já estava assim, se a
  /// medicação não existe ou se outra alteração dela está em andamento.
  Future<bool> setTaken(int id, {required bool taken}) async {
    final current = _find(id);
    if (current == null || current.taken == taken || !_updating.add(id)) {
      return false;
    }
    try {
      final updated = await _repository.setTaken(id, taken: taken);
      state = AsyncData([for (final m in _items) m.id == id ? updated : m]);
      return true;
    } finally {
      _updating.remove(id);
    }
  }

  /// Exclui a medicação e cancela o lembrete dela. Retorna a medicação
  /// excluída, ou `null` se ela não existia.
  Future<Medicacao?> delete(int id) async {
    final current = _find(id);
    if (current == null) return null;
    await _repository.delete(id);
    state = AsyncData([
      for (final m in _items)
        if (m.id != id) m,
    ]);
    await _reminders.cancel(id);
    return current;
  }

  Medicacao? _find(int id) {
    for (final m in _items) {
      if (m.id == id) return m;
    }
    return null;
  }
}
