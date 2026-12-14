import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/api/api_providers.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../data/alimentacao_repository.dart';
import '../domain/alimentacao_hoje.dart';
import '../domain/hidratacao.dart';
import '../domain/planejamento_semanal.dart';
import '../domain/refeicao.dart';

/// Alimentação e hidratação pela API.
final alimentacaoRepositoryProvider = Provider<AlimentacaoRepository>(
  (ref) => ApiAlimentacaoRepository(ref.watch(apiClientProvider)),
);

/// Alimentação de hoje da pessoa cuidada ativa (`nutrition/today/`): uma
/// única fonte para refeições, `completed` e hidratação. Liberado ao sair
/// da tela (a próxima abertura busca de novo).
///
/// `null`: sem pessoa ativa (nada é pedido à API). Trocar a pessoa recria o
/// notifier: respostas e alterações pendentes da anterior são descartadas.
final alimentacaoHojeProvider =
    AsyncNotifierProvider.autoDispose<
      AlimentacaoHojeNotifier,
      AlimentacaoHoje?
    >(AlimentacaoHojeNotifier.new, retry: _semRepeticao);

Duration? _semRepeticao(int retryCount, Object error) => null;

/// Alteração pedida sem pessoa cuidada ativa (a tela impede isso antes).
class SemPacienteAtivoException implements Exception {
  const SemPacienteAtivoException();

  static const message =
      'Cadastre ou selecione uma pessoa cuidada para registrar a alimentação.';

  @override
  String toString() => message;
}

/// O registro de água já tinha sido removido (ex.: por outro cuidador).
const aguaJaRemovidaMessage =
    'Este registro de água já tinha sido removido. A hidratação foi '
    'atualizada.';

/// A refeição planejada não existe mais (404 ao confirmar).
const refeicaoIndisponivelMessage =
    'Esta refeição não está mais disponível. A lista foi atualizada.';

/// A refeição avulsa já tinha sido excluída (404 ao corrigir ou excluir).
const refeicaoAvulsaIndisponivelMessage =
    'Esta refeição já tinha sido excluída. A lista foi atualizada.';

/// Água registrada por [AlimentacaoHojeNotifier.adicionarAgua]: a pessoa e o
/// registro exatos, para o "Desfazer" apagar só ele, nessa pessoa, mesmo
/// que a pessoa ativa mude antes.
class AguaRegistrada {
  const AguaRegistrada({required this.pacienteId, required this.registro});

  final String pacienteId;
  final RegistroAgua registro;
}

/// Resultado do "Desfazer".
enum DesfazerAgua {
  /// O registro foi apagado.
  desfeito,

  /// O registro já não existia (404); a hidratação foi atualizada.
  jaRemovido,

  /// A remoção deste registro já estava em andamento (toque repetido):
  /// nada foi feito de novo.
  emAndamento,
}

class AlimentacaoHojeNotifier extends AsyncNotifier<AlimentacaoHoje?> {
  /// Pessoa destes dados (fixa: trocar a pessoa recria o notifier).
  String? _pacienteId;

  /// Muda a cada alteração local, para uma confirmação antiga da API não
  /// sobrescrever uma alteração mais nova.
  var _version = 0;

  /// Refeições planejadas com confirmação (ou desfazer) em andamento:
  /// toques repetidos não geram pedidos duplicados.
  final _confirming = <int>{};

  /// Registros (refeição avulsa ou água) com alteração em andamento.
  final _pendingRecords = <String>{};

  @override
  Future<AlimentacaoHoje?> build() {
    final pacienteId = ref.watch(pacienteAtivoIdProvider);
    _pacienteId = pacienteId;
    if (pacienteId == null) return Future.value(null);
    // A meta de água é da pessoa (Perfil, cadastro ou Hidratação): quando
    // ela muda na lista de pessoas, total, restante e percentual são
    // recalculados na hora com os mesmos registros, e confirmados com a API.
    ref.listen(
      pacienteAtivoProvider.select(
        (p) => p?.id == pacienteId ? p?.dailyWaterGoalMl : null,
      ),
      (previous, goal) {
        final current = state.value;
        if (goal == null || current == null) return;
        if (current.hidratacao.goalMl == goal) return;
        _apply(
          pacienteId,
          ref.read(alimentacaoRepositoryProvider),
          (hoje) => hoje.copyWith(hidratacao: hoje.hidratacao.withGoal(goal)),
        );
      },
    );
    return ref.watch(alimentacaoRepositoryProvider).today(pacienteId);
  }

