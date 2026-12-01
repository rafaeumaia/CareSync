import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/paciente_scoped.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../data/alimentacao_repository.dart';
import '../domain/hidratacao.dart';
import '../domain/planejamento_semanal.dart';
import '../domain/refeicao.dart';
import '../domain/refeicao_avulsa.dart';

/// Alimentação de cada pessoa cuidada. Trocar pela implementação HTTP
/// quando a API Django existir.
final alimentacaoRepositoriesProvider =
    Provider<PacienteScoped<AlimentacaoRepository>>(
      (ref) =>
          accountScopedStore(ref, InMemoryAlimentacaoRepository.forPaciente),
    );

/// Alimentação da pessoa cuidada ativa.
final alimentacaoRepositoryProvider = Provider<AlimentacaoRepository>(
  (ref) => ref
      .watch(alimentacaoRepositoriesProvider)
      .of(ref.watch(pacienteAtivoIdProvider)),
);

/// Refeições do dia, na ordem do protótipo.
final refeicoesProvider =
    AsyncNotifierProvider<RefeicoesNotifier, List<Refeicao>>(
      RefeicoesNotifier.new,
    );

class RefeicoesNotifier extends AsyncNotifier<List<Refeicao>> {
  AlimentacaoRepository get _repository =>
      ref.read(alimentacaoRepositoryProvider);

  /// Refeições com uma alteração em andamento: toques repetidos não geram
  /// alterações duplicadas.
  final _updating = <String>{};

  @override
  Future<List<Refeicao>> build() =>
      ref.watch(alimentacaoRepositoryProvider).fetchRefeicoes();

  List<Refeicao> get _items => state.value ?? const [];

  /// Alterna a refeição entre confirmada e pendente (`handleToggleMeal`).
  ///
  /// Retorna a refeição atualizada, ou `null` se ela não existe ou se outra
  /// alteração dela está em andamento.
  Future<Refeicao?> toggle(String id) async {
    final current = _find(id);
    if (current == null || !_updating.add(id)) return null;
    try {
      final updated = await _repository.setRefeicaoCompleted(
        id,
        completed: !current.completed,
      );
      state = AsyncData([for (final r in _items) r.id == id ? updated : r]);
      return updated;
    } finally {
      _updating.remove(id);
    }
  }

  Refeicao? _find(String id) {
    for (final r in _items) {
      if (r.id == id) return r;
    }
    return null;
  }
}

/// Hidratação do dia.
final hidratacaoProvider =
    AsyncNotifierProvider<HidratacaoNotifier, Hidratacao>(
      HidratacaoNotifier.new,
    );

class HidratacaoNotifier extends AsyncNotifier<Hidratacao> {
  @override
  Future<Hidratacao> build() =>
      ref.watch(alimentacaoRepositoryProvider).fetchHidratacao();

  /// Registra [amountMl] de água (`handleAddWater`) e devolve o registro,
  /// com o repositório da pessoa cuidada em que foi feito (para o
  /// "Desfazer" apagar exatamente esse registro, nessa pessoa). O total
  /// exibido não passa da meta.
  Future<({RegistroAgua registro, AlimentacaoRepository repository})> addAgua(
    int amountMl,
  ) async {
    final repository = ref.read(alimentacaoRepositoryProvider);
    final registro = await repository.addAgua(amountMl);
    state = AsyncData(await repository.fetchHidratacao());
    return (registro: registro, repository: repository);
  }

  /// Desfaz um registro de água: remove só ele, e o total e o progresso
  /// voltam ao valor anterior. Se a pessoa cuidada ativa mudou, remove na
  /// pessoa de origem sem tocar na tela atual.
  Future<void> desfazerAgua(
    RegistroAgua registro, {
    required AlimentacaoRepository from,
  }) async {
    await from.removeAgua(registro.id);
    if (identical(from, ref.read(alimentacaoRepositoryProvider))) {
      state = AsyncData(await from.fetchHidratacao());
    }
  }
}

/// Refeições avulsas de hoje ("Adicionar Refeição").
final refeicoesAvulsasProvider =
    AsyncNotifierProvider<RefeicoesAvulsasNotifier, List<RefeicaoAvulsa>>(
      RefeicoesAvulsasNotifier.new,
    );

class RefeicoesAvulsasNotifier extends AsyncNotifier<List<RefeicaoAvulsa>> {
  @override
  Future<List<RefeicaoAvulsa>> build() =>
      ref.watch(alimentacaoRepositoryProvider).fetchRefeicoesAvulsas();

  /// Registra a refeição; ela aparece na hora em "Refeições do Dia".
  Future<RefeicaoAvulsa> add(RefeicaoAvulsaDraft draft) async {
    final refeicao = await ref
        .read(alimentacaoRepositoryProvider)
        .addRefeicaoAvulsa(draft);
    state = AsyncData([...?state.value, refeicao]);
    return refeicao;
  }
}

/// Dias do "Planejamento Semanal".
final planejamentoSemanalProvider = FutureProvider<List<DiaPlanejamento>>(
  (ref) => ref.watch(alimentacaoRepositoryProvider).fetchPlanejamentoSemanal(),
);