  /// Busca de novo (ex.: "Tentar novamente").
  void reload() => ref.invalidateSelf();

  bool _isCurrent(String pacienteId) =>
      ref.mounted &&
      _pacienteId == pacienteId &&
      ref.read(pacienteAtivoIdProvider) == pacienteId;

  String _pacienteAtivo() =>
      ref.read(pacienteAtivoIdProvider) ??
      (throw const SemPacienteAtivoException());

  /// Aplica uma alteração local (se os dados ainda forem de [pacienteId]) e
  /// confirma com a API em seguida.
  void _apply(
    String pacienteId,
    AlimentacaoRepository repository,
    AlimentacaoHoje Function(AlimentacaoHoje hoje) change,
  ) {
    if (!_isCurrent(pacienteId)) return;
    final current = state.value;
    if (current != null) {
      _version++;
      state = AsyncData(change(current));
    }
    unawaited(_confirmWithApi(pacienteId, repository));
  }

  /// Confirma com `nutrition/today/`, sem indicador de carregamento. Falha
  /// (ex.: sem conexão) mantém os dados locais.
  Future<void> _confirmWithApi(
    String pacienteId,
    AlimentacaoRepository repository,
  ) async {
    if (!_isCurrent(pacienteId)) return;
    final version = ++_version;
    try {
      final fresh = await repository.today(pacienteId);
      if (_isCurrent(pacienteId) && version == _version) {
        state = AsyncData(fresh);
      }
    } on Object {
      // Os dados locais continuam valendo.
    }
  }

  /// Busca `today/` de novo sem indicador de carregamento (ex.: depois de
  /// mudar o plano), só se os dados forem de [pacienteId].
  Future<void> sincronizar(String pacienteId) =>
      _confirmWithApi(pacienteId, ref.read(alimentacaoRepositoryProvider));

  /// Confirma a refeição planejada ("Confirmar refeição"): cria o registro
  /// dela na API; `completed` passa a vir desse registro. Devolve a
  /// refeição atualizada, ou `null` se outra confirmação dela está em
  /// andamento ou se ela já estava confirmada. Se o item do plano não existe
  /// mais, os dados são atualizados e o erro é repassado.
  Future<Refeicao?> confirmar(Refeicao refeicao) async {
    if (refeicao.completed || !_confirming.add(refeicao.id)) return null;
    final pacienteId = _pacienteAtivo();
    final repository = ref.read(alimentacaoRepositoryProvider);
    try {
      final RegistroRefeicao registro;
      try {
        registro = await repository.confirmMeal(pacienteId, refeicao.id);
      } on ApiException catch (error) {
        if (error is NotFoundException || error is ValidationException) {
          unawaited(_confirmWithApi(pacienteId, repository));
        }
        rethrow;
      }
      final updated = refeicao.withRegistro(registro);
      _apply(
        pacienteId,
        repository,
        (hoje) => hoje.copyWith(
          refeicoes: [
            for (final r in hoje.refeicoes)
              r.id == refeicao.id ? r.withRegistro(registro) : r,
          ],
        ),
      );
      return updated;
    } finally {
      _confirming.remove(refeicao.id);
    }
  }

  /// Desfaz a confirmação de [refeicao]: apaga só o registro de hoje dela
  /// (o item do plano continua, e ela volta a "Confirmar refeição").
  /// Devolve `false` se ela não estava confirmada ou se outra alteração
  /// dela está em andamento. Se o registro já não existia (404, ex.: outro
  /// cuidador desfez antes), o resultado é o mesmo: a refeição fica
  /// pendente e os dados são confirmados com a API. Outras falhas são
  /// repassadas sem mudar nada.
  Future<bool> desfazerConfirmacao(Refeicao refeicao) async {
    final registro = refeicao.registro;
    if (registro == null || !_confirming.add(refeicao.id)) return false;
    try {
      final pacienteId = _pacienteAtivo();
      final repository = ref.read(alimentacaoRepositoryProvider);
      try {
        await repository.deleteFoodRecord(pacienteId, registro.id);
      } on NotFoundException {
        // Já desfeita: o estado final é o mesmo.
      }
      _apply(
        pacienteId,
        repository,
        (hoje) => hoje.copyWith(
          refeicoes: [
            for (final r in hoje.refeicoes)
              r.registro?.id == registro.id ? r.withRegistro(null) : r,
          ],
        ),
      );
      return true;
    } finally {
      _confirming.remove(refeicao.id);
    }
  }

  List<RegistroRefeicao> _semAvulsa(AlimentacaoHoje hoje, int id) => [
    for (final r in hoje.outrosRegistros)
      if (r.id != id) r,
  ];

  /// Corrige a refeição avulsa [original] (nome, horário e descrição; só o
  /// que mudou é enviado). Devolve `false` se não havia nada a salvar ou se
  /// outra alteração dela está em andamento. 404: ela sai da lista e o erro
  /// é repassado.
  Future<bool> editarRefeicaoAvulsa(
    RegistroRefeicao original,
    RefeicaoAvulsaDraft draft,
  ) async {
    final fields = draft.patchFrom(original);
    final key = 'food:${original.id}';
    if (fields.isEmpty || !_pendingRecords.add(key)) return false;
    try {
      final pacienteId = _pacienteAtivo();
      final repository = ref.read(alimentacaoRepositoryProvider);
      final RegistroRefeicao updated;
      try {
        updated = await repository.updateFoodRecord(
          pacienteId,
          original.id,
          fields,
        );
      } on NotFoundException {
        _apply(
          pacienteId,
          repository,
          (hoje) =>
              hoje.copyWith(outrosRegistros: _semAvulsa(hoje, original.id)),
        );
        rethrow;
      }
      _apply(
        pacienteId,
        repository,
        (hoje) => hoje.copyWith(
          outrosRegistros: [
            for (final r in hoje.outrosRegistros)
              r.id == original.id ? updated : r,
          ],
        ),
      );
      return true;
    } finally {
      _pendingRecords.remove(key);
    }
  }

  /// Exclui a refeição avulsa [registro] (só ela). Devolve `false` se a
  /// exclusão dela já está em andamento. 404: ela sai da lista e o erro é
  /// repassado.
  Future<bool> excluirRefeicaoAvulsa(RegistroRefeicao registro) async {
    final key = 'food:${registro.id}';
    if (!_pendingRecords.add(key)) return false;
    try {
      final pacienteId = _pacienteAtivo();
      final repository = ref.read(alimentacaoRepositoryProvider);
      void remove() => _apply(
        pacienteId,
        repository,
        (hoje) => hoje.copyWith(outrosRegistros: _semAvulsa(hoje, registro.id)),
      );
      try {
        await repository.deleteFoodRecord(pacienteId, registro.id);
      } on NotFoundException {
        remove();
        rethrow;
      }
      remove();
      return true;
    } finally {
      _pendingRecords.remove(key);
    }
  }

  /// Registra uma refeição avulsa de hoje; ela aparece na hora em
  /// "Refeições do Dia".
  Future<RegistroRefeicao> adicionarRefeicao(RefeicaoAvulsaDraft draft) async {
    final pacienteId = _pacienteAtivo();
    final repository = ref.read(alimentacaoRepositoryProvider);
    final registro = await repository.createFoodRecord(pacienteId, draft);
    _apply(
      pacienteId,
      repository,
      (hoje) =>
          hoje.copyWith(outrosRegistros: [...hoje.outrosRegistros, registro]),
    );
    return registro;
  }

  /// Registra [amountMl] de água: um registro novo na API; total, restante
  /// e progresso mudam na hora e são confirmados com `today/`.
  Future<AguaRegistrada> adicionarAgua(int amountMl) async {
    final pacienteId = _pacienteAtivo();
    final repository = ref.read(alimentacaoRepositoryProvider);
    final registro = await repository.addHydration(pacienteId, amountMl);
    _apply(
      pacienteId,
      repository,
      (hoje) =>
          hoje.copyWith(hidratacao: hoje.hidratacao.withRegistro(registro)),
    );
    return AguaRegistrada(pacienteId: pacienteId, registro: registro);
  }

  /// Desfaz [agua]: apaga exatamente aquele registro, na pessoa em que foi
  /// feito (mesmo que a pessoa ativa tenha mudado; nesse caso a tela atual
  /// não muda). Se ele já não existia (404), a hidratação é atualizada.
  /// Outras falhas são repassadas sem mudar nada.
  Future<DesfazerAgua> desfazerAgua(AguaRegistrada agua) async {
    final repository = ref.read(alimentacaoRepositoryProvider);
    final pacienteId = agua.pacienteId;
    final id = agua.registro.id;
    final key = 'water:$pacienteId:$id';
    if (!_pendingRecords.add(key)) return DesfazerAgua.emAndamento;
    var result = DesfazerAgua.desfeito;
    try {
      await repository.deleteHydration(pacienteId, id);
    } on NotFoundException {
      result = DesfazerAgua.jaRemovido;
    } finally {
      _pendingRecords.remove(key);
    }
    _apply(
      pacienteId,
      repository,
      (hoje) => hoje.copyWith(hidratacao: hoje.hidratacao.withoutRegistro(id)),
    );
    return result;
  }

  /// Exclui [registro] de água da pessoa ativa ("Desfazer último registro"
  /// ou exclusão no histórico de hoje): só ele; a meta não muda.
  Future<DesfazerAgua> excluirAgua(RegistroAgua registro) => desfazerAgua(
    AguaRegistrada(pacienteId: _pacienteAtivo(), registro: registro),
  );
}

/// Refeições confirmadas nos dias anteriores desta semana (de segunda até
/// ontem, no fuso da pessoa), para o "Planejamento Semanal". A semana vem
/// do "hoje" da API; só esses dias são pedidos (`from`/`to`). Liberado ao
/// sair da tela; trocar a pessoa refaz a busca.
final registrosDaSemanaProvider =
    FutureProvider.autoDispose<List<RegistroRefeicao>?>((ref) async {
      final pacienteId = ref.watch(pacienteAtivoIdProvider);
      if (pacienteId == null) return null;
      final today = await ref.watch(
        alimentacaoHojeProvider.selectAsync((hoje) => hoje?.date),
      );
      if (today == null) return null;
      final monday = inicioDaSemana(today);
      if (!monday.isBefore(today)) return const [];
      return ref
          .watch(alimentacaoRepositoryProvider)
          .listFoodRecords(
            pacienteId,
            from: monday,
            to: DateTime(today.year, today.month, today.day - 1),
          );
    }, retry: _semRepeticao);

/// Os 7 dias do "Planejamento Semanal", ou `null` enquanto os dados não
/// estão prontos (ou falharam: o card não aparece).
final planejamentoSemanalProvider =
    Provider.autoDispose<List<DiaPlanejamento>?>((ref) {
      // Só dados prontos (nunca os da pessoa anterior durante a troca).
      final hoje = switch (ref.watch(alimentacaoHojeProvider)) {
        AsyncData(:final value) => value,
        _ => null,
      };
      final anteriores = switch (ref.watch(registrosDaSemanaProvider)) {
        AsyncData(:final value) => value,
        _ => null,
      };
      if (hoje == null || anteriores == null) return null;
      return planejamentoSemanal(hoje: hoje, anteriores: anteriores);
    });

// Plano alimentar -----------------------------------------------------------

/// O item do plano não existe mais (404 ao editar ou remover).
const itemPlanoIndisponivelMessage =
    'Esta refeição não está mais no plano. A lista foi atualizada.';

/// Itens ativos do plano alimentar da pessoa cuidada ativa
/// (`nutrition/meal-plan/`), na ordem da API. Liberado ao fechar
/// "Gerenciar plano". `null`: sem pessoa ativa (nada é pedido à API).
///
/// Cada alteração recebe o UUID da pessoa em que foi pedida e é feita nela,
/// mesmo que a pessoa ativa mude no meio; a lista e `today/` só mudam se
/// ainda forem dessa pessoa.
final planoAlimentarProvider =
    AsyncNotifierProvider.autoDispose<
      PlanoAlimentarNotifier,
      List<ItemPlanoAlimentar>?
    >(PlanoAlimentarNotifier.new, retry: _semRepeticao);

class PlanoAlimentarNotifier extends AsyncNotifier<List<ItemPlanoAlimentar>?> {
  String? _pacienteId;
  var _version = 0;

  @override
  Future<List<ItemPlanoAlimentar>?> build() async {
    final pacienteId = ref.watch(pacienteAtivoIdProvider);
    _pacienteId = pacienteId;
    if (pacienteId == null) return null;
    return ref.watch(alimentacaoRepositoryProvider).listMealPlan(pacienteId);
  }

  void reload() => ref.invalidateSelf();

  bool _isCurrent(String pacienteId) =>
      ref.mounted &&
      _pacienteId == pacienteId &&
      ref.read(pacienteAtivoIdProvider) == pacienteId;

  /// Aplica a alteração na lista (se ainda for de [pacienteId]) e confirma
  /// o plano e `today/` com a API.
  void _apply(
    String pacienteId,
    AlimentacaoRepository repository,
    List<ItemPlanoAlimentar> Function(List<ItemPlanoAlimentar> items) change,
  ) {
    if (!_isCurrent(pacienteId)) return;
    final current = state.value;
    if (current != null) {
      _version++;
      state = AsyncData(change(current));
    }
    unawaited(_confirmWithApi(pacienteId, repository));
    unawaited(
      ref.read(alimentacaoHojeProvider.notifier).sincronizar(pacienteId),
    );
  }

  Future<void> _confirmWithApi(
    String pacienteId,
    AlimentacaoRepository repository,
  ) async {
    final version = ++_version;
    try {
      final fresh = await repository.listMealPlan(pacienteId);
      if (_isCurrent(pacienteId) && version == _version) {
        state = AsyncData(fresh);
      }
    } on Object {
      // A lista local continua valendo.
    }
  }

  List<ItemPlanoAlimentar> _without(List<ItemPlanoAlimentar> items, int id) => [
    for (final i in items)
      if (i.id != id) i,
  ];

  /// Adiciona um item ao fim do plano de [pacienteId].
  Future<ItemPlanoAlimentar> adicionar(
    String pacienteId,
    ItemPlanoDraft draft,
  ) async {
    final repository = ref.read(alimentacaoRepositoryProvider);
    final item = await repository.createMealPlanItem(pacienteId, draft);
    _apply(pacienteId, repository, (items) => [...items, item]);
    return item;
  }

  /// Edita [original] (só o que mudou é enviado). Devolve `false` se não
  /// havia nada a salvar. Se o item não existe mais (404), ele sai da lista
  /// e o erro é repassado.
  Future<bool> editar(
    String pacienteId,
    ItemPlanoAlimentar original,
    ItemPlanoDraft draft,
  ) async {
    final fields = draft.patchFrom(original);
    if (fields.isEmpty) return false;
    final repository = ref.read(alimentacaoRepositoryProvider);
    final ItemPlanoAlimentar updated;
    try {
      updated = await repository.updateMealPlanItem(
        pacienteId,
        original.id,
        fields,
      );
    } on NotFoundException {
      _apply(pacienteId, repository, (items) => _without(items, original.id));
      rethrow;
    }
    _apply(
      pacienteId,
      repository,
      (items) => [for (final i in items) i.id == original.id ? updated : i],
    );
    return true;
  }

  /// Remove o item do plano (DELETE real: o item é excluído; os registros já
  /// feitos continuam no histórico). Se ele já não existia (404), sai da
  /// lista do mesmo jeito e o erro é repassado.
  Future<void> remover(String pacienteId, ItemPlanoAlimentar item) async {
    final repository = ref.read(alimentacaoRepositoryProvider);
    try {
      await repository.deleteMealPlanItem(pacienteId, item.id);
    } on NotFoundException {
      _apply(pacienteId, repository, (items) => _without(items, item.id));
      rethrow;
    }
    _apply(pacienteId, repository, (items) => _without(items, item.id));
  }
}
